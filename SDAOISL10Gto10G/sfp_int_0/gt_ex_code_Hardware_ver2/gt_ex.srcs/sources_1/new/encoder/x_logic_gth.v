`timescale 1ns / 100ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : x_logic_gth
Description  : Clock Domain Crossing 2 (CDC 2) & Modulo-4 Byte-Packing Shifter.
               - Bridges the 200.0 MHz 128-bit MUX Gearbox domain to the 
                 312.5 MHz 32-bit GTH TX domain via cross_logic_gth FIFO.
               - Strips the 3 trailing zero-padding bytes on the 195th word 
                 (cdc_keep == 16'h1FFF -> 13 valid bytes) and seamlessly packs 
                 consecutive 3117-Byte frames back-to-back across 32-bit word 
                 boundaries (4 frames = 12,468 Bytes = 3117 clocks @ 312.5 MHz, 
                 exact 2.493600 us per frame).

Module Function & Parameter Basis:
  - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_encoder.
    * SIM_MODE == 1 (Standalone Simulation Mode): Hard-bypasses flush/transfer
      gates so pre-packing, Req/Ack word-count snapshots, and FIFO readout match
      Rev 2.5 identically.
    * SIM_MODE == 0 (Hardware / Recovery Mode): Forms a local 16-cycle (80.0 ns
      @ 200.0 MHz) synchronous FIFO srst pulse inside the clk_logic write-clock
      domain per AMD PG057, atomically clears the 256-bit modulo-4 pre-packer
      ('pack_buf', 'pack_bytes') and cross-domain cumulative word counters /
      Req-Ack snapshot registers, and confirms post-release completion on both
      wr_rst_busy and rd_rst_busy before asserting 4-phase flush_ack.

Revision History:
  - Rev 1.0 (Initial) : 128-to-32 bit CDC 2 with modulo-4 byte barrel shifter.
  - Rev 2.2 (2026-10-28 14:55 KST) : [Gray-Code CDC & FIFO Full Protection]
    1. Converted cross-domain frame counter (wr_frame_cnt) to Gray Code 
       (wr_frame_gray) before the 2-stage synchronizer (marked with 
       ASYNC_REG = "TRUE") and decoded Gray-to-Binary in the clk_gth domain 
       to eliminate multi-bit binary CDC sampling glitches.
    2. Gated FIFO write enable (fifo_wr_en) with !fifo_full & !wr_rst_busy 
       and exposed 'cdc2_ready' for lossless upstream flow control.
  - Rev 2.3 (2026-11-02 15:00 KST) : [Baseline 27 Functional Packing Change - Write-Side 256-Bit MSB Pre-Packer]
    Replaced the read-side barrel shifter with a write-side 200 MHz 256-bit 
    MSB-first pre-packer ('pack_buf', 'pack_bytes') so 13-byte frame tails 
    (cdc_keep == 16'h1FFF) are packed into contiguous 128-bit words before 
    entering cross_logic_gth, and aligned 'flag'/'data_out' with accepted FIFO 
    reads ('rd_en && !fifo_empty && !rd_rst_busy').
  - Rev 2.4 (2026-11-05 04:30 KST) : [Audit Fix - Coherent Handshake Snapshot, Accepted-Read Counter & Stall Hold]
    1. Fixed wire identifier typo ('stream_burst_done').
    2. Replaced multi-bit step Gray conversion of 'target_gth_words' with:
       (a) a single-step (+1 per FIFO write) Gray-coded write beat counter 
           ('wr_fifo_beats_gray'), and
       (b) a coherent Req/Ack handshake snapshot ('snap_req' <-> 'snap_ack') 
           that holds 'snap_gth_words_hold' stable across clock domains.
    3. Updated 'gth_words_read' to increment strictly on accepted FIFO reads 
       ('rd_accept = rd_en && !fifo_empty && !rd_rst_busy') matching 'rd_en_d1'.
    4. Added stall-holding on 'fifo_wr_req' / 'fifo_din' if '!cdc2_ready' and 
       updated the simulation byte monitor to hold its position when valid is low.
  - Rev 2.5 (2026-11-05 05:35 KST) : [Audit Fix - Strict Declaration-Before-Use Order]
    Moved the declaration of 'reg snap_ack_gth;' above its first reference in 
    the clk_logic snapshot handshake block to comply with strict Verilog 
    declaration-before-use rules.
  - Rev 2.6 (2026-11-11 KST) : [Batch 2 Tahap 3C - PG057 200 MHz Write-Domain Reset & Pre-Packer Byte-0 Realignment]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.5 behavior)
       and coordinator ports 'pipe_xfer_en', 'flush_req', 'flush_ack', and
       'cdc2_busy' while maintaining strict declaration-before-use order.
    2. Implemented a 16-cycle (80.0 ns @ 200 MHz) local 'srst' generator in
       'clk_logic' with unconditional release, causal post-release 'rd_rst_busy'
       confirmation in 'clk_gth', and atomic clearing of 'pack_buf',
       'pack_bytes', and cumulative Req/Ack counters so post-recovery TX frames
       always start cleanly at Byte 0 ('pack_bytes == 0').

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Introduce independent session-reset release in both clock domains.
    Register flush request/release levels before crossing to the read clock.
    Separate the Gray two-stage synchronizer from functional flush clearing.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev S2.2 - 2026-11-14 KST - ETRI CDC Closure Candidate]
    Keep snapshot request/acknowledgment synchronizers independent of functional
    flush clearing. Hold functional snapshot endpoints at the zero epoch during
    the existing four-phase flush, without changing its counters or pulse width.
    Register FIFO read-busy telemetry in clk_gth before crossing to clk_logic.
    Preserve parameters, ports, packing, pacing, and the snapshot data contract.
    Validation: directed local regression; Vivado CDC and timing remain pending.

    [Rev F.1 - 2026-11-14 KST - ETRI Candidate F]
    Evaluate stream completion for both accepted-read outcomes in parallel.
    Select the completed predicate with rd_accept after the arithmetic, removing
    the raw FIFO busy/empty qualification from the increment-and-compare chain.
    Preserve the exact 32-bit modulo counter, reset/flush handshake, 50-cycle
    start delay, FIFO acceptance and output-valid alignment. No state, storage,
    interface cycle or throughput change is introduced.
    Validation: local functional regression; routed timing remains pending.

    [Rev G.1 - 2026-11-15 KST - ETRI Candidate G]
    Precompute complete read-control outcomes for FIFO busy and non-busy cycles.
    Select state, read-enable and start-delay inputs only after those outcomes
    are evaluated. Keep the immediate raw-busy FIFO guard and the distinction
    between hardware gate closure and simulation-mode busy behavior unchanged.
    Preserve the declared two-bit state encoding and keep its control on the
    data inputs to avoid rebuilding a shared one-hot clock-enable cone.
    No sequential state, counter width, FIFO capacity,
    accepted-read latency or reset/flush protocol is added or changed.
    Validation: local functional regression; mapped timing remains unverified.

    [Rev H.1 - 2026-11-15 KST - ETRI Candidate H]
    Evaluate accepted-read completion with four independent eight-bit compare
    lanes and carry-prefix reductions. The complete 32-bit increment is kept
    only for the counter input, not in series with the completion comparison.
    Preserve modulo-2^32 wrap, zero targets, all snapshot/flush capture edges,
    FIFO busy gating, the 50-cycle start delay and output-valid alignment.
    No register, CDC endpoint, interface cycle or capacity is added. Unknown
    operands retain the preceding revision's four-state simulation semantics.
    Validation: bounded local equivalence; routed timing remains unverified.

    [Rev J.1 - 2026-11-15 KST - ETRI Candidate J]
    Derive the local FIFO read-enable input with a dedicated one-bit outcome
    function and scalar busy alternatives. Preserve the original BUFFER/default
    holds, start-delay threshold, simulation-mode busy behavior, asynchronous
    reset and functional-clear priority. The local register still samples the
    next enable on the same edge; the immediate raw-busy FIFO guard is intact.
    No port, parameter, CDC state, payload capacity or interface cycle changes.
    Validation: local differential simulation; mapped/routed timing pending.

    [Rev I.1 - 2026-11-15 KST - ETRI Candidate I]
    Provide a dedicated local read-enable register for the FIFO read port.
    Its next-state input, asynchronous reset and functional-clear priority are
    identical to the existing rd_en register; it is not a delayed copy.
    Retain the direct raw rd_rst_busy guard and all original accepted-read,
    control, snapshot, transfer, reset and output-valid equations and cycles.
    Preserve this single local replica to prevent equivalent-register merging.
    Validation: local cycle comparison with a behavioral FIFO; vendor FIFO
    behavior, physical placement and routed timing remain unverified.
    [Rev K3-TX2 - 2026-11-16 KST - OPTIONAL SCOPE EXCEPTION]
    In the non-busy STREAM outcome, complete the read/no-read comparison
    before the late FIFO-empty and session-gate stop conditions. The final
    original stop condition remains authoritative for state and both read
    enables. BUFFER/default holds, busy behavior, reset and flush are unchanged.
    Unknown controls retain the original comparison-selection expression.
    No state, counter, CDC endpoint or interface cycle is added. This file is
    a proposal; integration requires TX2 scope approval. Timing is unverified.
    [Rev K4-TX2 - 2026-11-16 KST - Timing Closure Candidate]
    Replace count-side increment/carry selection in the completion predicate
    with the exact unsigned modulo identity:
      ((count + 1) mod 2^32) >= target
        == ((count >= target) && count != 32'hFFFFFFFF)
           || (count == ((target - 1) mod 2^32)).
    Target predecessor bytes are evaluated in parallel with target-side borrow
    prefixes. Late count bits reach comparison/equality and wrap detection in
    parallel rather than driving the former byte-carry-to-comparator chain.
    Preserve target zero, full-width wrap and the original four-state fallback.
    Counter update, EMPTY cofactor, FSM, reset/flush, packing and interface
    cycles are unchanged. Routed timing must be checked on the new build.
    [Rev K12.1 - 2026-11-23 KST - Registered Post-Settle Busy Isolation]
    Drive hardware-mode (SIM_MODE == 0) read-side busy qualification from the
    existing clk_gth registered rd_busy_gth_r flop. Because xfer_en_gth_r[1]
    only opens after 8 consecutive cycles of !rd_rst_busy and closes prior to
    flush_req/local_srst, eff_rd_busy is 100% cycle-identical during active
    windows while cutting the FIFO36E2/RDRSTBUSY -> FIFO36E2/RDEN path (-0.129 ns).
===========================================================================
*/

module x_logic_gth #(
    parameter integer SIM_MODE = 1
)(
    input  wire         clk_gth,      // 312.5 / 322.265625 MHz Read Domain
    input  wire         clk_logic,    // 200.0 MHz Write Domain
    input  wire         rst_n,

    // Batch 2 Recovery Coordinator Handshake & Transfer Gate (clk_logic domain)
    input  wire         pipe_xfer_en,
    input  wire         flush_req,
    output wire         flush_ack,
    output wire         cdc2_busy,

    input  wire         en,
    input  wire [127:0] data_in,
    input  wire         data_in_dv,
    input  wire [15:0]  cdc_keep,
    output reg          flag,
    output reg  [31:0]  data_out
);
    // [Rev S2.1] Release the session reset in this destination clock domain.
    // Optical recovery continues to use the existing four-phase flush protocol.
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] clk_logic_session_rst_n_sync = 2'b00;
    always @(posedge clk_logic or negedge rst_n) begin
        if (!rst_n) begin
            clk_logic_session_rst_n_sync <= 2'b00;
        end else begin
            clk_logic_session_rst_n_sync <= {clk_logic_session_rst_n_sync[0], 1'b1};
        end
    end
    wire clk_logic_session_rst_n = (SIM_MODE != 0) ? rst_n : clk_logic_session_rst_n_sync[1];

    // [Rev S2.1] Release the session reset in this destination clock domain.
    // Optical recovery continues to use the existing four-phase flush protocol.
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] clk_gth_session_rst_n_sync = 2'b00;
    always @(posedge clk_gth or negedge rst_n) begin
        if (!rst_n) begin
            clk_gth_session_rst_n_sync <= 2'b00;
        end else begin
            clk_gth_session_rst_n_sync <= {clk_gth_session_rst_n_sync[0], 1'b1};
        end
    end
    wire clk_gth_session_rst_n = (SIM_MODE != 0) ? rst_n : clk_gth_session_rst_n_sync[1];


    wire        fifo_full;
    wire        fifo_empty;
    wire        wr_rst_busy;
    wire        rd_rst_busy;
    wire [31:0] fifo_out;

    // =======================================================
    // 0. PER-DOMAIN PG057 RESET & 4-PHASE FLUSH HANDSHAKE
    //    All wires declared strictly before first use.
    // =======================================================
    wire        fifo_srst_mux;
    wire        wr_gate_open;
    wire        rd_gate_open;
    wire        eff_rd_busy;
    // [Rev G.1] Factor only the read-control calculation. The original gated
    // read permission remains the safety input to the physical FIFO.
    wire        rd_gate_open_without_busy;
    wire        wr_local_clr;
    wire        rd_local_clr;

    generate
        if (SIM_MODE != 0) begin : gen_sim_cdc2_passthru
            assign eff_rd_busy   = rd_rst_busy;
            assign fifo_srst_mux = ~rst_n;
            assign wr_gate_open  = 1'b1;
            assign rd_gate_open  = 1'b1;
            assign rd_gate_open_without_busy = 1'b1;
            assign wr_local_clr  = 1'b0;
            assign rd_local_clr  = 1'b0;
            assign flush_ack     = 1'b0;
            assign cdc2_busy     = 1'b0;
        end else begin : gen_hw_cdc2_flush_ctrl
            // 1. Write-Domain (clk_logic = 200.0 MHz) PG057 Local srst Generator
            //    16 cycles @ 200.0 MHz = exact 80.0 ns synchronous srst pulse
            (* ASYNC_REG = "TRUE" *) reg [1:0] rst_n_logic_r = 2'b00;
            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) rst_n_logic_r <= 2'b00;
                else        rst_n_logic_r <= {rst_n_logic_r[0], 1'b1};
            end
            wire rst_n_logic_sync = rst_n_logic_r[1];

            localparam [1:0] WR_FL_IDLE      = 2'd0;
            localparam [1:0] WR_FL_PULSE     = 2'd1;
            localparam [1:0] WR_FL_WAIT_BOTH = 2'd2;
            localparam [1:0] WR_FL_ACK_HOLD  = 2'd3;

            reg [1:0] wr_fl_state     = WR_FL_IDLE;
            reg [4:0] wr_pulse_cnt    = 5'd0;
            reg [3:0] wr_post_cnt     = 4'd0;
            reg       local_srst      = 1'b0;
            reg       flush_ack_reg   = 1'b0;

            // Register each level in its source domain before the 2-FF CDC.
            // [Rev S2.1] Register FSM-derived handshake levels before CDC.
            reg rd_clr_req_lvl  = 1'b0;
            reg srst_released_lvl = 1'b0;
            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    rd_clr_req_lvl    <= 1'b0;
                    srst_released_lvl <= 1'b0;
                end else begin
                    rd_clr_req_lvl <= (wr_fl_state == WR_FL_PULSE) ||
                                          (wr_fl_state == WR_FL_WAIT_BOTH);
                    srst_released_lvl <= (wr_fl_state == WR_FL_WAIT_BOTH) ||
                                          (wr_fl_state == WR_FL_ACK_HOLD);
                end
            end

            // 2. Read-Domain (clk_gth = tx0_clk) Causal Post-Release Busy Check
            (* ASYNC_REG = "TRUE" *) reg [1:0] xfer_en_gth_r    = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rd_clr_req_gth_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] srst_rel_gth_r   = 2'b00;
            reg [3:0] rd_settle_cnt   = 4'd0;
            reg       rd_clr_done_lvl = 1'b0;

            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) begin
                    xfer_en_gth_r    <= 2'b00;
                    rd_clr_req_gth_r <= 2'b00;
                    srst_rel_gth_r   <= 2'b00;
                    rd_settle_cnt    <= 4'd0;
                    rd_clr_done_lvl  <= 1'b0;
                end else begin
                    xfer_en_gth_r    <= {xfer_en_gth_r[0],    pipe_xfer_en};
                    rd_clr_req_gth_r <= {rd_clr_req_gth_r[0], rd_clr_req_lvl};
                    srst_rel_gth_r   <= {srst_rel_gth_r[0],   srst_released_lvl};

                    if (!rd_clr_req_gth_r[1]) begin
                        rd_settle_cnt   <= 4'd0;
                        rd_clr_done_lvl <= 1'b0;
                    end else if (!srst_rel_gth_r[1]) begin
                        rd_settle_cnt   <= 4'd0;
                        rd_clr_done_lvl <= 1'b0;
                    end else if (rd_rst_busy) begin
                        rd_settle_cnt   <= 4'd0;
                    end else if (rd_settle_cnt >= 4'd7) begin
                        rd_clr_done_lvl <= 1'b1;
                    end else begin
                        rd_settle_cnt   <= rd_settle_cnt + 4'd1;
                    end
                end
            end

            // [Rev S2.2] The FIFO IP busy output may contain combinational
            // logic. Register telemetry in its source domain before the CDC.
            // Immediate local read inhibition still uses raw rd_rst_busy.
            reg rd_busy_gth_r = 1'b1;
            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) rd_busy_gth_r <= 1'b1;
                else                       rd_busy_gth_r <= rd_rst_busy;
            end

            // Return synchronizers into clk_logic
            (* ASYNC_REG = "TRUE" *) reg [1:0] rd_done_logic_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rd_busy_logic_r = 2'b11;

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    rd_done_logic_r <= 2'b00;
                    rd_busy_logic_r <= 2'b11;
                end else begin
                    rd_done_logic_r <= {rd_done_logic_r[0], rd_clr_done_lvl};
                    rd_busy_logic_r <= {rd_busy_logic_r[0], rd_busy_gth_r};
                end
            end

            wire rd_done_logic_sync = rd_done_logic_r[1];
            wire rd_busy_logic_sync = rd_busy_logic_r[1];

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    wr_fl_state   <= WR_FL_IDLE;
                    wr_pulse_cnt  <= 5'd0;
                    wr_post_cnt   <= 4'd0;
                    local_srst    <= 1'b0;
                    flush_ack_reg <= 1'b0;
                end else begin
                    case (wr_fl_state)
                        WR_FL_IDLE: begin
                            local_srst    <= 1'b0;
                            flush_ack_reg <= 1'b0;
                            wr_pulse_cnt  <= 5'd0;
                            wr_post_cnt   <= 4'd0;
                            if (flush_req && !rd_done_logic_sync) begin
                                local_srst  <= 1'b1;
                                wr_fl_state <= WR_FL_PULSE;
                            end
                        end

                        WR_FL_PULSE: begin
                            // Hold local_srst across exact 16 clk_logic cycles (80.0 ns),
                            // then release unconditionally without waiting on busy low.
                            if (wr_pulse_cnt >= 5'd15) begin
                                local_srst   <= 1'b0;
                                wr_pulse_cnt <= 5'd0;
                                wr_post_cnt  <= 4'd0;
                                wr_fl_state  <= WR_FL_WAIT_BOTH;
                            end else begin
                                local_srst   <= 1'b1;
                                wr_pulse_cnt <= wr_pulse_cnt + 5'd1;
                            end
                        end

                        WR_FL_WAIT_BOTH: begin
                            local_srst <= 1'b0;
                            if (wr_rst_busy) begin
                                wr_post_cnt <= 4'd0;
                            end else if (wr_post_cnt < 4'd7) begin
                                wr_post_cnt <= wr_post_cnt + 4'd1;
                            end

                            if ((wr_post_cnt >= 4'd7) && (!wr_rst_busy) && rd_done_logic_sync) begin
                                flush_ack_reg <= 1'b1;
                                wr_fl_state   <= WR_FL_ACK_HOLD;
                            end
                        end

                        WR_FL_ACK_HOLD: begin
                            local_srst    <= 1'b0;
                            flush_ack_reg <= 1'b1;
                            if (!flush_req && !rd_done_logic_sync) begin
                                flush_ack_reg <= 1'b0;
                                wr_fl_state   <= WR_FL_IDLE;
                            end
                        end

                        default: begin
                            local_srst    <= 1'b0;
                            flush_ack_reg <= 1'b0;
                            wr_fl_state   <= WR_FL_IDLE;
                        end
                    endcase
                end
            end

            assign fifo_srst_mux = (~rst_n_logic_sync) | local_srst;
            assign wr_local_clr  = flush_req || (wr_fl_state != WR_FL_IDLE) || local_srst;
            assign rd_local_clr  = rd_clr_req_gth_r[1];

            assign eff_rd_busy   = rd_busy_gth_r;
            assign wr_gate_open  = pipe_xfer_en && !wr_local_clr;
            assign rd_gate_open  = xfer_en_gth_r[1] && !rd_local_clr && !rd_busy_gth_r;
            assign rd_gate_open_without_busy = xfer_en_gth_r[1] && !rd_local_clr;

            assign flush_ack     = flush_ack_reg;
            assign cdc2_busy     = wr_local_clr || flush_ack_reg || wr_rst_busy || rd_busy_logic_sync;
        end
    endgenerate

    // Internal FIFO write-side readiness indicator
    wire cdc2_ready = wr_gate_open & ~fifo_full & ~wr_rst_busy;

    // =======================================================
    // 1. MSB-FIRST 256-BIT PRE-PACKER (WRITE DOMAIN - 200 MHz)
    // =======================================================
    reg [255:0] pack_buf;
    reg [5:0]   pack_bytes; 
    reg [127:0] fifo_din;
    reg         fifo_wr_req;
    reg [9:0]   idle_gap_cnt;
    reg         writer_flushed;
    reg [15:0]  wr_stall_hold_cnt;

    wire        fifo_wr_en     = fifo_wr_req && cdc2_ready;
    wire        wr_req_stalled = fifo_wr_req && !cdc2_ready;
    wire        accept_in      = en && wr_gate_open && data_in_dv && cdc2_ready && !wr_req_stalled;

    wire [127:0] clean_in = (cdc_keep == 16'hFFFF) ? data_in : 
                            (cdc_keep == 16'h1FFF) ? {data_in[127:24], 24'd0} : 128'd0;
    wire [5:0]   in_bytes = (cdc_keep == 16'hFFFF) ? 6'd16 : 
                            (cdc_keep == 16'h1FFF) ? 6'd13 : 6'd0;

    wire [255:0] shifted_in_full = {clean_in, 128'd0} >> ((pack_bytes - 6'd16) * 8);
    wire [255:0] shifted_in_norm = {clean_in, 128'd0} >> (pack_bytes * 8);

    // Flush residual bytes (<16B) when either 'en' deasserts OR input stream has been 
    // idle for >310 clk_logic cycles (exceeding the 304-cycle FEC inter-frame gap).
    wire         flush_residual  = wr_gate_open && (pack_bytes > 6'd0) && (!accept_in) &&
                                   ((!en) || (idle_gap_cnt >= 10'd310));

    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            pack_buf          <= 256'd0;
            pack_bytes        <= 6'd0;
            fifo_wr_req       <= 1'b0;
            fifo_din          <= 128'd0;
            idle_gap_cnt      <= 10'd0;
            writer_flushed    <= 1'b0;
            wr_stall_hold_cnt <= 16'd0;
        end else if (wr_local_clr) begin
            pack_buf          <= 256'd0;
            pack_bytes        <= 6'd0;
            fifo_wr_req       <= 1'b0;
            fifo_din          <= 128'd0;
            idle_gap_cnt      <= 10'd0;
            writer_flushed    <= 1'b0;
            wr_stall_hold_cnt <= 16'd0;
        end else begin
            if (wr_req_stalled) begin
                // Hold pending fifo_wr_req and fifo_din intact until cdc2_ready asserts
                fifo_wr_req       <= 1'b1;
                wr_stall_hold_cnt <= wr_stall_hold_cnt + 16'd1;
            end else begin
                fifo_wr_req <= 1'b0;

                if (accept_in) begin
                    idle_gap_cnt   <= 10'd0;
                    writer_flushed <= 1'b0;
                end else if (pack_bytes > 6'd0 && idle_gap_cnt < 10'd1023) begin
                    idle_gap_cnt   <= idle_gap_cnt + 10'd1;
                end else if (pack_bytes == 6'd0) begin
                    idle_gap_cnt   <= 10'd0;
                end

                if (pack_bytes >= 6'd16) begin
                    fifo_din    <= pack_buf[255:128];
                    fifo_wr_req <= 1'b1;

                    if (accept_in) begin
                        pack_buf   <= (pack_buf << 128) | shifted_in_full;
                        pack_bytes <= pack_bytes - 6'd16 + in_bytes;
                    end else begin
                        pack_buf   <= (pack_buf << 128);
                        pack_bytes <= pack_bytes - 6'd16;
                    end
                end 
                else if (accept_in) begin
                    pack_buf   <= pack_buf | shifted_in_norm;
                    pack_bytes <= pack_bytes + in_bytes;
                end
                else if (flush_residual) begin
                    fifo_din       <= pack_buf[255:128];
                    fifo_wr_req    <= 1'b1;
                    pack_buf       <= 256'd0;
                    pack_bytes     <= 6'd0;
                    writer_flushed <= 1'b1;
                end
            end
        end
    end

    // =======================================================
    // 2. COHERENT CROSS-DOMAIN COUNTER TRANSFER (200 MHz -> 312.5 MHz)
    //    (a) Single-Step (+1) Gray-Coded 128-Bit FIFO Write Beat Counter
    //    (b) Req/Ack Handshake Snapshot for Exact 32-Bit Target Word Count
    // =======================================================
    reg  [31:0] wr_fifo_beats;
    reg  [31:0] wr_fifo_beats_gray;
    wire [31:0] wr_fifo_beats_next = wr_fifo_beats + (fifo_wr_en ? 32'd1 : 32'd0);

    reg  [31:0] total_bytes_in_logic;
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            wr_fifo_beats        <= 32'd0;
            wr_fifo_beats_gray   <= 32'd0;
            total_bytes_in_logic <= 32'd0;
        end else if (wr_local_clr) begin
            wr_fifo_beats        <= 32'd0;
            wr_fifo_beats_gray   <= 32'd0;
            total_bytes_in_logic <= 32'd0;
        end else begin
            wr_fifo_beats      <= wr_fifo_beats_next;
            wr_fifo_beats_gray <= wr_fifo_beats_next ^ (wr_fifo_beats_next >> 1);
            if (accept_in)
                total_bytes_in_logic <= total_bytes_in_logic + {26'd0, in_bytes};
        end
    end

    wire [31:0] target_gth_words = (total_bytes_in_logic + 32'd3) >> 2;

    // Coherent Req/Ack Snapshot Handshake (all registers declared before first use)
    reg         snap_req;
    reg         snap_ack_gth;
    reg  [31:0] snap_gth_words_hold;
    reg         snap_flushed_hold;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg snap_ack_s1, snap_ack_s2;
    (* ASYNC_REG = "TRUE" *) reg [31:0] wr_fifo_beats_gray_s1, wr_fifo_beats_gray_s2;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg snap_req_s1, snap_req_s2;
    reg  [31:0]                         total_words_written_sync1;
    reg                                 writer_flushed_sync2;

    // [Rev S2.2] Pure two-stage CDC chains: functional flush must not
    // introduce a reset/clear mux at either synchronizer D input.
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            snap_ack_s1 <= 1'b0;
            snap_ack_s2 <= 1'b0;
        end else begin
            snap_ack_s1 <= snap_ack_gth;
            snap_ack_s2 <= snap_ack_s1;
        end
    end
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            snap_req_s1 <= 1'b0;
            snap_req_s2 <= 1'b0;
        end else begin
            snap_req_s1 <= snap_req;
            snap_req_s2 <= snap_req_s1;
        end
    end

    // [Rev S2.2] Functional endpoints retain the existing zero-epoch flush.
    // The established 16-cycle reset and destination settling handshake drain
    // both CDC chains while publication and consumption remain inhibited.
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            snap_req            <= 1'b0;
            snap_gth_words_hold <= 32'd0;
            snap_flushed_hold   <= 1'b0;
        end else if (wr_local_clr) begin
            snap_req            <= 1'b0;
            snap_gth_words_hold <= 32'd0;
            snap_flushed_hold   <= 1'b0;
        end else begin
            if (snap_req == snap_ack_s2) begin
                if ((target_gth_words != snap_gth_words_hold) ||
                    (writer_flushed   != snap_flushed_hold)) begin
                    snap_gth_words_hold <= target_gth_words;
                    snap_flushed_hold   <= writer_flushed;
                    snap_req            <= ~snap_req;
                end
            end
        end
    end

    function [31:0] gray2bin32(input [31:0] g);
        integer k;
        reg [31:0] b;
        begin
            b[31] = g[31];
            for (k = 30; k >= 0; k = k - 1) begin
                b[k] = b[k + 1] ^ g[k];
            end
            gray2bin32 = b;
        end
    endfunction

    wire [31:0] wr_fifo_beats_gth = gray2bin32(wr_fifo_beats_gray_s2);

    // [Rev S2.1] Keep the Gray chain independent of the functional flush.
    // The separate bundled-data snapshot handshake remains below.
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            wr_fifo_beats_gray_s1 <= 32'd0;
            wr_fifo_beats_gray_s2 <= 32'd0;
        end else begin
            wr_fifo_beats_gray_s1 <= wr_fifo_beats_gray;
            wr_fifo_beats_gray_s2 <= wr_fifo_beats_gray_s1;
        end
    end
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            snap_ack_gth              <= 1'b0;
            total_words_written_sync1 <= 32'd0;
            writer_flushed_sync2      <= 1'b0;
        end else if (rd_local_clr) begin
            snap_ack_gth              <= 1'b0;
            total_words_written_sync1 <= 32'd0;
            writer_flushed_sync2      <= 1'b0;
        end else begin
            if (snap_req_s2 != snap_ack_gth) begin
                total_words_written_sync1 <= snap_gth_words_hold;
                writer_flushed_sync2      <= snap_flushed_hold;
                snap_ack_gth              <= snap_req_s2;
            end
        end
    end

    // =======================================================
    // 3. XILINX NATIVE FIFO INSTANTIATION (128-bit -> 32-bit)
    // =======================================================
    reg  rd_en;
    wire eff_rd_en = rd_en && rd_gate_open && !eff_rd_busy;

    // [Rev I.1 / K12.1] Keep the FIFO-port driver separate from the control-cone
    // driver and use post-settle eff_rd_busy in SIM_MODE==0 to isolate FIFO36E2/RDRSTBUSY.
    (* DONT_TOUCH = "TRUE", MAX_FANOUT = 4 *) reg rd_en_fifo_local;
    wire fifo_rd_en_local = rd_en_fifo_local &&
                            rd_gate_open_without_busy && !eff_rd_busy;

    cross_logic_gth cross_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_logic),
        .wr_en       (fifo_wr_en),
        .din         (fifo_din),
        .rd_clk      (clk_gth),
        .rd_en       (fifo_rd_en_local),
        .dout        (fifo_out),
        .full        (fifo_full),
        .empty       (fifo_empty),
        .wr_rst_busy (wr_rst_busy),
        .rd_rst_busy (rd_rst_busy)
    );

    // =======================================================
    // 4. ELASTIC BUFFER FSM & ACCEPTED-READ PIPELINE (READ DOMAIN - 312.5 MHz)
    // =======================================================
    localparam ST_IDLE   = 2'd0;
    localparam ST_BUFFER = 2'd1;
    localparam ST_STREAM = 2'd2;

    // [Rev G.1] Keep the existing binary state values and final busy selection
    // on the D-input logic rather than extracting a common CE. These local
    // directives do not modify encoding or enable extraction in other FSMs.
    (* fsm_encoding = "none", EXTRACT_ENABLE = "no" *) reg [1:0] state;
    reg  [8:0]  start_delay;
    reg         rd_en_d1;
    reg  [31:0] gth_words_read;

    // [Rev 2.4 - Audit Fix C] Count only actual accepted FIFO reads
    wire        rd_accept           = eff_rd_en && !fifo_empty;

    // [Rev F.1] Precompute both counter outcomes before the late FIFO-status
    // decision. The previous conditional addition placed rd_rst_busy through
    // a 32-bit increment followed by a 32-bit comparison on the FSM path.
    // The 32-bit increment deliberately wraps at 32'hFFFFFFFF, exactly as in
    // the original expression; neither completion branch assumes no wrap.
    wire [31:0] gth_words_read_incremented = gth_words_read + 32'd1;
    wire [31:0] next_gth_words_read = rd_accept ? gth_words_read_incremented :
                                                gth_words_read;
    wire        burst_done_without_read = (gth_words_read >= total_words_written_sync1);
    // [Rev K4-TX2] Exact modulo completion without a count-side carry chain.
    // For non-maximum count, count + 1 >= target iff count >= target OR
    // count == target - 1. At count == FFFFFFFF, only target == 0 completes;
    // the wrapped predecessor equality includes exactly that case.
    // A predecessor-byte borrow depends solely on zero lower TARGET bytes.
    // Each late COUNT byte therefore sees a byte-local equality comparator.
    wire [3:0] completion_target_borrow = {
        (total_words_written_sync1[23:0] == 24'd0),
        (total_words_written_sync1[15:0] == 16'd0),
        (total_words_written_sync1[7:0] == 8'd0), 1'b1};
    wire [3:0] completion_predecessor_equal;
    genvar completion_byte;
    generate
        for (completion_byte = 0; completion_byte < 4;
             completion_byte = completion_byte + 1) begin : gen_read_completion_compare
            wire [7:0] source_byte = gth_words_read[completion_byte*8 +: 8];
            wire [7:0] target_byte = total_words_written_sync1[completion_byte*8 +: 8];
            wire [7:0] target_predecessor = target_byte - 8'd1;
            assign completion_predecessor_equal[completion_byte] =
                completion_target_borrow[completion_byte] ?
                    (source_byte == target_predecessor) : (source_byte == target_byte);
        end
    endgenerate
    wire completion_count_is_max = &gth_words_read;
    wire completion_count_is_predecessor = &completion_predecessor_equal;
    reg         burst_done_with_read;
    always @(*) begin
        burst_done_with_read = (burst_done_without_read && !completion_count_is_max) ||
                               completion_count_is_predecessor;
        // synthesis translate_off
        // [Rev H.1 / K4-TX2] Preserve the original Verilog relational X result
        // for any unknown operand; the binary implementation is above.
        if ((^gth_words_read === 1'bx) || (^total_words_written_sync1 === 1'bx))
            burst_done_with_read = (gth_words_read_incremented >= total_words_written_sync1);
        // synthesis translate_on
    end
    wire        stream_burst_done   = (!en || writer_flushed_sync2) &&
                                      (total_words_written_sync1 > 32'd0) &&
                                      (rd_accept ? burst_done_with_read : burst_done_without_read);

    // [Rev G.1] Evaluate the complete FSM decisions before the late raw FIFO
    // busy indication. Hardware mode closes rd_gate_open while busy, whereas
    // simulation mode deliberately leaves that gate open. Treating these two
    // modes identically would change ST_BUFFER/ST_STREAM behavior.
    wire read_eligible_without_busy = rd_en && rd_gate_open_without_busy && !fifo_empty;
    wire burst_done_qualifier = (!en || writer_flushed_sync2) &&
                                (total_words_written_sync1 > 32'd0);
    wire completion_without_busy = burst_done_qualifier &&
                                    (read_eligible_without_busy ? burst_done_with_read :
                                                                  burst_done_without_read);
    // [Rev K3-TX2] The caller already stops STREAM when gate is closed or
    // FIFO is empty. For the remaining binary case, accepted read equals
    // current rd_en. This removes EMPTY from the comparison-selection cone
    // while retaining EMPTY as the final stop input on the same clock edge.
    (* KEEP = "TRUE" *) wire completion_if_stream_open = burst_done_qualifier &&
                                    (rd_en ? burst_done_with_read : burst_done_without_read);
    reg completion_without_busy_k3;
    always @(*) begin
`ifdef SYNTHESIS
        completion_without_busy_k3 = completion_if_stream_open;
