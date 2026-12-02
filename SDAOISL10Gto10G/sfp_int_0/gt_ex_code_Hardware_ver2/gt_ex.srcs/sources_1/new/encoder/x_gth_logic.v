`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Description  : Clock Domain Crossing 1 (CDC 1) Subsystem.
               Bridges the high-speed 312.5 MHz GTH TX domain from the 
               SDA Framer to the 200 MHz Baseband Logic domain.

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_encoder.
                 * SIM_MODE != 0 (Standalone Simulation Mode): Hard-bypasses
                   flush/transfer gates so FIFO srst, cdc_ready, Gray-coded
                   completed-frame tracking, and modulo-25 pacing remain 100%
                   cycle-identical to Rev 2.2.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Generates a local
                   16-cycle synchronous FIFO srst inside the clk_gth (tx0_clk)
                   write-clock domain (~= 49.65 ns @ 322.265625 MHz) per AMD
                   PG057, clears both write-domain Gray commit counters and
                   read-domain frame/pacing registers atomically, and completes
                   a causal 4-phase Req/Ack handshake (flush_req <-> flush_ack)
                   confirming both write-side and read-side busy completion
                   with zero raw cross-domain combinational OR gates.

               Key Features & Revisions:
               1. Asymmetric Bus Width: Converts 32-bit payload (312.5 MHz) 
                  to 64-bit payload (200 MHz) using Xilinx Independent Clock 
                  FIFO primitives to maintain high-throughput math pipeline.
               2. Smart Trigger: Replaced fragile pulse synchronization with 
                  reliable FIFO 'empty' flag monitoring. This ensures 
                  Zero-Gap continuous streams are processed seamlessly.
               3. Backpressure Mechanism: Outputs a 'cdc_ready' signal 
                  derived from FIFO 'full' flags. This throttles the upstream 
                  Framer, preventing throughput collisions and memory overflows.
               4. Multi-Frame Continuous Read & 10G Pacing Alignment:
                  Aligned 'max_head' (25) and 'max_load' (404) with FIFO read 
                  latency so 'rd_head' pops strictly 16 bytes and 'rd_load' pops 
                  strictly 239 words per frame.
               5. [Rev 2.0 - 2026-10-27 04:19 KST - Target B2 Audit Fix]:
                  Aligned 'header_dv' and 'payload_dv' with C_PRELOAD_LATENCY = 2.
               6. [Rev 2.1 - 2026-10-28 13:56 KST - Internal Audit Fix #6]:
                  Added a modulo-25 fractional cycle accumulator (frame_mod25_cnt)
                  that alternates between 499 cycles (2495.0 ns, 18 times out of 25)
                  and 498 cycles (2490.0 ns, 7 times out of 25), achieving an exact
                  long-term average frame period of:
                    (18 * 2495.0 ns + 7 * 2490.0 ns) / 25 = 2493.600 ns
                  matching the 3117-Byte @ 10 Gbps optical frame rate with zero drift.
               7. [Rev 2.2 - 2026-11-01 15:49 KST - Audit Fix OISL-CDC-002 & OISL-RESET-001]:
                  - Added 1-cycle output alignment registers ('header_out_d1' and 
                    'payload_out_d1') in the clk_logic domain so the FIFO read 
                    response remains aligned with the 'count + 2' valid window 
                    ('header_dv' and 'payload_dv') while raw 'dout' advances.
                  - Added Gray-coded completed-frame counters ('hdr_gray' -> 'hdr_gray_s2' 
                    for 16-byte headers and 'pld_gray' -> 'pld_gray_s2' for 478-word 
                    payloads) to ensure a full frame is committed in both FIFOs 
                    ('complete_frame_available') before starting a fixed FEC read burst, 
                    and decoupled header acceptance ('accept_head') from payload backpressure.
               8. [Rev 2.3 (2026-11-11 KST) - Batch 2 Tahap 3B - PG057 Write-Domain Reset & 4-Phase Flush Handshake]:
                  - Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.2
                    behavior) and coordinator ports 'pipe_xfer_en', 'flush_req',
                    'flush_ack', and 'cdc1_busy'.
                  - Implemented a 16-cycle synchronous local 'srst' generator in
                    'clk_gth' ('tx0_clk') with unconditional release, atomic
                    clearing of Gray commit / read-side pacing counters, causal
                    dual-side busy confirmation, and PG057 simulation assertions.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Introduce independent session-reset release in both clock domains.
    Keep Gray synchronizer stages free of functional-clear data muxes.
    Register combined write-busy telemetry before its return crossing.
    Validation: local regression only; Vivado and hardware approval pending.
===========================================================================
*/

module x_gth_logic #(
    parameter integer SIM_MODE  = 1,
    parameter         st_head   = 8,
    parameter         max_head  = 25,
    parameter         st_load   = 164,
    parameter         max_load  = 404,
    parameter         max_frame = 496,
    parameter         IDLE      = 3'b001,
    parameter         ACTIVE    = 3'b010,
    parameter         END       = 3'b100
)(
    // -------------------------------------------------------
    // System Clocks and Reset
    // -------------------------------------------------------
    input               clk_gth,      // Fast clock from GTH (e.g., 312.5 / 322.265625 MHz)
    input               clk_logic,    // Slow clock for Baseband (e.g., 200 MHz)
    input               rst_n,        // Active-low asynchronous reset

    // -------------------------------------------------------
    // Batch 2 Recovery Coordinator Handshake & Transfer Gate (clk_logic domain)
    // -------------------------------------------------------
    input               pipe_xfer_en,
    input               flush_req,
    output              flush_ack,
    output              cdc1_busy,
    
    // -------------------------------------------------------
    // Inputs from SDA Framer (Write Domain - 312.5 MHz)
    // -------------------------------------------------------
    input               en_head,      // Header write enable
    input               en_load,      // Payload write enable
    input   [7:0]       header_in,    // 8-bit Header data
    input   [31:0]      payload_in,   // 32-bit Payload data
    
    // -------------------------------------------------------
    // Output to SDA Framer (Write Domain - 312.5 MHz)
    // -------------------------------------------------------
    output              cdc_ready,    // Backpressure to throttle Framer

    // -------------------------------------------------------
    // Outputs to FEC Encoder (Read Domain - 200 MHz)
    // -------------------------------------------------------
    output              header_dv,    // Header data valid flag
    output  [7:0]       header,       // 8-bit Header data
    output              payload_dv,   // Payload data valid flag
    output  [63:0]      payload,      // Widened 64-bit Payload data
    output              header_write_ready // Head can drain even when the payload FIFO is full.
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
    // TIMING VARIABLES (Aligned with FEC RS Latency & C_PRELOAD_LATENCY = 2)
    // =======================================================
    reg     [15:0]  count           = 16'd0;
    reg     [4:0]   frame_mod25_cnt = 5'd0; // [Rev 2.1] 0..24 fractional pacing counter (498.72 cycles avg = 2493.600 ns)
    wire    [15:0]  active_max_frame = (frame_mod25_cnt < 5'd18) ? max_frame : (max_frame - 16'd1);

    reg     [2:0]   state;
    reg     [2:0]   next_state;

    wire            rd_head;
    wire    [7:0]   header_out;
    wire            rd_load;
    wire    [63:0]  payload_out;

    // Internal FIFO Flags
    wire            head_empty;
    wire            load_empty;
    wire            head_full;
    wire            load_full;
    wire            head_wr_rst_busy;
    wire            head_rd_rst_busy;
    wire            load_wr_rst_busy;
    wire            load_rd_rst_busy;

    // =======================================================
    // 0. PER-DOMAIN PG057 RESET & 4-PHASE FLUSH HANDSHAKE
    // =======================================================
    wire            fifo_srst_mux;
    wire            wr_gate_open;
    wire            rd_gate_open;
    wire            wr_local_clr;
    wire            rd_local_clr;

    generate
        if (SIM_MODE != 0) begin : gen_sim_cdc1_passthru
            assign fifo_srst_mux = ~rst_n;
            assign wr_gate_open  = 1'b1;
            assign rd_gate_open  = 1'b1;
            assign wr_local_clr  = 1'b0;
            assign rd_local_clr  = 1'b0;
            assign flush_ack     = 1'b0;
            assign cdc1_busy     = 1'b0;
        end else begin : gen_hw_cdc1_flush_ctrl
            // 1. Write-Domain (clk_gth = tx0_clk) Synchronizers & Local srst FSM
            //    16 clk_gth cycles ~= 49.65 ns @ 322.265625 MHz
            (* ASYNC_REG = "TRUE" *) reg [1:0] rst_n_gth_r     = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] xfer_en_gth_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] flush_req_gth_r = 2'b00;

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

            wire rst_n_gth_sync  = rst_n_gth_r[1];
            wire wr_xfer_en_sync = xfer_en_gth_r[1];
            wire req_gth_sync    = flush_req_gth_r[1];
            wire wr_any_busy_gth = head_wr_rst_busy || load_wr_rst_busy;
            // [Rev S2.1] Combine same-domain FIFO flags before a source
            // register; the destination synchronizer receives a single FF Q.
            // The existing causal flush handshake absorbs this one-cycle delay.
            reg wr_any_busy_gth_r = 1'b1;
            always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
                if (!clk_gth_session_rst_n) begin
                    wr_any_busy_gth_r <= 1'b1;
                end else begin
                    wr_any_busy_gth_r <= wr_any_busy_gth;
                end
            end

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
                            // Hold local_srst across 16 clk_gth cycles (0..15), then
                            // release unconditionally without waiting on busy low.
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
                            if (wr_any_busy_gth) begin
                                wr_post_cnt <= 4'd0;
                            end else if (wr_post_cnt >= 4'd7) begin
                                wr_flush_done_lvl <= 1'b1;
                                wr_fl_state       <= WR_FL_HOLD_ACK;
                            end else begin
                                wr_post_cnt <= wr_post_cnt + 4'd1;
                            end
                        end

                        WR_FL_HOLD_ACK: begin
                            local_srst        <= 1'b0;
                            wr_flush_done_lvl <= 1'b1;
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

            // 2. Read-Domain (clk_logic = 200 MHz) Causal Completion & 4-Phase Ack
            (* ASYNC_REG = "TRUE" *) reg [1:0] wr_done_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] wr_busy_sync_r = 2'b11;

            always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
                if (!clk_logic_session_rst_n) begin
                    wr_done_sync_r <= 2'b00;
                    wr_busy_sync_r <= 2'b11;
                end else begin
                    wr_done_sync_r <= {wr_done_sync_r[0], wr_flush_done_lvl};
                    wr_busy_sync_r <= {wr_busy_sync_r[0], wr_any_busy_gth_r};
                end
            end

            wire wr_done_logic_sync = wr_done_sync_r[1];
            wire wr_busy_logic_sync = wr_busy_sync_r[1];
            wire rd_any_busy_logic  = head_rd_rst_busy || load_rd_rst_busy;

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
                            if (rd_any_busy_logic || wr_busy_logic_sync) begin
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
            assign cdc1_busy     = rd_local_clr || flush_ack_reg || rd_any_busy_logic || wr_busy_logic_sync;
        end
    endgenerate

    // [Rev 2.2 - OISL-CDC-002] Preserve the vendor FIFO response for 1 cycle 
    // while valid advances to the count+2 slot (raw dout already advances to the next word).
    reg [7:0]  header_out_d1;
    reg [63:0] payload_out_d1;
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            header_out_d1  <= 8'd0;
            payload_out_d1 <= 64'd0;
        end else if (rd_local_clr) begin
            header_out_d1  <= 8'd0;
            payload_out_d1 <= 64'd0;
        end else begin
            header_out_d1  <= header_out;
            payload_out_d1 <= payload_out;
        end
    end

    // =======================================================
    // 1. BACKPRESSURE & COMPLETED-FRAME GRAY TRACKING (Write Domain)
    // =======================================================
    assign cdc_ready = wr_gate_open & ~(head_full | load_full | head_wr_rst_busy | load_wr_rst_busy);

    // [Rev 2.2 - OISL-RESET-001] Fixed FEC read bursts require a complete input frame
    // committed in both Header (16 bytes) and Payload (478 words) FIFOs before starting.
    localparam integer HDR_INPUT_WORDS = max_head - st_head - 1;       // 16 Header bytes
    localparam integer PLD_INPUT_WORDS = 2 * (max_load - st_load - 1); // 478 Payload words (32-bit)

    reg [15:0] hdr_words      = 16'd0;
    reg [15:0] pld_words      = 16'd0;
    reg [15:0] hdr_committed  = 16'd0;
    reg [15:0] pld_committed  = 16'd0;
    reg [15:0] hdr_gray       = 16'd0;
    reg [15:0] pld_gray       = 16'd0;

    (* ASYNC_REG = "TRUE" *) reg [15:0] hdr_gray_s1 = 16'd0, hdr_gray_s2 = 16'd0;
    (* ASYNC_REG = "TRUE" *) reg [15:0] pld_gray_s1 = 16'd0, pld_gray_s2 = 16'd0;
    reg [15:0] frames_started = 16'd0;

    function [15:0] gray_to_bin(input [15:0] g);
        integer i;
        begin
            gray_to_bin[15] = g[15];
            for (i = 14; i >= 0; i = i - 1)
                gray_to_bin[i] = gray_to_bin[i + 1] ^ g[i];
        end
    endfunction

    wire complete_frame_available = (gray_to_bin(hdr_gray_s2) != frames_started) &&
                                    (gray_to_bin(pld_gray_s2) != frames_started);

    // Header is a valid-only burst; accept header bytes whenever header FIFO is ready.
    assign header_write_ready = wr_gate_open && !head_full && !head_wr_rst_busy;
    wire accept_head = en_head && header_write_ready;
    wire accept_load = en_load && cdc_ready;

    always @(posedge clk_gth or negedge clk_gth_session_rst_n) begin
        if (!clk_gth_session_rst_n) begin
            hdr_words     <= 16'd0;
            pld_words     <= 16'd0;
            hdr_committed <= 16'd0;
            pld_committed <= 16'd0;
            hdr_gray      <= 16'd0;
            pld_gray      <= 16'd0;
        end else if (wr_local_clr) begin
            hdr_words     <= 16'd0;
            pld_words     <= 16'd0;
            hdr_committed <= 16'd0;
            pld_committed <= 16'd0;
            hdr_gray      <= 16'd0;
            pld_gray      <= 16'd0;
        end else begin
            if (accept_head) begin
                if (hdr_words == HDR_INPUT_WORDS - 1) begin
                    hdr_words     <= 16'd0;
                    hdr_committed <= hdr_committed + 16'd1;
                    hdr_gray      <= ((hdr_committed + 16'd1) >> 1) ^ (hdr_committed + 16'd1);
                end else begin
                    hdr_words     <= hdr_words + 16'd1;
                end
            end
            if (accept_load) begin
                if (pld_words == PLD_INPUT_WORDS - 1) begin
                    pld_words     <= 16'd0;
                    pld_committed <= pld_committed + 16'd1;
                    pld_gray      <= ((pld_committed + 16'd1) >> 1) ^ (pld_committed + 16'd1);
                end else begin
                    pld_words     <= pld_words + 16'd1;
                end
            end
        end
    end

    // [Rev S2.1] No functional clear/enable mux is placed on stage-1 D.
    // Flush FSM holds the consumer closed until source zero has crossed both stages.
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            hdr_gray_s1 <= 16'd0;
            hdr_gray_s2 <= 16'd0;
            pld_gray_s1 <= 16'd0;
            pld_gray_s2 <= 16'd0;
        end else begin
            hdr_gray_s1 <= hdr_gray;
            hdr_gray_s2 <= hdr_gray_s1;
            pld_gray_s1 <= pld_gray;
            pld_gray_s2 <= pld_gray_s1;
        end
    end
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (!clk_logic_session_rst_n) begin
            frames_started <= 16'd0;
        end else if (rd_local_clr) begin
            frames_started <= 16'd0;
        end else begin
            if (state == IDLE && next_state == ACTIVE)
                frames_started <= frames_started + 16'd1;
        end
    end

    // =======================================================
    // 2. FINITE STATE MACHINE (Read Domain - clk_logic)
    // =======================================================
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (~clk_logic_session_rst_n)
            state <= IDLE;
        else if (rd_local_clr || !rd_gate_open)
            state <= IDLE;
        else
            state <= next_state;
    end

    // Cycle Counter & Modulo-25 Fractional Pacer (Exact 2493.600 ns Average)
    always @(posedge clk_logic or negedge clk_logic_session_rst_n) begin
        if (~clk_logic_session_rst_n) begin
            count           <= 16'd0;
            frame_mod25_cnt <= 5'd0;
        end else if (rd_local_clr) begin
            count           <= 16'd0;
            frame_mod25_cnt <= 5'd0;
        end else if (!rd_gate_open) begin
            count           <= 16'd0;
        end else if (state == ACTIVE) begin
            count <= count + 1'b1;
        end else begin
            count <= 16'd0;
            if (state == END) begin
                if (frame_mod25_cnt == 5'd24)
                    frame_mod25_cnt <= 5'd0;
                else
                    frame_mod25_cnt <= frame_mod25_cnt + 5'd1;
            end
        end
    end

    // State Transitions
    always @(*) begin
        case (state)
            IDLE: begin
                if (rd_gate_open && complete_frame_available && ~head_empty && ~load_empty &&
                    ~head_rd_rst_busy && ~load_rd_rst_busy)
                    next_state = ACTIVE;
                else
                    next_state = IDLE;
            end
            
            ACTIVE: begin
                if (!rd_gate_open)
                    next_state = IDLE;
                else if (count < active_max_frame)
                    next_state = ACTIVE;
                else
                    next_state = END;
            end
            
            END: begin
                next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end

    // =======================================================
    // 3. FIFO READ GATING & OUTPUT ASSIGNMENTS
    // =======================================================
    assign rd_head    = rd_gate_open && (state == ACTIVE) && (count > st_head && count < max_head);
    assign header_dv  = rd_gate_open && (state == ACTIVE) && (count > st_head + 2 && count < max_head + 2);
    assign header     = (header_dv) ? header_out_d1 : 8'b0;

    assign rd_load    = rd_gate_open && (state == ACTIVE) && (count > st_load && count < max_load);
    assign payload_dv = rd_gate_open && (state == ACTIVE) && (count > st_load + 2 && count < max_load + 2);
    assign payload    = (payload_dv) ? payload_out_d1 : 64'b0;

    // =======================================================
    // 4. IP CORE INSTANTIATIONS (Xilinx FIFO Generator)
    // =======================================================
    cross_gth_logic_head cross_head_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_gth),
        .wr_en       (accept_head),
        .din         (header_in),
        .rd_clk      (clk_logic),
        .rd_en       (rd_head),
        .dout        (header_out),
        .full        (head_full),
        .empty       (head_empty),
        .wr_rst_busy (head_wr_rst_busy),
        .rd_rst_busy (head_rd_rst_busy)
    );

    cross_gth_logic_load cross_load_inst (
        .srst        (fifo_srst_mux),
        .wr_clk      (clk_gth),
        .wr_en       (accept_load),
        .din         (payload_in),
        .rd_clk      (clk_logic),
        .rd_en       (rd_load),
        .dout        (payload_out),
        .full        (load_full),
        .empty       (load_empty),
        .wr_rst_busy (load_wr_rst_busy),
        .rd_rst_busy (load_rd_rst_busy)
    );

    // =======================================================
    // 5. SIMULATION-ONLY PG057 PROTOCOL ASSERTIONS
    // =======================================================
    // synthesis translate_off
    always @(posedge clk_gth) begin
        if (rst_n === 1'b1) begin
            if ((accept_head === 1'b1) && ((head_wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1)))
                $fatal(1, "[CDC1 PG057 VIOLATION] Illegal header FIFO write during srst/wr_rst_busy in x_gth_logic!");
            if ((accept_load === 1'b1) && ((load_wr_rst_busy === 1'b1) || (fifo_srst_mux === 1'b1)))
                $fatal(1, "[CDC1 PG057 VIOLATION] Illegal payload FIFO write during srst/wr_rst_busy in x_gth_logic!");
        end
    end

    always @(posedge clk_logic) begin
        if (rst_n === 1'b1) begin
            if ((rd_head === 1'b1) && (head_rd_rst_busy === 1'b1))
                $fatal(1, "[CDC1 PG057 VIOLATION] Illegal header FIFO read during rd_rst_busy in x_gth_logic!");
            if ((rd_load === 1'b1) && (load_rd_rst_busy === 1'b1))
                $fatal(1, "[CDC1 PG057 VIOLATION] Illegal payload FIFO read during rd_rst_busy in x_gth_logic!");
        end
    end
    // synthesis translate_on

endmodule