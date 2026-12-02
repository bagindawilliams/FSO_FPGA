`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : rx_gth_logic
Description  : Clock Domain Crossing 3 (CDC 3) Receiver Subsystem.
               - Bridges the 312.5 MHz 32-bit GTH RX stream to the 200.0 MHz 
                 128-bit Baseband FEC Core RX domain (demux_preamble_128.v) 
                 via the cross_gth_logic asynchronous FIFO IP core.
               - Uses a 25/64 fractional rate pacer in the 200.0 MHz domain so 
                 the 128-bit readout matches the incoming 10.0 Gbps rate 
                 (3.2 ns/word * 4 = 12.8 ns per 128-bit word = 2.56 clocks @ 200 MHz).

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder.
                 * SIM_MODE != 0 (Standalone Simulation Mode): Hard-bypasses
                   recovery flush/gate controls so FIFO srst, write/read
                   enables, and 25/64 pacing remain 100% cycle-identical to
                   Rev 2.5.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Generates local
                   synchronous FIFO srst strictly inside the clk_gth (rx0_clk)
                   write-clock domain per AMD PG057 (16 clk_gth cycles ~=
                   49.65 ns @ 322.265625 MHz) under a 4-phase return-to-zero
                   Req/Ack handshake (flush_req <-> flush_ack). Confirms
                   completion across both wr_rst_busy and rd_rst_busy via
                   proper 2-FF ASYNC_REG synchronizers with zero raw
                   cross-domain combinational OR gates.

               Revision Notes:
               1. Added a 32-cycle read pre-buffer (ST_BUFFER) so the 200 MHz 
                  read domain starts cleanly after initial words are queued.
               2. Synchronized 'out_clk_cnt', 'out_word128_cnt', 'frame_out_id',
                  'frame_byte_cnt' (1..3117), and 'byte_out' to start on the 
                  exact same clock edge when 'flag' first asserts high.
               3. [Rev 2026-10-21 13:55 KST]: Registered 'fifo_out' into 
                  'fifo_out_d1' to match 'flag' (rd_en_d2) latency and added 
                  25/64 fractional rate pacer.
               4. [Rev 2026-10-21 14:02 KST]: Separated sim_byte_q writer thread
                  from unpacker thread and initialized rate_acc to 7'd63.
               5. [Rev 2026-10-21 14:10 KST]: Clocked THREAD B (sim_byte_q 
                  writer) on 'negedge clk_logic' (2.5 ns ahead of posedge 
                  clk_logic) so every 128-bit word from fifo_out is queued 
                  2.5 ns before THREAD C's 0.8 ns byte unpacker reaches the 
                  320.0 ns (400-byte / 25-word) LCM boundary. This completely 
                  eliminates the periodic 1-byte red 'X' glitches at bytes 
                  401, 801, 1201, etc.
  - Rev 2.3 (2026-10-29 12:39 KST) : [Audit Fix F02 - Unlimited Continuous Read]
    1. Preserved 100% of the original module structure, ports, and waveform trackers.
    2. Removed '&& (rd_word_cnt < 11'd780)' from 'rd_en' and incremented 'rd_word_cnt'
       strictly on accepted reads (if (rd_en)), eliminating the 3,248-cycle gap 
       after 780 words during continuous multi-frame operation.
  - Rev 2.4 (2026-11-05 15:30 KST) : [Audit Fix BASELINE26-CDC3-01 - Read Pipeline Alignment]
    Aligned the 200 MHz read FSM (ST_IDLE -> ST_BUFFER -> ST_READ), registered
    'fifo_out' into 'fifo_out_d1' aligned with 'flag = rd_en_d2', and guarded
    simulation THREAD C so it never reads past 'sim_wr_ptr'.
  - Rev 2.5 (2026-11-05 15:55 KST) : [Audit Section 1 Fix - Pure GTH Write Qualification Without Synthetic Flush]
    Removed automatic zero-flush logic ('EOS_IDLE_CYCLES' and active 'tail_flushing')
    from the FIFO write datapath so 'fifo_wr_en = en && !fifo_full && !wr_rst_busy'
    and 'fifo_din = data_in' write strictly authentic GTH RX words when 'en' is high,
    preserving byte alignment across arbitrary 'en == 0' pauses.
  - Rev 2.6 (2026-11-11 KST) : [Batch 2 Tahap 2B - PG057 Write-Domain Local Reset & 4-Phase Req/Ack Handshake]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.5 baseline)
       and coordinator ports 'pipe_xfer_en', 'flush_req', 'flush_ack', and
       'cdc3_busy'.
    2. Implemented a 1-execution-per-request write-domain reset FSM in 'clk_gth'
       (16-cycle local 'srst' pulse, unconditional release without waiting on
       busy, and verified 'wr_rst_busy == 0' completion) paired with a 4-phase
       return-to-zero 'clk_logic' handshake confirming both write-side and
       read-side reset completion before re-opening transfers.
    3. Added simulation protocol assertions forbidding FIFO writes/reads during
       reset or reset-busy windows while keeping Section 4 trackers reset-safe.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Introduce independent session-reset release in both clock domains.
    Preserve the existing four-phase flush handshake and FIFO interfaces.
    Retain SIM_MODE reset behavior and the hardware reset-pulse contract.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev S2.2 - 2026-11-14 KST - ETRI CDC Closure Candidate]
    Register FIFO write-busy telemetry in clk_gth before its two-stage return
    synchronizer. Immediate FIFO write inhibition and local reset completion
    still use raw wr_rst_busy. Preserve all parameters, ports, 25/64 pacing,
    data alignment, and the existing four-phase flush counters.
    Validation: directed local regression; Vivado CDC and timing remain pending.
===========================================================================
*/

module rx_gth_logic #(
    parameter integer SIM_MODE = 1
)(
    input  wire         clk_gth,      // 312.5 / 322.265625 MHz Write Clock (from gth64b66b_rx)
    input  wire         clk_logic,    // 200.0 MHz Read Clock (to core_rx)
    input  wire         rst_n,

    // Batch 2 Recovery Coordinator Handshake & Transfer Gate (clk_logic domain)
    input  wire         pipe_xfer_en,
    input  wire         flush_req,
    output wire         flush_ack,
    output wire         cdc3_busy,

    input  wire         en,           // Continuous valid from gth64b66b_rx
    input  wire [31:0]  data_in,      // Continuous 32-bit data from gth64b66b_rx
    output wire         flag,         // 128-bit valid flag to core_rx
    output wire [127:0] data_out      // 128-bit data stream to core_rx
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
    // 1. PER-DOMAIN RESET & 4-PHASE FLUSH HANDSHAKE (PG057)
    // =======================================================
    wire         fifo_full;
    wire         fifo_empty;
    wire         wr_rst_busy;
    wire         rd_rst_busy;
    wire [127:0] fifo_out;
    wire         rd_en;

    wire         fifo_srst_mux;
    wire         wr_gate_open;
    wire         rd_gate_open;
    wire         wr_local_clr;
    wire         rd_local_clr;

    generate
        if (SIM_MODE != 0) begin : gen_sim_cdc3_passthru
            assign fifo_srst_mux = ~rst_n;
            assign wr_gate_open  = 1'b1;
            assign rd_gate_open  = 1'b1;
            assign wr_local_clr  = 1'b0;
            assign rd_local_clr  = 1'b0;
            assign flush_ack     = 1'b0;
            assign cdc3_busy     = 1'b0;
        end else begin : gen_hw_cdc3_flush_ctrl
            // -----------------------------------------------------------------
            // 1A. Write-Domain (clk_gth) Synchronizers & Local PG057 srst FSM
            //     16 cycles @ 322.265625 MHz ~= 49.65 ns synchronous srst pulse
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] rst_n_gth_r    = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] xfer_en_gth_r  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] flush_req_gth_r= 2'b00;

            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) begin
                    rst_n_gth_r     <= 2'b00;
                    xfer_en_gth_r   <= 2'b00;
                    flush_req_gth_r <= 2'b00;
                end else begin
                    rst_n_gth_r     <= {rst_n_gth_r[0],     1'b1};
                    xfer_en_gth_r   <= {xfer_en_gth_r[0],   pipe_xfer_en};
                    flush_req_gth_r <= {flush_req_gth_r[0], flush_req};
                end
            end

            wire rst_n_gth_sync   = rst_n_gth_r[1];
            wire wr_xfer_en_sync  = xfer_en_gth_r[1];
            wire req_gth_sync     = flush_req_gth_r[1];

            localparam [1:0] WR_FL_IDLE      = 2'd0;
            localparam [1:0] WR_FL_PULSE     = 2'd1;
            localparam [1:0] WR_FL_WAIT_DONE = 2'd2;
            localparam [1:0] WR_FL_HOLD_ACK  = 2'd3;

            reg [1:0] wr_fl_state       = WR_FL_IDLE;
            reg [4:0] wr_pulse_cnt      = 5'd0;
            reg [3:0] wr_post_cnt       = 4'd0;
            reg       local_srst        = 1'b0;
            reg       wr_flush_done_lvl = 1'b0;

            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) begin
                    wr_fl_state       <= WR_FL_IDLE;
                    wr_pulse_cnt      <= 5'd0;
                    wr_post_cnt       <= 4'd0;
                    local_srst        <= 1'b0;
                    wr_flush_done_lvl <= 1'b0;
                end else begin
                    case (wr_fl_state)
                        WR_FL_IDLE: begin
                            local_srst        <= 1'b0;
                            wr_flush_done_lvl <= 1'b0;
                            wr_pulse_cnt      <= 5'd0;
                            wr_post_cnt       <= 4'd0;
                            if (req_gth_sync) begin
                                local_srst  <= 1'b1;
                                wr_fl_state <= WR_FL_PULSE;
                            end
                        end

                        WR_FL_PULSE: begin
                            // Hold local_srst high across 16 clk_gth cycles (0..15), then
                            // release unconditionally without waiting on wr_rst_busy low.
                            if (wr_pulse_cnt >= 5'd15) begin
                                local_srst   <= 1'b0;
                                wr_pulse_cnt <= 5'd0;
                                wr_post_cnt  <= 4'd0;
                                wr_fl_state  <= WR_FL_WAIT_DONE;
                            end else begin
                                local_srst   <= 1'b1;
                                wr_pulse_cnt <= wr_pulse_cnt + 5'd1;
                            end
                        end

                        WR_FL_WAIT_DONE: begin
                            local_srst <= 1'b0;
                            // Confirm wr_rst_busy has settled continuously low after release
                            if (wr_rst_busy) begin
                                wr_post_cnt <= 4'd0;
                            end else if (wr_post_cnt >= 4'd4) begin
                                wr_flush_done_lvl <= 1'b1;
                                wr_fl_state       <= WR_FL_HOLD_ACK;
                            end else begin
                                wr_post_cnt <= wr_post_cnt + 4'd1;
                            end
                        end

                        WR_FL_HOLD_ACK: begin
                            local_srst        <= 1'b0;
                            wr_flush_done_lvl <= 1'b1;
                            // 4-phase return-to-zero: hold done high until request drops
                            if (!req_gth_sync) begin
                                wr_flush_done_lvl <= 1'b0;
                                wr_fl_state       <= WR_FL_IDLE;
                            end
                        end

                        default: begin
                            local_srst        <= 1'b0;
                            wr_flush_done_lvl <= 1'b0;
                            wr_fl_state       <= WR_FL_IDLE;
                        end
                    endcase
                end
            end

            // [Rev S2.2] Launch busy telemetry from a clk_gth register so
            // FIFO IP combinational reset logic does not precede the CDC chain.
            reg wr_busy_gth_r = 1'b1;
            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) wr_busy_gth_r <= 1'b1;
                else                       wr_busy_gth_r <= wr_rst_busy;
            end

            // -----------------------------------------------------------------
            // 1B. Read-Domain (clk_logic) Completion Confirmation & 4-Phase Ack
            //     Synchronizes write-domain completion & busy before combining
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] wr_done_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] wr_busy_sync_r = 2'b11;

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    wr_done_sync_r <= 2'b00;
                    wr_busy_sync_r <= 2'b11;
                end else begin
                    wr_done_sync_r <= {wr_done_sync_r[0], wr_flush_done_lvl};
                    wr_busy_sync_r <= {wr_busy_sync_r[0], wr_busy_gth_r};
                end
            end

            wire wr_done_logic_sync = wr_done_sync_r[1];
            wire wr_busy_logic_sync = wr_busy_sync_r[1];

            localparam [1:0] RD_FL_IDLE     = 2'd0;
            localparam [1:0] RD_FL_WAIT_WR  = 2'd1;
            localparam [1:0] RD_FL_WAIT_RD  = 2'd2;
            localparam [1:0] RD_FL_ACK_HOLD = 2'd3;

            reg [1:0] rd_fl_state   = RD_FL_IDLE;
            reg [3:0] rd_settle_cnt = 4'd0;
            reg       flush_ack_reg = 1'b0;

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    rd_fl_state   <= RD_FL_IDLE;
                    rd_settle_cnt <= 4'd0;
                    flush_ack_reg <= 1'b0;
                end else begin
                    case (rd_fl_state)
                        RD_FL_IDLE: begin
                            flush_ack_reg <= 1'b0;
                            rd_settle_cnt <= 4'd0;
                            // Accept new flush request only after prior 4-phase cycle fully returned to 0
                            if (flush_req && !wr_done_logic_sync) begin
                                rd_fl_state <= RD_FL_WAIT_WR;
                            end
                        end

                        RD_FL_WAIT_WR: begin
                            flush_ack_reg <= 1'b0;
                            rd_settle_cnt <= 4'd0;
                            if (wr_done_logic_sync) begin
                                rd_fl_state <= RD_FL_WAIT_RD;
                            end
                        end

                        RD_FL_WAIT_RD: begin
                            // Require both rd_rst_busy and synchronized wr_rst_busy low for 4 cycles
                            if (rd_rst_busy || wr_busy_logic_sync) begin
                                rd_settle_cnt <= 4'd0;
                            end else if (rd_settle_cnt >= 4'd3) begin
                                flush_ack_reg <= 1'b1;
                                rd_fl_state   <= RD_FL_ACK_HOLD;
                            end else begin
                                rd_settle_cnt <= rd_settle_cnt + 4'd1;
                            end
                        end

                        RD_FL_ACK_HOLD: begin
                            flush_ack_reg <= 1'b1;
                            // Hold ack until coordinator drops flush_req AND clk_gth returns to idle
                            if (!flush_req && !wr_done_logic_sync) begin
                                flush_ack_reg <= 1'b0;
                                rd_fl_state   <= RD_FL_IDLE;
                            end
                        end

                        default: begin
                            flush_ack_reg <= 1'b0;
                            rd_fl_state   <= RD_FL_IDLE;
                        end
                    endcase
                end
            end

            assign fifo_srst_mux = (~rst_n_gth_sync) | local_srst;
            assign wr_local_clr  = req_gth_sync || (wr_fl_state != WR_FL_IDLE) || local_srst;
            assign rd_local_clr  = flush_req || (rd_fl_state != RD_FL_IDLE);

            assign wr_gate_open  = wr_xfer_en_sync && !wr_local_clr;
            assign rd_gate_open  = pipe_xfer_en && !rd_local_clr && !wr_busy_logic_sync;

            assign flush_ack     = flush_ack_reg;
            assign cdc3_busy     = rd_local_clr || flush_ack_reg || rd_rst_busy || wr_busy_logic_sync;
        end
    endgenerate

    // =======================================================
    // 2. WRITE DOMAIN (312.5 MHz): PURE VALID-QUALIFIED FIFO WRITE
    //    [Rev 2.5 - Audit Sec. 1] Writes only authentic GTH data when 'en' is
    //    active and FIFO is ready. Never synthesizes zero-flush writes on 'en == 0'.
    // =======================================================
    reg  [1:0]  wr_mod4_cnt;
    reg         tail_flushing;
    wire        fifo_wr_en;
    wire [31:0] fifo_din;

    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (~clk_gth_session_rst_n) begin
            wr_mod4_cnt   <= 2'd0;
            tail_flushing <= 1'b0;
        end else if (wr_local_clr) begin
            wr_mod4_cnt   <= 2'd0;
            tail_flushing <= 1'b0;
        end else begin
            if (fifo_wr_en) begin
                wr_mod4_cnt <= wr_mod4_cnt + 2'd1;
            end
            // Retained for existing waveform compatibility; no synthetic flush.
            tail_flushing <= 1'b0;
        end
    end

    // =======================================================
    // 3. XILINX ASYMMETRIC FIFO (32-bit @ 312.5M -> 128-bit @ 200M)
    // =======================================================
    assign fifo_wr_en = en && wr_gate_open && !fifo_full && !wr_rst_busy;
    assign fifo_din   = data_in;

    cross_gth_logic cross_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_gth),
        .wr_en       (fifo_wr_en),
        .din         (fifo_din),
        .rd_clk      (clk_logic),
        .rd_en       (rd_en),
        .dout        (fifo_out),
        .full        (fifo_full),
        .empty       (fifo_empty),
        .wr_rst_busy (wr_rst_busy),
        .rd_rst_busy (rd_rst_busy)
    );

    // =======================================================
    // 4. READ DOMAIN (200.0 MHz): 25/64 PACED READ & PIPELINE ALIGN
    // =======================================================
    localparam ST_IDLE   = 2'd0;
    localparam ST_BUFFER = 2'd1;
    localparam ST_READ   = 2'd2;

    reg [1:0]  rd_state;
    reg [5:0]  buf_wait_cnt;
    reg [4:0]  empty_idle_cnt;
    reg [6:0]  rate_acc;
    reg [10:0] rd_word_cnt;

    wire [6:0] next_rate_acc = rate_acc + 7'd25;
    wire       rate_fire     = (next_rate_acc >= 7'd64);

    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (~clk_logic_session_rst_n) begin
            rd_state       <= ST_IDLE;
            buf_wait_cnt   <= 6'd0;
            empty_idle_cnt <= 5'd0;
            rate_acc       <= 7'd63;
            rd_word_cnt    <= 11'd0;
        end else if (rd_local_clr) begin
            rd_state       <= ST_IDLE;
            buf_wait_cnt   <= 6'd0;
            empty_idle_cnt <= 5'd0;
            rate_acc       <= 7'd63;
            rd_word_cnt    <= 11'd0;
        end else begin
            case (rd_state)
                ST_IDLE: begin
                    buf_wait_cnt   <= 6'd0;
                    empty_idle_cnt <= 5'd0;
                    rate_acc       <= 7'd63;
                    rd_word_cnt    <= 11'd0;
                    if (rd_gate_open && ~fifo_empty && ~rd_rst_busy)
                        rd_state <= ST_BUFFER;
                end
                ST_BUFFER: begin
                    if (!rd_gate_open)
                        rd_state <= ST_IDLE;
                    else if (buf_wait_cnt < 6'd4)
                        buf_wait_cnt <= buf_wait_cnt + 6'd1;
                    else
                        rd_state <= ST_READ;
                end
                ST_READ: begin
                    if (!rd_gate_open) begin
                        rd_state <= ST_IDLE;
                    end else if (fifo_empty) begin
                        if (empty_idle_cnt < 5'd15)
                            empty_idle_cnt <= empty_idle_cnt + 5'd1;
                        else
                            rd_state <= ST_IDLE;
                    end else begin
                        empty_idle_cnt <= 5'd0;
                        if (rate_fire) begin
                            rate_acc <= next_rate_acc - 7'd64;
                            if (rd_en) rd_word_cnt <= rd_word_cnt + 11'd1;
                        end else begin
                            rate_acc <= next_rate_acc;
                        end
                    end
                end
                default: rd_state <= ST_IDLE;
            endcase
        end
    end

    assign rd_en = (rd_state == ST_READ) && rd_gate_open && (~fifo_empty) && (~rd_rst_busy) && rate_fire;

    reg         rd_en_d1;
    reg         rd_en_d2;
    reg [127:0] fifo_out_d1;

    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (~clk_logic_session_rst_n) begin
            rd_en_d1    <= 1'b0;
            rd_en_d2    <= 1'b0;
            fifo_out_d1 <= 128'd0;
        end else if (rd_local_clr) begin
            rd_en_d1    <= 1'b0;
            rd_en_d2    <= 1'b0;
            fifo_out_d1 <= 128'd0;
        end else begin
            rd_en_d1 <= rd_en;
            rd_en_d2 <= rd_en_d1;
            if (rd_en_d1)
                fifo_out_d1 <= fifo_out;
        end
    end

    assign flag     = rd_en_d2;
    assign data_out = (flag) ? fifo_out_d1 : 128'b0;

    // =======================================================
    // 5. SIMULATION ASSERTIONS & TRACKERS: RACE-FREE NEGEDGE WRITER & UNPACKER
    // =======================================================
    // synthesis translate_off
    always @(posedge clk_gth) begin
        if (rst_n === 1'b1) begin
            if ((fifo_wr_en === 1'b1) && ((wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1))) begin
                $fatal(1, "[CDC3 PG057 VIOLATION] Illegal FIFO write during srst/wr_rst_busy in rx_gth_logic!");
            end
        end
    end

    always @(posedge clk_logic) begin
        if (rst_n === 1'b1) begin
            if ((rd_en === 1'b1) && (rd_rst_busy === 1'b1)) begin
                $fatal(1, "[CDC3 PG057 VIOLATION] Illegal FIFO read during rd_rst_busy in rx_gth_logic!");
            end
        end
    end

    reg [15:0] out_clk_cnt;      // 200 MHz clock counter per frame (1..499)
    reg [15:0] out_word128_cnt;  // 128-bit valid word counter (1..780)
    reg [7:0]  sim_byte_q [0:16383];
    integer    sim_wr_ptr;
    integer    sim_rd_ptr;
    reg        unpack_running;

    reg [7:0]  byte_out;
    reg [11:0] frame_byte_cnt;   // 1..3117 per frame
    reg [31:0] frame_out_id;     // 1, 2, 3, 4
    reg [15:0] out_total_bytes;  // 1..12468

    initial begin
        out_clk_cnt     = 16'd0;
        out_word128_cnt = 16'd0;
        sim_wr_ptr      = 0;
        sim_rd_ptr      = 0;
        unpack_running  = 1'b0;
        byte_out        = 8'd0;
        frame_byte_cnt  = 12'd0;
        frame_out_id    = 32'd0;
        out_total_bytes = 16'd0;
    end

    // THREAD A: Clock counter (200 MHz) & 128-bit Word Counter (1..780)
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (~clk_logic_session_rst_n) begin
            out_word128_cnt <= 16'd0;
            out_clk_cnt     <= 16'd0;
        end else begin
            if (rd_en_d1) begin
                out_word128_cnt <= out_word128_cnt + 16'd1;
            end else if (!unpack_running && (rd_state == ST_IDLE)) begin
                out_word128_cnt <= 16'd0;
            end

            if (rd_en_d1 && !unpack_running && (out_word128_cnt == 16'd0)) begin
                out_clk_cnt <= 16'd1;
            end else if (unpack_running) begin
                if (frame_byte_cnt <= 12'd6 && out_clk_cnt > 16'd490)
                    out_clk_cnt <= 16'd1;
                else
                    out_clk_cnt <= out_clk_cnt + 16'd1;
            end else begin
                out_clk_cnt <= 16'd0;
            end
        end
    end

    // THREAD B: Negedge Writer Thread (Runs 2.5 ns BEFORE posedge clk_logic!)
    always @(negedge clk_logic or negedge rst_n) begin
        if (~rst_n) begin
            sim_wr_ptr = 0;
        end else if (rd_en_d1 && ((sim_wr_ptr + 16) <= 16384)) begin
            sim_byte_q[sim_wr_ptr + 0]  = fifo_out[127:120];
            sim_byte_q[sim_wr_ptr + 1]  = fifo_out[119:112];
            sim_byte_q[sim_wr_ptr + 2]  = fifo_out[111:104];
            sim_byte_q[sim_wr_ptr + 3]  = fifo_out[103:96];
            sim_byte_q[sim_wr_ptr + 4]  = fifo_out[95:88];
            sim_byte_q[sim_wr_ptr + 5]  = fifo_out[87:80];
            sim_byte_q[sim_wr_ptr + 6]  = fifo_out[79:72];
            sim_byte_q[sim_wr_ptr + 7]  = fifo_out[71:64];
            sim_byte_q[sim_wr_ptr + 8]  = fifo_out[63:56];
            sim_byte_q[sim_wr_ptr + 9]  = fifo_out[55:48];
            sim_byte_q[sim_wr_ptr + 10] = fifo_out[47:40];
            sim_byte_q[sim_wr_ptr + 11] = fifo_out[39:32];
            sim_byte_q[sim_wr_ptr + 12] = fifo_out[31:24];
            sim_byte_q[sim_wr_ptr + 13] = fifo_out[23:16];
            sim_byte_q[sim_wr_ptr + 14] = fifo_out[15:8];
            sim_byte_q[sim_wr_ptr + 15] = fifo_out[7:0];
            sim_wr_ptr                  = sim_wr_ptr + 16;
        end
    end

    // THREAD C: Dedicated 0.8 ns Sub-Cycle Byte Unpacker Thread (Visual Monitor)
    always @(posedge clk_logic) begin
        if (!rst_n) begin
            sim_rd_ptr      = 0;
            byte_out        = 8'd0;
            frame_byte_cnt  = 12'd0;
            frame_out_id    = 32'd0;
            out_total_bytes = 16'd0;
            unpack_running  = 1'b0;
        end else if (rst_n && rd_en_d1 && !unpack_running && (out_total_bytes < 16'd12468)) begin
            unpack_running = 1'b1;
            while (rst_n && (out_total_bytes < 16'd12468)) begin
                while (rst_n && (sim_rd_ptr >= sim_wr_ptr)) @(negedge clk_logic);
                if (rst_n) begin
                    byte_out        = sim_byte_q[sim_rd_ptr];
                    sim_rd_ptr      = sim_rd_ptr + 1;
                    out_total_bytes = out_total_bytes + 16'd1;

                    if (frame_out_id == 32'd0) begin
                        frame_out_id   = 32'd1;
                        frame_byte_cnt = 12'd1;
                    end else if (frame_byte_cnt == 12'd3117) begin
                        frame_out_id   = frame_out_id + 32'd1;
                        frame_byte_cnt = 12'd1;
                    end else begin
                        frame_byte_cnt = frame_byte_cnt + 12'd1;
                    end

                    #0.8;
                end
            end
            if (!rst_n) begin
                sim_rd_ptr      = 0;
                out_total_bytes = 16'd0;
            end
            byte_out        = 8'd0;
            frame_byte_cnt  = 12'd0;
            frame_out_id    = 32'd0;
            unpack_running  = 1'b0;
        end
    end
    // synthesis translate_on

endmodule