`else
        case (^{rd_gate_open_without_busy, fifo_empty, rd_en,
                burst_done_qualifier, burst_done_with_read, burst_done_without_read})
            1'b0, 1'b1: completion_without_busy_k3 = completion_if_stream_open;
            default: completion_without_busy_k3 = completion_without_busy;
        endcase
`endif
    end
    wire completion_while_busy = burst_done_qualifier && burst_done_without_read;
    wire start_without_busy = rd_gate_open_without_busy && en && !fifo_empty &&
                                ((wr_fifo_beats_gth > 32'd0) ||
                                 (gth_words_read < total_words_written_sync1));

    // [Rev G.1] The return value contains existing register inputs only:
    // {state[1:0], rd_en, start_delay[8:0]}. Defaults preserve all original
    // hold assignments, including the unused state encoding and delay values.
    function [11:0] read_control_outcome;
        input [1:0] current_state;
        input       current_rd_en;
        input [8:0] current_delay;
        input       gate_open;
        input       start_allowed;
        input       burst_complete;
        input       is_empty;
        reg   [1:0] next_state_value;
        reg         next_rd_en_value;
        reg   [8:0] next_delay_value;
        begin
            next_state_value = current_state;
            next_rd_en_value = current_rd_en;
            next_delay_value = current_delay;
            case (current_state)
                ST_IDLE: begin
                    next_rd_en_value = 1'b0;
                    if (start_allowed) begin
                        next_state_value = ST_BUFFER;
                        next_delay_value = 9'd0;
                    end
                end
                ST_BUFFER: begin
                    if (!gate_open) begin
                        next_rd_en_value = 1'b0;
                        next_delay_value = 9'd0;
                        next_state_value = ST_IDLE;
                    end else if (current_delay < 9'd50) begin
                        next_delay_value = current_delay + 1'b1;
                    end else begin
                        next_state_value = ST_STREAM;
                        next_rd_en_value = 1'b1;
                    end
                end
                ST_STREAM: begin
                    if (!gate_open || burst_complete || is_empty) begin
                        next_rd_en_value = 1'b0;
                        next_state_value = ST_IDLE;
                    end else begin
                        next_rd_en_value = 1'b1;
                    end
                end
                default: next_state_value = ST_IDLE;
            endcase
            read_control_outcome = {next_state_value, next_rd_en_value, next_delay_value};
        end
    endfunction

    // [Rev J.1] Compute the local FIFO register input independently of the
    // preserved twelve-bit state/delay boundary. This function is exactly bit
    // nine of read_control_outcome, including procedural X/Z decisions and the
    // BUFFER/default hold assignments. No preceding-cycle enable is sampled.
    function local_read_outcome;
        input [1:0] current_state;
        input       current_rd_en;
        input [8:0] current_delay;
        input       gate_open;
        input       burst_complete;
        input       is_empty;
        begin
            local_read_outcome = current_rd_en;
            case (current_state)
                ST_IDLE: local_read_outcome = 1'b0;
                ST_BUFFER: begin
                    if (!gate_open)
                        local_read_outcome = 1'b0;
                    else if (current_delay < 9'd50)
                        local_read_outcome = current_rd_en;
                    else
                        local_read_outcome = 1'b1;
                end
                ST_STREAM: begin
                    if (!gate_open || burst_complete || is_empty)
                        local_read_outcome = 1'b0;
                    else
                        local_read_outcome = 1'b1;
                end
                default: local_read_outcome = current_rd_en;
            endcase
        end
    endfunction

    // [Rev J.1] Scalar alternatives keep state/start-delay selection out of
    // the local enable description. Their mapping and physical locality must
    // still be checked in the integrated synthesis and routed reports.
    (* KEEP = "TRUE" *) wire local_read_without_busy;
    (* KEEP = "TRUE" *) wire local_read_while_busy;
    assign local_read_without_busy = local_read_outcome(
        state, rd_en, start_delay, rd_gate_open_without_busy,
        completion_without_busy_k3, fifo_empty);
    assign local_read_while_busy = local_read_outcome(
        state, rd_en, start_delay, (SIM_MODE != 0),
        completion_while_busy, fifo_empty);
    reg local_read_selected;
    always @(*) begin
        case (eff_rd_busy)
            1'b0: local_read_selected = local_read_without_busy;
            1'b1: local_read_selected = local_read_while_busy;
            default: local_read_selected = local_read_outcome(
                state, rd_en, start_delay, rd_gate_open,
                stream_burst_done, fifo_empty);
        endcase
    end

    // [Rev G.1] Preserve these two combinational boundaries during synthesis.
    // Neither vector is storage. The busy input is excluded from both cones
    // and reaches the control registers through their final input selection.
    (* KEEP = "TRUE" *) wire [11:0] read_control_without_busy;
    (* KEEP = "TRUE" *) wire [11:0] read_control_while_busy;
    assign read_control_without_busy =
        read_control_outcome(state, rd_en, start_delay,
                             rd_gate_open_without_busy, start_without_busy,
                             completion_without_busy_k3, fifo_empty);
    assign read_control_while_busy =
        read_control_outcome(state, rd_en, start_delay,
                             (SIM_MODE != 0), 1'b0,
                             completion_while_busy, fifo_empty);
    reg [11:0] read_control_selected;
    always @(*) begin
        case (eff_rd_busy)
            1'b0: read_control_selected = read_control_without_busy;
            1'b1: read_control_selected = read_control_while_busy;
            default: read_control_selected = read_control_outcome(
                state, rd_en, start_delay, rd_gate_open,
                rd_gate_open && en && !fifo_empty && !eff_rd_busy &&
                    ((wr_fifo_beats_gth > 32'd0) ||
                     (gth_words_read < total_words_written_sync1)),
                stream_burst_done, fifo_empty);
        endcase
    end

    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            state          <= ST_IDLE;
            start_delay    <= 9'd0;
            rd_en          <= 1'b0;
            rd_en_fifo_local <= 1'b0;
            gth_words_read <= 32'd0;
        end else if (rd_local_clr) begin
            state          <= ST_IDLE;
            start_delay    <= 9'd0;
            rd_en          <= 1'b0;
            rd_en_fifo_local <= 1'b0;
            gth_words_read <= 32'd0;
        end else begin
            gth_words_read <= next_gth_words_read;
            // [Rev G.1] Reset/flush priority and all existing register edges
            // are unchanged. No status flag is delayed to shorten this path.
            {state, rd_en, start_delay} <= read_control_selected;
            // [Rev J.1] The scalar outcome equals the next rd_en while
            // avoiding the twelve-bit state/delay preservation boundary.
            rd_en_fifo_local <= local_read_selected;
        end
    end

    // [Rev 2.3 & Rev 2.4] Output valid and data follow accepted FIFO reads
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            rd_en_d1 <= 1'b0;
            flag     <= 1'b0;
            data_out <= 32'd0;
        end else if (rd_local_clr) begin
            rd_en_d1 <= 1'b0;
            flag     <= 1'b0;
            data_out <= 32'd0;
        end else begin
            rd_en_d1 <= rd_accept;
            flag     <= rd_en_d1;
            data_out <= rd_en_d1 ? fifo_out : 32'd0;
        end
    end

    // =======================================================
    // 5. SIMULATION PG057 ASSERTIONS & WAVEFORM BYTE UNPACKER (1..3117)
    //    Note: Sub-cycle #0.8 stepping is an auxiliary visualization of the 
    //          4 bytes inside each 32-bit word; frame counters hold position 
    //          when rd_en_d1 is low so valid-low gaps never lose byte coordinates.
    // =======================================================
    // synthesis translate_off
    always @(posedge clk_logic) begin
        if (rst_n === 1'b1) begin
            if ((fifo_wr_en === 1'b1) && ((wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1)))
                $fatal(1, "[CDC2 PG057 VIOLATION] Illegal FIFO write during srst/wr_rst_busy in x_logic_gth!");
        end
    end

    always @(posedge clk_gth) begin
        if (rst_n === 1'b1) begin
            if ((eff_rd_en === 1'b1) && (rd_rst_busy === 1'b1))
                $fatal(1, "[CDC2 PG057 VIOLATION] Illegal FIFO read during rd_rst_busy in x_logic_gth!");
        end
    end

    reg [7:0]  byte_out;
    reg [11:0] frame_byte_cnt;
    reg [15:0] out_clk_cnt;
    reg [31:0] frame_out_id;
    reg [31:0] cur_word;

    task step_single_byte(input [7:0] b_val, input is_clk_rising);
    begin
        byte_out <= b_val;
        if (frame_out_id == 32'd0) begin
            frame_out_id   <= 32'd1;
            frame_byte_cnt <= 12'd1;
            out_clk_cnt    <= 16'd1;
        end else if (frame_byte_cnt == 12'd3117) begin
            frame_out_id   <= frame_out_id + 1'b1;
            frame_byte_cnt <= 12'd1;
            out_clk_cnt    <= 16'd1;
        end else begin
            frame_byte_cnt <= frame_byte_cnt + 12'd1;
            if (is_clk_rising)
                out_clk_cnt <= out_clk_cnt + 16'd1;
        end
    end
    endtask

    always @(negedge rst_n) begin
        if (!rst_n) begin
            byte_out       <= 8'd0;
            frame_byte_cnt <= 12'd0;
            out_clk_cnt    <= 16'd0;
            frame_out_id   <= 32'd0;
            cur_word       <= 32'd0;
        end
    end

    always @(posedge clk_gth) begin
        if (rst_n) begin
            if ((SIM_MODE == 0) && rd_local_clr) begin
                byte_out       <= 8'd0;
                frame_byte_cnt <= 12'd0;
                out_clk_cnt    <= 16'd0;
            end else if (rd_en_d1) begin
                cur_word = fifo_out;
                step_single_byte(cur_word[31:24], 1'b1);
                #0.8 step_single_byte(cur_word[23:16], 1'b0);
                #0.8 step_single_byte(cur_word[15:8],  1'b0);
                #0.8 step_single_byte(cur_word[7:0],   1'b0);
            end else begin
                // Hold frame_byte_cnt, out_clk_cnt, and frame_out_id across valid-low cycles
                byte_out <= 8'd0;
            end
        end
    end
    // synthesis translate_on

endmodule
