`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : gth64b66b_rx
Function     : 64B/66B External Gearbox Receiver, Block Sync Slip Controller,
               and De-Jitter Elastic Buffer.
               - Executes IEEE 802.3ae 64B/66B block lock state machine by 
                 asserting gt_rxgearboxslip_out until 64 consecutive valid 
                 2'b01 sync headers are verified (rx_block_locked = 1).
               - Performs bit-reversal (bit_rev32) to restore MSB-first byte 
                 ordering, buffers valid words in rx_elast_mem, and forwards
                 a data/valid stream to CDC 3. The production top connects
                 both module clock ports to rx0_clk.

Module Function & Parameter Basis:
  - RX_START_WORDS : Pre-buffer threshold (default 16 words) absorbing the
    2-cycle 64B/66B gearbox pause so downstream drain remains gap-free.
  - SIM_MODE       : Inherited from SDAOISL10Gto10G_top single switch.
    * SIM_MODE != 0 (Standalone Simulation Mode): Hard-bypasses d1_word/d1_valid
      and rx_pipe_xfer_ready so cycle latency is 100% identical to Rev 3.4.
    * SIM_MODE == 0 (Hardware / Recovery Mode): Gates capture and readout with
      rx_pipe_xfer_ready (preventing writes into CDC 3 during FIFO reset-busy)
      and uses a valid-gated 1-word lookback register (d1_word / d1_valid) to
      detect 32-bit candidate prefixes across all 4 byte offsets (0..3).
      [Rev D.1] GTH input sampling and a registered RAM-write transaction
      add two clk_gth cycles to hardware commitment while preserving the
      accepted word sequence and leading preamble bytes.

Revision History:
  - Rev 1.0 (Initial) : Basic 64B/66B receiver gearbox slip FSM.
  - Rev 2.0 (2026-10-20) : Added 66/64 de-jitter buffer and internal ILA 2 
    (GTH Stage) debug registers to keep SDAOISL10Gto10G_top schematic clean.
  - Rev 3.0 (2026-10-21 05:18 KST) : Enforced strict hdr_is_valid_sync = 
    (gt_rxheader_in[1:0] == 2'b01) to eliminate false-locking on 2'b10.
  - Rev 3.1 (2026-10-21 12:21 KST) :
    1. Updated rx_elast_mem write controller with committed non-zero pointer 
       tracking so the entire byte-packed 4-frame burst (3117 words = 12,468 
       Bytes across IDLE, DAT1, DAT2, MGMT) is captured continuously without 
       swallowing Frame 4's preamble or inserting inter-frame gaps.
    2. Matched byte_out [7:0], out_clk_cnt [15:0], frame_byte_cnt [11:0], and 
       frame_out_id [31:0] to the exact 0.8 ns byte-level granularity of 
       u_error_inject so all 4 frames (1, 2, 3, 4) count 1..3117 bytes cleanly.
  - Rev 3.2 (2026-10-27 04:19 KST) : [Target B1.2 - ETRI Audit Item 1, SDA OISL Page 23, Table 2-8]
    Updated start_new_burst and in_burst_sync trigger condition (is_preamble_word0)
    to detect the first 32-bit word of the official SDA OISL 72-bit Preamble 
    (32'h77AD_5B58 from 72'h77AD5B5843641E2E26) while retaining legacy marker 
    (32'h5555_5555) compatibility.
  - Rev 3.3 (2026-11-01 15:49 KST) : [Audit Fix QUAL06-RX-C01 / OISL-GTH-004 - Zero-Payload Preservation]
    Removed the 8-zero-word burst termination check ('zero_idle_cnt == 4'd7')
    so that once 'is_preamble_word0' starts reception, all valid words qualified
    by 'gt_rxdatavalid_in[0]' (including legitimate 32'h0000_0000 payload runs
    in zero-padded continuation or MGMT frames) are committed continuously to
    'rx_elast_mem' without truncating the burst.
  - Rev 3.4 (2026-11-05 07:25 KST) : [Audit Section 6 Fix - Continuous Monitor & Modulo-3117 Debug Telemetry]
    1. Kept the 16-word pre-buffer ('RX_START_WORDS = 16') to absorb the 2-cycle
       gearbox pauses between 'clk_gth' (322.265625 MHz @ 64/66 duty cycle) and
       'clk_312_5' (312.500000 MHz continuous) with zero mid-burst gaps.
    2. Kept the internal simulation monitor continuous across frames (4-frame target
       windowing is owned strictly by the testbench) and updated 'dbg_gth_rx_byte_cnt'
       / 'dbg_gth_rx_frame_cnt' to modulo-3,117 tracking.
  - Rev 3.5 (2026-11-11 KST) : [Batch 2 Tahap 2A - Byte-Conserving Candidate Detection & CDC3 Readiness Gate]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 3.4 zero-delay
       behavior) and input 'rx_pipe_xfer_ready' from sda_decoder recovery control.
    2. In 'SIM_MODE == 0', added valid-qualified 'd1_word'/'d1_valid' history
       (cleared immediately on '!rx_cap_ready' so pre-fault and post-fault words
       never mix) scanning '{d1_word, descrambled_word}' across byte offsets 0..3
       and writing strictly from 'd1_word' under unified 'rx_mem_we' gating so
       every leading candidate byte reaches demux_preamble_128 intact.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Remove the raw RX transfer-permission bypass around its two-stage
    synchronizer. Preserve local ready/block-lock qualification and the
    existing byte-conserving elastic capture algorithm.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev D.1 - 2026-11-14 KST - ETRI Timing Candidate D]
    1. In hardware mode, sample the GTH data/valid interface before the
       four-offset candidate detector and register each elastic RAM write
       transaction. This separates raw GT data from the distributed-RAM WE
       path identified in the routed Candidate C timing report.
    2. Preserve the detector constants, accepted byte sequence, buffer depth,
       pointer-commit invariant and the standalone simulation-mode timing.
       Hardware write commitment is delayed by exactly two clk_gth cycles
       while capture readiness remains asserted. Data and valid are aligned.
    3. Cancel all in-flight capture transactions on reset or readiness loss;
       no word from the previous session is committed after recovery.
    Validation: portable functional regression; physical timing remains
    subject to a new Vivado implementation and report review.
===========================================================================
*/

module gth64b66b_rx #(
    parameter integer RX_START_WORDS = 16,
    parameter integer SIM_MODE       = 1,
    parameter integer COMMON_CLK_COMPACT = 0
)(
    input  wire        clk_gth,              // GTH RXUSRCLK2 (rx0_clk = 322.265625 MHz)
    input  wire        clk_312_5,            // Readout clock; production top uses rx0_clk
    input  wire        rst_n,                // Active-low reset
    input  wire        gth_rx_ready,         // High when GTH RX reset is done
    input  wire        rx_pipe_xfer_ready,   // High when downstream RX CDC/pipe flush is complete

    // Upstream Interface from GTH Transceiver Primitive
    input  wire [31:0] gt_rxdata_in,
    input  wire [1:0]  gt_rxdatavalid_in,
    input  wire [5:0]  gt_rxheader_in,
    input  wire [1:0]  gt_rxheadervalid_in,
    output reg         gt_rxgearboxslip_out,

    // Status Output
    output reg         rx_block_locked,

    // Downstream Interface to CDC 3 (rx_gth_logic)
    output reg  [31:0] down_data,
    output reg         down_dv
);

    function [31:0] bit_rev32(input [31:0] d);
        integer i;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                bit_rev32[i] = d[31 - i];
            end
        end
    endfunction

    // =======================================================
    // 1. STRICT IEEE 802.3ae 64B/66B BLOCK SYNC LOCK & SLIP FSM
    //    Strictly checks 2'b01 so pre-frame zeros never false-lock on 2'b10!
    // =======================================================
    wire hdr_is_valid_sync = (gt_rxheader_in[1:0] == 2'b01);

    reg [6:0] good_sync_cnt;
    reg [5:0] slip_wait_cnt;

    always @(posedge clk_gth or negedge rst_n) begin
        if (!rst_n) begin
            gt_rxgearboxslip_out <= 1'b0;
            rx_block_locked      <= 1'b0;
            good_sync_cnt        <= 7'd0;
            slip_wait_cnt        <= 6'd0;
        end else if (!gth_rx_ready) begin
            gt_rxgearboxslip_out <= 1'b0;
            rx_block_locked      <= 1'b0;
            good_sync_cnt        <= 7'd0;
            slip_wait_cnt        <= 6'd0;
        end else begin
            gt_rxgearboxslip_out <= 1'b0;

            if (slip_wait_cnt > 6'd0) begin
                slip_wait_cnt <= slip_wait_cnt - 6'd1;
            end else if (gt_rxheadervalid_in[0]) begin
                if (hdr_is_valid_sync) begin
                    if (good_sync_cnt < 7'd64) begin
                        good_sync_cnt <= good_sync_cnt + 7'd1;
                    end else begin
                        rx_block_locked <= 1'b1;
                    end
                end else begin
                    rx_block_locked      <= 1'b0;
                    good_sync_cnt        <= 7'd0;
                    gt_rxgearboxslip_out <= 1'b1;
                    slip_wait_cnt        <= 6'd32;
                end
            end
        end
    end

    // =======================================================
    // 2. 66/64 DE-JITTER ELASTIC BUFFER (Continuous Burst Capture)
    //    [Rev 3.3 - OISL-GTH-004] Preserves all valid words including zero payload.
    //    [Rev 3.5 - Batch 2] SIM_MODE != 0 preserves exact Rev 3.4 zero-latency path;
    //    SIM_MODE == 0 uses d1_word/d1_valid byte-conserving candidate capture.
    // =======================================================
    // The common-clock production reader drains as soon as 16 words are committed.
    // Keep the original pointer arithmetic and legacy capacity for all other callers.
    localparam integer RX_ADDR_BITS =
        (COMMON_CLK_COMPACT == 1 && SIM_MODE == 0 && RX_START_WORDS == 16) ? 5 : 12;
    (* ram_style = "distributed" *) reg [31:0] rx_elast_mem [0:(1 << RX_ADDR_BITS)-1];
    reg  [11:0] raw_wr_ptr;
    reg  [11:0] commit_wr_ptr;
    reg         in_burst_sync;
    reg  [3:0]  zero_idle_cnt;

    wire [31:0] descrambled_word = bit_rev32(gt_rxdata_in);
    wire        rx_cap_ready;
    wire        rx_mem_we;
    wire [31:0] rx_mem_wdata;

    generate
        if (SIM_MODE != 0) begin : gen_sim_capture
            // [Rev 3.2 - 2026-10-27 04:19 KST] Triggers on SDA OISL Table 2-8 Preamble Word 0 (32'h77AD_5B58) or legacy (32'h5555_5555)
            wire is_preamble_word0 = (descrambled_word == 32'h77AD_5B58) ||
                                     (descrambled_word == 32'h5555_5555);
            wire start_new_burst   = rx_block_locked && gt_rxdatavalid_in[0] &&
                                     !in_burst_sync && is_preamble_word0;

            assign rx_cap_ready = rx_block_locked;
            assign rx_mem_we    = rx_block_locked && gt_rxdatavalid_in[0] &&
                                  (in_burst_sync || start_new_burst);
            assign rx_mem_wdata = descrambled_word;

            always @(posedge clk_gth or negedge rst_n) begin
                if (!rst_n) begin
                    raw_wr_ptr    <= 12'd0;
                    commit_wr_ptr <= 12'd0;
                    in_burst_sync <= 1'b0;
                    zero_idle_cnt <= 4'd0;
                end else if (!rx_block_locked) begin
                    raw_wr_ptr    <= 12'd0;
                    commit_wr_ptr <= 12'd0;
                    in_burst_sync <= 1'b0;
                    zero_idle_cnt <= 4'd0;
                end else if (gt_rxdatavalid_in[0]) begin
                    if (!in_burst_sync) begin
                        zero_idle_cnt <= 4'd0;
                        if (is_preamble_word0) begin
                            in_burst_sync <= 1'b1;
                            raw_wr_ptr    <= raw_wr_ptr + 12'd1;
                            commit_wr_ptr <= raw_wr_ptr + 12'd1;
                        end
                    end else begin
                        // [Rev 3.3 - QUAL06-RX-C01 / OISL-GTH-004] RXDATAVALID denotes valid
                        // optical stream words, including zero-valued payload words. Keep
                        // capture active until reset or block-lock loss; never interpret
                        // eight consecutive zero words as a burst terminator.
                        zero_idle_cnt <= 4'd0;
                        raw_wr_ptr    <= raw_wr_ptr + 12'd1;
                        commit_wr_ptr <= raw_wr_ptr + 12'd1;
                    end
                end
            end
        end else begin : gen_hw_byte_conserving_capture
            // Synchronize rx_pipe_xfer_ready defensively into clk_gth if needed
            (* ASYNC_REG = "TRUE" *) reg [1:0] pipe_rdy_gth_r = 2'b00;
            always @(posedge clk_gth or negedge rst_n) begin
                if (!rst_n) pipe_rdy_gth_r <= 2'b00;
                else        pipe_rdy_gth_r <= {pipe_rdy_gth_r[0], rx_pipe_xfer_ready};
            end
            // [Rev S2.1] Remove the raw control bypass around the two-stage CDC.
            wire eff_rx_pipe_ready = pipe_rdy_gth_r[1];

            assign rx_cap_ready = gth_rx_ready && rx_block_locked && eff_rx_pipe_ready;

            // [Rev D.1] Stage 1: isolate the raw GT output timing arc.
            // Valid is a cycle qualifier, while data may hold on invalid cycles.
            reg [31:0] rx_sample_word;
            reg        rx_sample_valid;
            reg [31:0] d1_word;
            reg        d1_valid;

            // [Rev D.1] Stage 2: carry the word and its write decision together.
            // The pointer is advanced only when this transaction reaches RAM.
            reg [31:0] rx_write_word;
            reg        rx_write_pending;

            wire        valid_gth_beat = rx_cap_ready && gt_rxdatavalid_in[0];
            wire [63:0] cand_win64     = {d1_word, rx_sample_word};

            // Detect the same four byte offsets using registered input data.
            // The older word supplies every leading byte of a matched prefix.
            wire cand_hit_off0  = (cand_win64[63:32] == 32'h77AD_5B58) || (cand_win64[63:32] == 32'h5555_5555);
            wire cand_hit_off1  = (cand_win64[55:24] == 32'h77AD_5B58) || (cand_win64[55:24] == 32'h5555_5555);
            wire cand_hit_off2  = (cand_win64[47:16] == 32'h77AD_5B58) || (cand_win64[47:16] == 32'h5555_5555);
            wire cand_hit_off3  = (cand_win64[39:8]  == 32'h77AD_5B58) || (cand_win64[39:8]  == 32'h5555_5555);
            wire cand_hit_in_d1 = d1_valid && (cand_hit_off0 || cand_hit_off1 || cand_hit_off2 || cand_hit_off3);

            wire start_new_burst_hw = rx_sample_valid && !in_burst_sync && cand_hit_in_d1;
            wire queue_write_now = rx_sample_valid && d1_valid &&
                                   (in_burst_sync || start_new_burst_hw);

            // [Rev D.1] Readiness cancels pending work immediately. The RAM WE,
            // data and pointer commit refer to one registered transaction.
            assign rx_mem_we    = rx_cap_ready && rx_write_pending;
            assign rx_mem_wdata = rx_write_word;

            always @(posedge clk_gth or negedge rst_n) begin
                if (!rst_n) begin
                    rx_sample_word  <= 32'd0;
                    rx_sample_valid <= 1'b0;
                    d1_word         <= 32'd0;
                    d1_valid        <= 1'b0;
                    rx_write_word   <= 32'd0;
                    rx_write_pending <= 1'b0;
                    raw_wr_ptr      <= 12'd0;
                    commit_wr_ptr   <= 12'd0;
                    in_burst_sync   <= 1'b0;
                    zero_idle_cnt   <= 4'd0;
                end else if (!rx_cap_ready) begin
                    // [Rev D.1] Clear all stages at the session boundary.
                    // A pending word must never become a post-recovery write.
                    rx_sample_word  <= 32'd0;
                    rx_sample_valid <= 1'b0;
                    d1_word         <= 32'd0;
                    d1_valid        <= 1'b0;
                    rx_write_word   <= 32'd0;
                    rx_write_pending <= 1'b0;
                    raw_wr_ptr      <= 12'd0;
                    commit_wr_ptr   <= 12'd0;
                    in_burst_sync   <= 1'b0;
                    zero_idle_cnt   <= 4'd0;
                end else begin
                    rx_sample_valid <= valid_gth_beat;
                    if (valid_gth_beat) begin
                        rx_sample_word <= descrambled_word;
                    end

                    // History advances only for a sampled valid GTH beat.
                    // Invalid gearbox cycles cannot consume or duplicate data.
                    rx_write_pending <= queue_write_now;
                    if (rx_sample_valid) begin
                        d1_word  <= rx_sample_word;
                        d1_valid <= 1'b1;
                    end
                    if (queue_write_now) begin
                        rx_write_word <= d1_word;
                        in_burst_sync <= 1'b1;
                    end

                    zero_idle_cnt <= 4'd0;
                    if (rx_mem_we) begin
                        raw_wr_ptr    <= raw_wr_ptr + 12'd1;
                        commit_wr_ptr <= raw_wr_ptr + 12'd1;
                    end
                end
            end
        end
    endgenerate

    always @(posedge clk_gth) begin
        if (rx_mem_we) begin
            rx_elast_mem[raw_wr_ptr[RX_ADDR_BITS-1:0]] <= rx_mem_wdata;
        end
    end

    // =======================================================
    // 3. DOWNSTREAM READ FSM (Drains Continuous 312.5 MHz Stream)
    // =======================================================
    reg  [11:0] rd_ptr;
    reg         draining_burst;
    wire [11:0] words_in_buf = commit_wr_ptr - rd_ptr;

    // Hierarchical telemetry registers probed by tb_gth64b66b_loopback.v
    reg  [7:0]  byte_out;
    reg  [15:0] out_clk_cnt;
    reg  [11:0] frame_byte_cnt;
    reg  [31:0] frame_out_id;

    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            rd_ptr         <= 12'd0;
            draining_burst <= 1'b0;
            down_data      <= 32'd0;
            down_dv        <= 1'b0;
        end else if (!rx_cap_ready) begin
            rd_ptr         <= 12'd0;
            draining_burst <= 1'b0;
            down_data      <= 32'd0;
            down_dv        <= 1'b0;
        end else begin
            if (!draining_burst) begin
                // Pre-buffer 16 words so continuous 312.5 MHz drain never underflows across 2-cycle gearbox pauses
                if (words_in_buf >= RX_START_WORDS[11:0]) begin
                    draining_burst <= 1'b1;
                    down_dv        <= 1'b1;
                    down_data      <= rx_elast_mem[rd_ptr[RX_ADDR_BITS-1:0]];
                    rd_ptr         <= rd_ptr + 12'd1;
                end else begin
                    down_dv        <= 1'b0;
                    down_data      <= 32'd0;
                end
            end else begin
                if (words_in_buf > 12'd0) begin
                    down_dv   <= 1'b1;
                    down_data <= rx_elast_mem[rd_ptr[RX_ADDR_BITS-1:0]];
                    rd_ptr    <= rd_ptr + 12'd1;
                end else begin
                    draining_burst <= 1'b0;
                    down_dv        <= 1'b0;
                    down_data      <= 32'd0;
                end
            end
        end
    end

    // =======================================================
    // 4. SUB-CYCLE 0.8 NS BYTE & FRAME TRACKERS (Matches u_error_inject)
    //    [Rev 3.4] Continuous modulo-3,117 tracking (no hardcoded 4-frame stop)
    // =======================================================
`ifndef SYNTHESIS
    integer b_sub;
    reg [31:0] cur_w;
    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            byte_out       <= 8'h00;
            out_clk_cnt    <= 16'd0;
            frame_byte_cnt <= 12'd0;
            frame_out_id   <= 32'd0;
        end else if ((SIM_MODE == 0) && !rx_cap_ready) begin
            byte_out       <= 8'h00;
            out_clk_cnt    <= 16'd0;
            frame_byte_cnt <= 12'd0;
        end else begin
            #0.001; // Sample down_dv & down_data right after posedge update
            if (down_dv) begin
                cur_w = down_data;
                if (frame_out_id == 32'd0) begin
                    frame_out_id   = 32'd1;
                    out_clk_cnt    = 16'd1;
                    frame_byte_cnt = 12'd0;
                end else begin
                    out_clk_cnt    = out_clk_cnt + 16'd1;
                end

                for (b_sub = 0; b_sub < 4; b_sub = b_sub + 1) begin
                    if (b_sub > 0) #(0.8);
                    byte_out = cur_w[31 - (b_sub * 8) -: 8];
                    if (frame_byte_cnt == 12'd3117) begin
                        frame_byte_cnt = 12'd1;
                        frame_out_id   = frame_out_id + 32'd1;
                        out_clk_cnt    = 16'd1;
                    end else begin
                        frame_byte_cnt = frame_byte_cnt + 12'd1;
                    end
                end
            end else begin
                // Hold frame_byte_cnt, out_clk_cnt, and frame_out_id across valid-low cycles
                byte_out <= 8'h00;
            end
        end
    end
`else
    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            byte_out       <= 8'h00;
            out_clk_cnt    <= 16'd0;
            frame_byte_cnt <= 12'd0;
            frame_out_id   <= 32'd0;
        end else if (down_dv) begin
            byte_out       <= down_data[31:24];
            out_clk_cnt    <= out_clk_cnt + 16'd1;
            frame_byte_cnt <= (frame_byte_cnt >= 12'd3114) ? 12'd3117 : (frame_byte_cnt + 12'd4);
            if (frame_out_id == 32'd0) frame_out_id <= 32'd1;
        end else begin
            byte_out       <= 8'h00;
            out_clk_cnt    <= 16'd0;
            frame_byte_cnt <= 12'd0;
            frame_out_id   <= 32'd0;
        end
    end
`endif

    // =======================================================
    // 5. INTERNAL ILA 2 (u_ila_1) GTH STAGE TELEMETRY COUNTERS
    //    [Rev 3.4] Modulo-3117 byte & frame tracking across word boundaries
    // =======================================================
    (* mark_debug = "true", dont_touch = "true" *) reg        dbg_gth_rx_ready;
    (* mark_debug = "true", dont_touch = "true" *) reg        dbg_rx_block_locked;
    (* mark_debug = "true", dont_touch = "true" *) reg        dbg_gth_rx_valid;
    (* mark_debug = "true", dont_touch = "true" *) reg [31:0] dbg_gth_rx_data;
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_gth_rx_byte_cnt;
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_gth_rx_frame_cnt;
    reg down_dv_d1;

    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            dbg_gth_rx_ready     <= 1'b0;
            dbg_rx_block_locked  <= 1'b0;
            dbg_gth_rx_valid     <= 1'b0;
            dbg_gth_rx_data      <= 32'd0;
            dbg_gth_rx_byte_cnt  <= 16'd0;
            dbg_gth_rx_frame_cnt <= 16'd0;
            down_dv_d1           <= 1'b0;
        end else begin
            dbg_gth_rx_ready    <= gth_rx_ready;
            dbg_rx_block_locked <= rx_block_locked;
            dbg_gth_rx_valid    <= down_dv;
            dbg_gth_rx_data     <= down_data;
            down_dv_d1          <= down_dv;

            if ((SIM_MODE == 0) && !rx_cap_ready) begin
                dbg_gth_rx_byte_cnt <= 16'd0;
                down_dv_d1          <= 1'b0;
            end else if (down_dv) begin
                if (!down_dv_d1 && (dbg_gth_rx_byte_cnt == 16'd0)) begin
                    dbg_gth_rx_byte_cnt  <= 16'd4;
                    dbg_gth_rx_frame_cnt <= dbg_gth_rx_frame_cnt + 16'd1;
                end else if (dbg_gth_rx_byte_cnt + 16'd4 > 16'd3117) begin
                    dbg_gth_rx_byte_cnt  <= (dbg_gth_rx_byte_cnt + 16'd4) - 16'd3117;
                    dbg_gth_rx_frame_cnt <= dbg_gth_rx_frame_cnt + 16'd1;
                end else begin
                    dbg_gth_rx_byte_cnt  <= dbg_gth_rx_byte_cnt + 16'd4;
                end
            end
        end
    end

    // =======================================================
    // SIMULATION-ONLY ELASTIC BUFFER INVARIANT ASSERTIONS
    // =======================================================
    // synthesis translate_off
    always @(posedge clk_gth) begin
        if (rst_n === 1'b1) begin
            if (commit_wr_ptr !== raw_wr_ptr) begin
                $fatal(1, "[GTH64B66B_RX POINTER VIOLATION] commit_wr_ptr (%0d) != raw_wr_ptr (%0d)!",
                       commit_wr_ptr, raw_wr_ptr);
            end
            if ((SIM_MODE == 0) && (!rx_cap_ready) && (rx_mem_we === 1'b1)) begin
                $fatal(1, "[GTH64B66B_RX GATE VIOLATION] rx_mem_we asserted while rx_cap_ready == 0!");
            end
        end
    end
    // synthesis translate_on

endmodule