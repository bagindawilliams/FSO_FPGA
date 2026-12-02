`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : rx_logic_gth
Description  : Clock Domain Crossing 4 (CDC 4) Module.
               Transfers the decoded 16-Byte Header (8-bit, 16 cycles) and 
               1912-Byte Payload (64-bit 239 cycles -> 32-bit 478 cycles) 
               from the 200.0 MHz Baseband Decoder domain (core_rx) to the 
               312.5 MHz Deframer domain.

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder.
                 * SIM_MODE != 0 (Standalone Simulation Mode): Hard-bypasses
                   recovery flush/transfer gates so FIFO srst, write/read
                   enables, and count+2 alignment match Rev 2.3 identically.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Forms a local
                   16-cycle (80.0 ns @ 200.0 MHz) synchronous FIFO srst pulse
                   inside the clk_logic write-clock domain per AMD PG057,
                   releases srst unconditionally without waiting on busy, and
                   completes a causal 4-phase Req/Ack handshake across clk_logic
                   and clk_gth confirming both head/load wr_rst_busy == 0 and
                   head/load rd_rst_busy == 0 after srst release with zero raw
                   cross-domain combinational OR gates.

               Revision History:
               - Rev 1.0 (Initial) : Dual asynchronous FIFO CDC 4 controller 
                 (cross_logic_gth_head & cross_logic_gth_load).
               - Rev 2.0 (2026-10-22 06:55 KST) :
                 1. Updated timescale to 1ns/1ps so fractional payload byte 
                    unpacking (2493.6 ns / 1912 bytes = 1.304184 ns) is exact.
                 2. Latched header fields progressively as each byte arrives 
                    (TXFN on byte 2, RXFN on byte 4, ACK/FRAME_TYPE on byte 5)
                    and assembled all 64 bits of cdc4_MGMT_RANGE across words 
                    3, 4, and 5 so cdc4_ASCII_TAG ("Kookmin FSO "), 
                    cdc4_ETH_FCS (0xDEADBEEF), and cdc4_MGMT_RANGE 
                    (64'h4153_12D0_0000_0000) capture 100% accurately.
                 3. Clocked pld_sim_q writer on negedge clk_gth and maintained 
                    continuous 4-frame unpacking (7648 bytes) so cdc4_frame_id 
                    counts 1 -> 2 -> 3 -> 4 cleanly without 'X' glitches.
               - Rev 2.1 (2026-10-27 04:26 KST) : [Target B4.2 - SDA OISL Table 2-14 Alignment]
                 Updated cdc4_MGMT_RANGE simulation tracker to support both 
                 LSB-packed Table 2-14 bits [155:92] from mgmt_telemetry_generator.v
                 ({payload_out[27:0], mgmt_range_mid32, mgmt_range_lo4}) and 
                 MSB-packed standalone testbench vectors.
               - Rev 2.2 (2026-11-05 15:30 KST) : [Audit Fix OISL-CDC-002 - Output & Internal Monitor Delay Alignment]
                 1. Added 1-cycle alignment registers ('header_out_d1' and 'payload_out_d1')
                    so 'header' and 'payload' remain aligned with the 'count + 2' valid
                    windows ('header_dv' and 'payload_dv').
                 2. Aligned all Section 4 internal simulation monitors and SDA OISL
                    field extractors to sample 'header_out_d1' and 'payload_out_d1'.
               - Rev 2.3 (2026-11-05 16:50 KST) : [Cycle-5 Live Frame-Type Forwarding & Cycle-1 Unpacker Alignment]
                 1. Forwarded 'header_out_d1[1:0]' via 'live_frame_type' on cycle 5
                    ('out_hdr_byte_cnt == 5'd5' && 'out_pld_word_cnt == 9'd5') so
                    'cdc4_MGMT_RANGE' (64'h4153_12D0_0000_0000) latches on the exact
                    same clock edge that header byte 5 ('FRAME_TYPE == 2'b10') arrives.
                 2. Sampled post-NBA state ('#0.001') in THREAD B and THREAD C so
                    'cdc4_frame_id', 'out_pld_byte_cnt', and 'out_pld_total_bytes'
                    start on the exact first valid cycle ('out_pld_word_cnt == 1')
                    of every frame without a 1-cycle delay.
               - Rev 2.4 (2026-11-11 KST) : [Batch 2 Tahap 2C - PG057 200 MHz Write-Domain Reset & Causal 2-Side Ack]
                 1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.3
                    baseline) and coordinator ports 'pipe_xfer_en', 'flush_req',
                    'flush_ack', and 'cdc4_busy'.
                 2. Connected 'head_full', 'load_full', 'head_wr_rst_busy', and
                    'load_wr_rst_busy' on both FIFO IP cores, gating all write and
                    read enables against reset and reset-busy windows.
                 3. Implemented a 16-cycle (80.0 ns @ 200 MHz) synchronous local
                    'srst' generator in 'clk_logic' paired with causal post-release
                    read-side busy verification in 'clk_gth' so orphan headers and
                    truncated payloads are flushed atomically without stale-zero
                    false acknowledgements.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Introduce independent session-reset release in both clock domains.
    Register flush request/release levels and combined read-busy telemetry
    before CDC. Preserve the existing causal four-phase flush handshake.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev K11.1 - 2026-11-23 KST - Registered FIFO Read-Enable & DV Window]
    In SIM_MODE == 0, register rd_gate_open_q and drive rd_head, header_dv,
    rd_load, and payload_dv from exact 1-cycle count lookahead flip-flops
    (shreg_extract = "no"). Eliminates the cross_logic_gth_head FIFO18E2
    RDRSTBUSY -> LUT -> cross_logic_gth_load FIFO36E2 RDEN setup violation
    (-0.253 ns) with 100% identical frame windows and PG057 local guards.
===========================================================================
*/

module rx_logic_gth #(
    parameter integer SIM_MODE  = 1,
    parameter         st_head   = 20,
    parameter         max_head  = 37,
    parameter         st_load   = 20,
    parameter         max_load  = 499,
    parameter         max_frame = 502
)(
    // Clocks and Reset
    input  wire        clk_gth,      // 312.5 / 322.265625 MHz Read Domain (Deframer)
    input  wire        clk_logic,    // 200.0 MHz Write Domain (core_rx)
    input  wire        rst_n,

    // Batch 2 Recovery Coordinator Handshake & Transfer Gate (clk_logic domain)
    input  wire        pipe_xfer_en,
    input  wire        flush_req,
    output wire        flush_ack,
    output wire        cdc4_busy,

    // Inputs from core_rx (200.0 MHz Domain)
    input  wire        en_head,      // 16 cycles valid from RS(32,16) Decoder (16 Bytes)
    input  wire        en_load,      // 239 cycles valid from 8xRS(255,239) Decoder (1912 Bytes)
    input  wire [7:0]  header_in,    // 8-bit decoded Header
    input  wire [63:0] payload_in,   // 64-bit decoded Payload

    // Outputs to Deframer (312.5 MHz Domain)
    output wire        header_dv,    // Strictly 16 cycles valid @ 312.5 MHz (16 Bytes)
    output wire [7:0]  header,       // 8-bit Header output
    output wire        payload_dv,   // Strictly 478 cycles valid @ 312.5 MHz (1912 Bytes)
    output wire [31:0] payload       // 32-bit Payload output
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


    // =======================================================
    // READ TIMING PARAMETERS (312.5 MHz Domain)
    // Aligned with C_PRELOAD_LATENCY = 2 (Embedded Output Register):
    // - rd_head active : count = 21..36  (16 pops)  -> header_dv  : count = 23..38  (16 cycles)
    // - rd_load active : count = 21..498 (478 pops) -> payload_dv : count = 23..500 (478 cycles)
    // =======================================================
    reg [15:0] count = 16'd0;

    localparam IDLE   = 3'b001;
    localparam ACTIVE = 3'b010;
    localparam END    = 3'b100;

    reg [2:0] state;
    reg [2:0] next_state;

    wire        rd_head;
    wire [7:0]  header_out;
    wire        rd_load;
    wire [31:0] payload_out;

    wire head_full;
    wire load_full;
    wire head_empty;
    wire load_empty;
    wire head_wr_rst_busy;
    wire load_wr_rst_busy;
    wire head_rd_rst_busy;
    wire load_rd_rst_busy;

    wire fifo_srst_mux;
    wire wr_head_en;
    wire wr_load_en;
    wire rd_gate_open;
    wire rd_local_clr;

    generate
        if (SIM_MODE != 0) begin : gen_sim_cdc4_passthru
            assign fifo_srst_mux = ~rst_n;
            assign wr_head_en    = en_head;
            assign wr_load_en    = en_load;
            assign rd_gate_open  = 1'b1;
            assign rd_local_clr  = 1'b0;
            assign flush_ack     = 1'b0;
            assign cdc4_busy     = 1'b0;
        end else begin : gen_hw_cdc4_flush_ctrl
            // -----------------------------------------------------------------
            // A. Write-Domain (clk_logic = 200.0 MHz) PG057 Local srst Generator
            //    16 cycles @ 200.0 MHz = exact 80.0 ns synchronous srst pulse
            // -----------------------------------------------------------------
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
            reg        flush_ack_reg   = 1'b0;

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

            // -----------------------------------------------------------------
            // B. Read-Domain (clk_gth) Causal Post-Release Busy Verification
            //    Only qualifies rd_rst_busy == 0 AFTER srst_released_lvl arrives!
            // -----------------------------------------------------------------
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
                        // Wait until the full 80 ns local_srst pulse has asserted and released
                        rd_settle_cnt   <= 4'd0;
                        rd_clr_done_lvl <= 1'b0;
                    end else if (head_rd_rst_busy || load_rd_rst_busy) begin
                        rd_settle_cnt   <= 4'd0;
                    end else if (rd_settle_cnt >= 4'd7) begin
                        rd_clr_done_lvl <= 1'b1;
                    end else begin
                        rd_settle_cnt   <= rd_settle_cnt + 4'd1;
                    end
                end
            end

            // Return synchronizer for read-domain completion & busy telemetry into clk_logic
            (* ASYNC_REG = "TRUE" *) reg [1:0] rd_done_logic_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rd_busy_logic_r = 2'b11;
            wire rd_any_busy_gth = head_rd_rst_busy || load_rd_rst_busy;
            // [Rev S2.1] Combine same-domain FIFO flags before a source
            // register; the destination synchronizer receives a single FF Q.
            // The existing causal flush handshake absorbs this one-cycle delay.
            reg rd_any_busy_gth_r = 1'b1;
            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) begin
                    rd_any_busy_gth_r <= 1'b1;
                end else begin
                    rd_any_busy_gth_r <= rd_any_busy_gth;
                end
            end

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    rd_done_logic_r <= 2'b00;
                    rd_busy_logic_r <= 2'b11;
                end else begin
                    rd_done_logic_r <= {rd_done_logic_r[0], rd_clr_done_lvl};
                    rd_busy_logic_r <= {rd_busy_logic_r[0], rd_any_busy_gth_r};
                end
            end

            wire rd_done_logic_sync = rd_done_logic_r[1];
            wire rd_busy_logic_sync = rd_busy_logic_r[1];
            wire wr_any_busy_logic  = head_wr_rst_busy || load_wr_rst_busy;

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
                            // Start strictly 1 flush execution after prior 4-phase handshake returned to 0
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
                            if (wr_any_busy_logic) begin
                                wr_post_cnt <= 4'd0;
                            end else if (wr_post_cnt < 4'd7) begin
                                wr_post_cnt <= wr_post_cnt + 4'd1;
                            end

                            if ((wr_post_cnt >= 4'd7) && (!wr_any_busy_logic) && rd_done_logic_sync) begin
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

            wire wr_local_clr = flush_req || (wr_fl_state != WR_FL_IDLE) || local_srst;
            wire wr_gate_open = pipe_xfer_en && !wr_local_clr;

            assign fifo_srst_mux = (~rst_n_logic_sync) | local_srst;
            assign wr_head_en    = en_head && wr_gate_open && !head_full && !head_wr_rst_busy;
            assign wr_load_en    = en_load && wr_gate_open && !load_full && !load_wr_rst_busy;

            assign rd_local_clr  = rd_clr_req_gth_r[1];
            reg rd_gate_open_q = 1'b0;
            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n)
                    rd_gate_open_q <= 1'b0;
                else
                    rd_gate_open_q <= xfer_en_gth_r[1] && !rd_clr_req_gth_r[1] &&
                                      !head_rd_rst_busy && !load_rd_rst_busy;
            end
            assign rd_gate_open  = rd_gate_open_q;

            assign flush_ack     = flush_ack_reg;
            assign cdc4_busy     = wr_local_clr || flush_ack_reg || wr_any_busy_logic || rd_busy_logic_sync;
        end
    endgenerate

    // [Rev 2.2 - OISL-CDC-002] Preserve the FIFO output word while valid advances
    // to the count+2 window so Byte 1 / Word 1 is never skipped.
    reg [7:0]  header_out_d1;
    reg [31:0] payload_out_d1;
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            header_out_d1  <= 8'd0;
            payload_out_d1 <= 32'd0;
        end else if (rd_local_clr) begin
            header_out_d1  <= 8'd0;
            payload_out_d1 <= 32'd0;
        end else begin
            header_out_d1  <= header_out;
            payload_out_d1 <= payload_out;
        end
    end

    // 1. Read Control State Machine (312.5 MHz)
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (~clk_gth_session_rst_n)
            state <= IDLE;
        else if (rd_local_clr || !rd_gate_open)
            state <= IDLE;
        else
            state <= next_state;
    end

    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (~clk_gth_session_rst_n)
            count <= 16'd0;
        else if (rd_local_clr || !rd_gate_open)
            count <= 16'd0;
        else if (state == ACTIVE)
            count <= count + 1'b1;
        else
            count <= 16'd0;
    end

    always @(*) begin
        case (state)
            IDLE: begin
                if (rd_gate_open && ~head_empty && ~load_empty && ~head_rd_rst_busy && ~load_rd_rst_busy)
                    next_state = ACTIVE;
                else
                    next_state = IDLE;
            end
            ACTIVE: begin
                if (!rd_gate_open)
                    next_state = IDLE;
                else if (count < max_frame)
                    next_state = ACTIVE;
                else
                    next_state = END;
            end
            END:     next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    // 2. FIFO Read Enable & 2-Cycle Latency Aligned Outputs
    // [Rev K11.1] Exact 1-cycle count lookahead FFs decouple cross-FIFO RDEN cones!
    generate
        if (SIM_MODE != 0) begin : gen_sim_rd_windows
            assign rd_head    = rd_gate_open && (state == ACTIVE) && (count > st_head && count < max_head);
            assign header_dv  = rd_gate_open && (state == ACTIVE) && (count > st_head + 2 && count < max_head + 2);
            assign rd_load    = rd_gate_open && (state == ACTIVE) && (count > st_load && count < max_load);
            assign payload_dv = rd_gate_open && (state == ACTIVE) && (count > st_load + 2 && count < max_load + 2);
        end else begin : gen_hw_registered_rd_windows
            (* shreg_extract = "no" *) reg rd_head_q    = 1'b0;
            (* shreg_extract = "no" *) reg header_dv_q  = 1'b0;
            (* shreg_extract = "no" *) reg rd_load_q    = 1'b0;
            (* shreg_extract = "no" *) reg payload_dv_q = 1'b0;
            wire stay_active_next = (!rd_local_clr) && rd_gate_open &&
                                    (state == ACTIVE) && (count < max_frame);

            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (~clk_gth_session_rst_n) begin
                    rd_head_q    <= 1'b0;
                    header_dv_q  <= 1'b0;
                    rd_load_q    <= 1'b0;
                    payload_dv_q <= 1'b0;
                end else if (rd_local_clr || !rd_gate_open) begin
                    rd_head_q    <= 1'b0;
                    header_dv_q  <= 1'b0;
                    rd_load_q    <= 1'b0;
                    payload_dv_q <= 1'b0;
                end else begin
                    rd_head_q    <= stay_active_next && (count >= st_head)     && (count < (max_head - 1));
                    header_dv_q  <= stay_active_next && (count >= st_head + 2) && (count < (max_head + 1));
                    rd_load_q    <= stay_active_next && (count >= st_load)     && (count < (max_load - 1));
                    payload_dv_q <= stay_active_next && (count >= st_load + 2) && (count < (max_load + 1));
                end
            end

            assign rd_head    = rd_head_q && !head_rd_rst_busy;
            assign header_dv  = header_dv_q;
            assign rd_load    = rd_load_q && !load_rd_rst_busy;
            assign payload_dv = payload_dv_q;
        end
    endgenerate
    assign header  = (header_dv)  ? header_out_d1  : 8'd0;
    assign payload = (payload_dv) ? payload_out_d1 : 32'd0;

    // 3. Asynchronous FIFO Instantiations
    cross_logic_gth_head cross_head_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_logic),
        .wr_en       (wr_head_en),
        .din         (header_in),
        .rd_clk      (clk_gth),
        .rd_en       (rd_head),
        .dout        (header_out),
        .full        (head_full),
        .empty       (head_empty),
        .wr_rst_busy (head_wr_rst_busy),
        .rd_rst_busy (head_rd_rst_busy)
    );

    cross_logic_gth_load cross_load_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_logic),
        .wr_en       (wr_load_en),
        .din         (payload_in),
        .rd_clk      (clk_gth),
        .rd_en       (rd_load),
        .dout        (payload_out),
        .full        (load_full),
        .empty       (load_empty),
        .wr_rst_busy (load_wr_rst_busy),
        .rd_rst_busy (load_rd_rst_busy)
    );

    // =======================================================
    // 4. SIMULATION ASSERTIONS, TRACKERS & SDA OISL FIELD EXTRACTORS
    //    [Rev 2.2 & Rev 2.3] Aligned to 'header_out_d1' & 'payload_out_d1'
    // =======================================================
    // synthesis translate_off
    always @(posedge clk_logic) begin
        if ((rst_n === 1'b1) && (SIM_MODE == 0)) begin
            if ((wr_head_en === 1'b1) && ((head_wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1)))
                $fatal(1, "[CDC4 PG057 VIOLATION] Illegal header FIFO write during srst/wr_rst_busy in rx_logic_gth!");
            if ((wr_load_en === 1'b1) && ((load_wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1)))
                $fatal(1, "[CDC4 PG057 VIOLATION] Illegal payload FIFO write during srst/wr_rst_busy in rx_logic_gth!");
        end
    end

    always @(posedge clk_gth) begin
        if (rst_n === 1'b1) begin
            if ((rd_head === 1'b1) && (head_rd_rst_busy === 1'b1))
                $fatal(1, "[CDC4 PG057 VIOLATION] Illegal header FIFO read during rd_rst_busy in rx_logic_gth!");
            if ((rd_load === 1'b1) && (load_rd_rst_busy === 1'b1))
                $fatal(1, "[CDC4 PG057 VIOLATION] Illegal payload FIFO read during rd_rst_busy in rx_logic_gth!");
        end
    end

    wire [4:0]  out_hdr_byte_cnt = header_dv  ? (count - (st_head + 16'd2)) : 5'd0;  // 1..16 Bytes
    wire [8:0]  out_pld_word_cnt = payload_dv ? (count - (st_load + 16'd2)) : 9'd0;  // 1..478 Words

    reg  [7:0]  hdr_buf [0:15];
    reg  [15:0] cdc4_TXFN;
    reg  [15:0] cdc4_RXFN;
    reg         cdc4_ACK;
    reg         cdc4_ACK_VALID;
    reg  [1:0]  cdc4_FRAME_TYPE; // 01=DATA, 00=IDLE, 10=MGMT
    reg  [39:0] cdc4_TX_TS;
    reg  [5:0]  cdc4_TOD_SEC;
    reg  [2:0]  cdc4_TS_APPLIES;
    reg  [3:0]  cdc4_FCCH_OP;
    reg  [15:0] cdc4_FCCH_PL;
    reg  [15:0] cdc4_HDR_CRC16;

    reg  [31:0] cdc4_FSO_PLD_HDR;
    reg  [31:0] cdc4_FSO_PKT_HDR;
    reg  [95:0] cdc4_ASCII_TAG;
    reg  [31:0] cdc4_ETH_FCS;
    reg  [63:0] cdc4_MGMT_RANGE;
    reg  [31:0] cdc4_PLD_CRC32;

    reg  [3:0]  mgmt_range_hi4;
    reg  [3:0]  mgmt_range_lo4;
    reg  [31:0] mgmt_range_mid32;

    // [Rev 2.3] Forward header_out_d1[1:0] on cycle 5 so payload word 5 sees the
    // current frame's FRAME_TYPE on the exact same rising clock edge.
    wire [1:0]  live_frame_type = (header_dv && (out_hdr_byte_cnt == 5'd5)) ?
                                  header_out_d1[1:0] : cdc4_FRAME_TYPE;

    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (~clk_gth_session_rst_n) begin
            cdc4_TXFN        <= 16'd0;
            cdc4_RXFN        <= 16'd0;
            cdc4_ACK         <= 1'b0;
            cdc4_ACK_VALID   <= 1'b0;
            cdc4_FRAME_TYPE  <= 2'd0;
            cdc4_TX_TS       <= 40'd0;
            cdc4_TOD_SEC     <= 6'd0;
            cdc4_TS_APPLIES  <= 3'd0;
            cdc4_FCCH_OP     <= 4'd0;
            cdc4_FCCH_PL     <= 16'd0;
            cdc4_HDR_CRC16   <= 16'd0;
            cdc4_FSO_PLD_HDR <= 32'd0;
            cdc4_FSO_PKT_HDR <= 32'd0;
            cdc4_ASCII_TAG   <= 96'd0;
            cdc4_ETH_FCS     <= 32'd0;
            cdc4_MGMT_RANGE  <= 64'd0;
            cdc4_PLD_CRC32   <= 32'd0;
            mgmt_range_hi4   <= 4'd0;
            mgmt_range_lo4   <= 4'd0;
            mgmt_range_mid32 <= 32'd0;
        end else begin
            // 1. Progressive Header Field Extraction (Aligned with header_out_d1)
            if (header_dv) begin
                hdr_buf[out_hdr_byte_cnt - 5'd1] <= header_out_d1;
                case (out_hdr_byte_cnt)
                    5'd2:  cdc4_TXFN <= {header_out_d1, hdr_buf[0]};
                    5'd4:  cdc4_RXFN <= {header_out_d1, hdr_buf[2]};
                    5'd5: begin
                        cdc4_ACK        <= header_out_d1[3];
                        cdc4_ACK_VALID  <= header_out_d1[2];
                        cdc4_FRAME_TYPE <= header_out_d1[1:0];
                    end
                    5'd10: cdc4_TX_TS     <= {header_out_d1, hdr_buf[8], hdr_buf[7], hdr_buf[6], hdr_buf[5]};
                    5'd11: cdc4_TOD_SEC   <= header_out_d1[5:0];
                    5'd12: begin
                        cdc4_TS_APPLIES <= header_out_d1[6:4];
                        cdc4_FCCH_OP    <= header_out_d1[3:0];
                    end
                    5'd14: cdc4_FCCH_PL   <= {header_out_d1, hdr_buf[12]};
                    5'd16: cdc4_HDR_CRC16 <= {hdr_buf[14], header_out_d1};
                endcase
            end

            // 2. Payload Marker Extraction (Aligned with payload_out_d1 & live_frame_type)
            if (payload_dv) begin
                if (out_pld_word_cnt == 9'd1) cdc4_FSO_PLD_HDR <= payload_out_d1;
                if (out_pld_word_cnt == 9'd2) cdc4_FSO_PKT_HDR <= payload_out_d1;

                // Frame 1 (DAT1): Extract 12-Byte ASCII Tag "Kookmin FSO " (Words 13, 14, 15)
                if (out_pld_word_cnt == 9'd13 && cdc4_TXFN == 16'd1)
                    cdc4_ASCII_TAG[95:64] <= payload_out_d1;
                if (out_pld_word_cnt == 9'd14 && cdc4_TXFN == 16'd1)
                    cdc4_ASCII_TAG[63:32] <= payload_out_d1;
                if (out_pld_word_cnt == 9'd15 && cdc4_TXFN == 16'd1)
                    cdc4_ASCII_TAG[31:0]  <= payload_out_d1;

                // Frame 2 (DAT2): Extract Ethernet FCS 0xDEADBEEF at 100th segment byte (Word 26 or Word 27)
                if ((out_pld_word_cnt == 9'd26 || out_pld_word_cnt == 9'd27) &&
                    (cdc4_TXFN == 16'd2) && (payload_out_d1 == 32'hDEAD_BEEF))
                    cdc4_ETH_FCS <= payload_out_d1;

                // Frame 4 (MGMT): Extract 64-bit IEEE-754 Range (64'h4153_12D0_0000_0000) across Words 3, 4, 5
                if (out_pld_word_cnt == 9'd3) begin
                    mgmt_range_hi4 <= payload_out_d1[3:0];
                    mgmt_range_lo4 <= payload_out_d1[31:28];
                end
                if (out_pld_word_cnt == 9'd4)
                    mgmt_range_mid32 <= payload_out_d1;
                if (out_pld_word_cnt == 9'd5 && live_frame_type == 2'b10) begin
                    if (mgmt_range_hi4 != 4'd0)
                        cdc4_MGMT_RANGE <= {mgmt_range_hi4, mgmt_range_mid32, payload_out_d1[31:4]};
                    else
                        cdc4_MGMT_RANGE <= {payload_out_d1[27:0], mgmt_range_mid32, mgmt_range_lo4};
                end

                // Final 32-bit Word (Word 478): Extract FSO Payload CRC-32
                if (out_pld_word_cnt == 9'd478)
                    cdc4_PLD_CRC32 <= payload_out_d1;
            end
        end
    end

    // 3. Race-Free Post-NBA Queue Writer & Per-Frame Aligned Unpacker (1..1912 Bytes/frame)
    reg [7:0]  pld_sim_q [0:16383];
    integer    pld_wr_ptr, pld_rd_ptr;
    integer    f_u, b_u;
    reg        pld_unpack_active;

    reg [7:0]  out_pld_byte_stream;
    reg [11:0] out_pld_byte_cnt;    // Counts strictly 1 to 1912 per frame
    reg [15:0] out_pld_total_bytes; // Counts 1 to 7648 (4 x 1912 Bytes)
    reg [31:0] cdc4_frame_id;       // Active Frame ID (1, 2, 3, 4)

    initial begin
        pld_wr_ptr          = 0;
        pld_rd_ptr          = 0;
        pld_unpack_active   = 1'b0;
        out_pld_byte_stream = 8'd0;
        out_pld_byte_cnt    = 12'd0;
        out_pld_total_bytes = 16'd0;
        cdc4_frame_id       = 32'd0;
    end

    // THREAD B: Post-NBA Queue Writer (#0.001 after posedge clk_gth when payload_dv & payload_out_d1 are valid)
    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (~clk_gth_session_rst_n) begin
            pld_wr_ptr = 0;
        end else begin
            #0.001;
            if (payload_dv && ((pld_wr_ptr + 4) <= 16384)) begin
                pld_sim_q[pld_wr_ptr + 0] = payload_out_d1[31:24];
                pld_sim_q[pld_wr_ptr + 1] = payload_out_d1[23:16];
                pld_sim_q[pld_wr_ptr + 2] = payload_out_d1[15:8];
                pld_sim_q[pld_wr_ptr + 3] = payload_out_d1[7:0];
                pld_wr_ptr                = pld_wr_ptr + 4;
            end
        end
    end

    // THREAD C: Per-Frame Aligned Unpacker (Starts on exact Word 1 rising edge of each frame)
    real next_cdc4_edge_ns;
    always @(posedge clk_gth) begin
        #0.002; // Evaluate right after NBA and THREAD B queue write on Word 1
        if (!rst_n) begin
            pld_rd_ptr          = 0;
            out_pld_byte_stream = 8'd0;
            out_pld_byte_cnt    = 12'd0;
            out_pld_total_bytes = 16'd0;
            cdc4_frame_id       = 32'd0;
            pld_unpack_active   = 1'b0;
        end else if (rst_n && payload_dv && (out_pld_word_cnt == 9'd1) && !pld_unpack_active && (out_pld_total_bytes < 16'd7648)) begin
            pld_unpack_active = 1'b1;
            for (f_u = 1; f_u <= 4; f_u = f_u + 1) begin
                if (f_u > 1) begin
                    wait((!rst_n) || (payload_dv && (out_pld_word_cnt == 9'd1)));
                    #0.002;
                end
                if (rst_n) begin
                    cdc4_frame_id     = f_u;
                    next_cdc4_edge_ns = $realtime;
                    for (b_u = 1; b_u <= 1912; b_u = b_u + 1) begin
                        while (rst_n && (pld_rd_ptr >= pld_wr_ptr)) #0.1;
                        if (rst_n) begin
                            out_pld_byte_stream = pld_sim_q[pld_rd_ptr];
                            pld_rd_ptr          = pld_rd_ptr + 1;
                            out_pld_byte_cnt    = b_u[11:0];
                            out_pld_total_bytes = out_pld_total_bytes + 16'd1;

                            next_cdc4_edge_ns = next_cdc4_edge_ns + (2493.6 / 1912.0);
                            #((next_cdc4_edge_ns - $realtime) > 0.0 ? (next_cdc4_edge_ns - $realtime) : 0.001);
                        end
                    end
                end
            end
            if (!rst_n) begin
                pld_rd_ptr          = 0;
                out_pld_total_bytes = 16'd0;
            end
            out_pld_byte_stream = 8'd0;
            out_pld_byte_cnt    = 12'd0;
            cdc4_frame_id       = 32'd0;
            pld_unpack_active   = 1'b0;
        end
    end
    // synthesis translate_on

endmodule