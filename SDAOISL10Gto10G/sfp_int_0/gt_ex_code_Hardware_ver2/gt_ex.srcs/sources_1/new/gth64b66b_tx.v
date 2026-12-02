`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : gth64b66b_tx
Function     : 64B/66B External Gearbox Transmitter Adapter with Internal 
               Rate-Matching Elastic Buffer.
               - Receives 32-bit FSO frames (3117 Bytes/frame) from Error 
                 Injector / CDC 2 at 312.5 MHz (clk_312_5).
               - Adapts data stream to GTH TXUSRCLK2 (322.265625 MHz) by 
                 driving gt_txsequence_out (0..32), attaching 2-bit Sync 
                 Header 2'b01, performing bit-reversal (MSB-first optical 
                 transmission), and pausing data reads for 2 cycles when 
                 gt_txsequence_out == 32.

Module Function & Parameter Basis:
  - START_WORDS : Pre-buffers 780 words (ceil(3117/4)) of the initial frame so
    continuous 64B/66B gearbox extraction never underflows mid-frame.
  - SIM_MODE    : Inherited from SDAOISL10Gto10G_top single switch.
    * SIM_MODE != 0 (Standalone Simulation Mode): Hard-wires tx_pipe_xfer_ready
      to 1'b1 so cycle behavior matches Rev 3.4 identically.
    * SIM_MODE == 0 (Hardware / Recovery Mode): Extends TX pipeline flush into
      all elastic buffer pointers ('wr_ptr', 'rd_ptr'), streamer state
      ('stream_started', 'gt_txdata_reg', 'tx_active_reg'), and modulo-3117
      telemetry ('dbg_tx_fso_byte_cnt') whenever '!tx_pipe_xfer_ready', while
      allowing the 64B/66B gearbox sequence ('tx_seq_cnt', 'gt_txheader_out =
      6'b000001') to run continuously whenever 'gth_tx_ready == 1' so peer
      64B/66B block lock acquires immediately without deadlock.

Revision History:
  - Rev 1.0 (Initial) : Basic 64B/66B Gearbox sequence generator.
  - Rev 2.0 (2026-10-20) : Added internal dual-clock rate-matching elastic 
    buffer (elast_mem) and encapsulated ILA 1 (TX Stage) debug registers 
    inside module to keep SDAOISL10Gto10G_top RTL schematic clean.
  - Rev 3.0 (2026-10-21 05:18 KST) : Restored pure 2'b01 sync header 
    (6'b000001) and zero-idle output prior to frame start.
  - Rev 3.1 (2026-10-21 05:27 KST) : Added First-Word Fall-Through (FWFT) 
    bypass on elast_mem.
  - Rev 3.2 (2026-10-21 12:21 KST) : Separated pre-frame 00000000 from 
    active frame start by driving gt_txdata_out via immediate first-word 
    mux when up_valid_in asserts, ensuring gt_txdata_out transitions to 
    active data at the exact instant tx_byte_cnt = 1 begins and returns 
    to 00000000 cleanly when Frame 4 (MGMT) completes.
  - Rev 3.3 (2026-11-01 15:49 KST) : [Audit Fix OISL-GTH-001 & OISL-GTH-003 - Startup Reserve & Registered Output]
    1. [Fix OISL-GTH-003]: Added 'START_WORDS = 780' parameter and 'stream_started'
       guard to reserve one full 3,117-byte frame (ceil(3117/4) = 780 words) in
       'elast_mem' before enabling continuous 64B/66B gearbox extraction, preventing
       mid-frame buffer underflow across the 312.5 MHz to 322.265625 MHz rate adaptation.
    2. [Fix OISL-GTH-001]: Drove 'gt_txdata_out' exclusively from the registered
       'gt_txdata_reg' read pipeline (removing the combinational 'up_data_in' bypass
       that previously emitted the first words before 'rd_ptr' advanced and caused
       duplicate initial words).
  - Rev 3.4 (2026-11-05 07:05 KST) : [Audit Section 3 & 6 Fix - Modulo-3117 Debug Telemetry & Clock Note]
    1. Updated 'dbg_tx_fso_byte_cnt' and 'dbg_tx_fso_frame_cnt' to perform true
       modulo-3,117 byte accumulation across 32-bit word boundaries so multi-frame
       continuous streams count every 3,117-byte SDA frame accurately.
    2. Documented that in the top-level hardware architecture (SDAOISL10Gto10G_top.v),
       both 'clk_312_5' and 'clk_gth' are driven by 'tx0_clk' (synchronous buffer
       operation); if operated with asynchronous clocks in hardware, gray-coded
       pointer synchronization is required.
  - Rev 3.5 (2026-11-11 KST) : [Batch 2 Tahap 3B - Full Elastic Buffer & Streamer State Flush on Recovery]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 3.4 behavior)
       and input 'tx_pipe_xfer_ready' from 'sda_encoder'.
    2. Reset 'wr_ptr', 'rd_ptr', 'stream_started', 'gt_txdata_reg',
       'tx_active_reg', and 'dbg_tx_fso_byte_cnt' whenever '!elast_pipe_ready'
       while keeping the 64B/66B gearbox counter & '2'b01' sync header active
       whenever 'gth_tx_ready == 1' so post-recovery frames always start from
       Byte 0 ('32'h77AD_5B58') at 'elast_mem[0]' with zero stale residual state.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Qualify elastic-buffer transfer permission only through the existing
    destination synchronizer. Remove the raw cross-domain control bypass.
    Retain the SIM_MODE behavior, interface, and local GTH-ready guard.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev K11.1 - 2026-11-23 KST - Zero-CARRY8 Prefetch & Zero-CE Bypass Capture]
    1. Maintain registered rd_ptr_p1_q (rd_ptr + 1) and buf_nonempty_q so
       next_rd_ptr and same_addr_wr evaluate without 12-bit CARRY8 subtraction
       or incrementer chains in the BRAM ADDRB / bypass cone (-0.254 ns).
    2. Capture hw_bypass_data_q unconditionally on clk_gth (qualified solely by
       hw_bypass_valid_q), removing the 32-load CE endpoint (-0.285 ns).
    3. Drive gt_txdata_out from dedicated fabric FF gt_txdata_reg (0 LUTs to
       GTHE3_CHANNEL/TXDATA, 100% cycle-identical to Rev 3.4 / S2.1 / r8).
===========================================================================
*/

module gth64b66b_tx #(
    parameter integer START_WORDS = 780,
    parameter integer SIM_MODE    = 1
)(
    input  wire        clk_312_5,          // Upstream 32-bit Stream Clock (tx0_clk in SDAOISL10Gto10G_top)
    input  wire        clk_gth,            // GTH TXUSRCLK2 (tx0_clk)
    input  wire        rst_n,              // Active-low reset
    input  wire        gth_tx_ready,       // High when GTH TX initialization is done
    input  wire        tx_pipe_xfer_ready, // High when upstream TX CDC1/FEC/CDC2 flush is complete

    // Upstream Interface from Error Injector / CDC 2 (3117 Bytes /frame)
    input  wire [31:0] up_data_in,
    input  wire        up_valid_in,
    output wire        tx_stall_out,

    // Downstream Interface to GTH Transceiver Primitive
    output wire [31:0] gt_txdata_out,
    output reg  [5:0]  gt_txheader_out,
    output reg  [6:0]  gt_txsequence_out
);

    assign tx_stall_out = 1'b0;

    function [31:0] bit_rev32(input [31:0] d);
        integer i;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                bit_rev32[i] = d[31 - i];
            end
        end
    endfunction

    wire elast_wr_ready;
    wire elast_rd_ready;

    generate
        if (SIM_MODE != 0) begin : gen_sim_elast_ready
            // [Rev S2.1] Only the destination-synchronized transfer command
            // controls elasticity; local PHY readiness still provides cut-off.
            assign elast_wr_ready = gth_tx_ready;
            assign elast_rd_ready = gth_tx_ready;
        end else begin : gen_hw_elast_ready
            (* ASYNC_REG = "TRUE" *) reg [1:0] pipe_rdy_wr_s = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] pipe_rdy_rd_s = 2'b00;

            always @(posedge clk_312_5 or negedge rst_n) begin
                if (!rst_n) pipe_rdy_wr_s <= 2'b00;
                else        pipe_rdy_wr_s <= {pipe_rdy_wr_s[0], tx_pipe_xfer_ready};
            end

            always @(posedge clk_gth or negedge rst_n) begin
                if (!rst_n) pipe_rdy_rd_s <= 2'b00;
                else        pipe_rdy_rd_s <= {pipe_rdy_rd_s[0], tx_pipe_xfer_ready};
            end

            assign elast_wr_ready = gth_tx_ready && pipe_rdy_wr_s[1];
            assign elast_rd_ready = gth_tx_ready && pipe_rdy_rd_s[1];
        end
    endgenerate

    // =======================================================
    // 1. INTERNAL RATE-MATCHING ELASTIC BUFFER
    //    Note: Synchronous when clk_312_5 and clk_gth are tied to tx0_clk
    //          as in SDAOISL10Gto10G_top.v.
    // =======================================================
    reg  [11:0] wr_ptr;
    reg  [11:0] rd_ptr;
    wire        elast_we = up_valid_in && elast_wr_ready;

    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 12'd0;
        end else if (!elast_wr_ready) begin
            wr_ptr <= 12'd0;
        end else if (elast_we) begin
            wr_ptr <= wr_ptr + 12'd1;
        end
    end

    // =======================================================
    // 2. 64B/66B 32-BIT GEARBOX STREAMER (66 Cycles: 0..65 -> Seq 0..32)
    // =======================================================
    // [Rev 3.3 - OISL-GTH-003] Reserve ceil(3117/4) = 780 words once before continuous TX.
    // Never pause the gearbox to refill after starting.
    reg         stream_started;
    reg  [6:0]  tx_seq_cnt;
    (* shreg_extract = "no" *) reg [31:0] gt_txdata_reg;
    reg         tx_active_reg;
    reg  [11:0] rd_ptr_p1_q;
    reg         buf_nonempty_q;
    wire        pause_data_cycle = (tx_seq_cnt == 7'd64) || (tx_seq_cnt == 7'd65);
    wire [11:0] words_avail      = wr_ptr - rd_ptr;

    // [Rev K11.1] Zero-CARRY8 pop & next_rd_ptr lookahead!
    wire        eff_nonempty = (SIM_MODE == 0) ? buf_nonempty_q : (words_avail > 12'd0);
    wire        hw_pop_now   = gth_tx_ready && elast_rd_ready && (!pause_data_cycle) &&
                               stream_started && eff_nonempty;
    wire [11:0] next_rd_ptr  = (!gth_tx_ready || !elast_rd_ready) ? 12'd0 :
                               (hw_pop_now ? rd_ptr_p1_q : rd_ptr);
    wire        wr_eq_rd     = (wr_ptr == rd_ptr);
    wire        wr_eq_rd_p1  = (wr_ptr == rd_ptr_p1_q);

    wire [31:0] sim_read_word;
    wire [31:0] hw_read_word;
    wire [31:0] hw_prefetched_word;
    genvar byte_lane;
    generate
        if (SIM_MODE == 0) begin : gen_hw_storage
            assign sim_read_word = 32'd0;
            reg        hw_bypass_valid_q;
            (* shreg_extract = "no" *) reg [31:0] hw_bypass_data_q;
            wire       same_addr_wr = gth_tx_ready && elast_rd_ready && elast_we &&
                                      (hw_pop_now ? wr_eq_rd_p1 : wr_eq_rd);

            for (byte_lane = 0; byte_lane < 4; byte_lane = byte_lane + 1) begin : lane
                (* ram_style = "block" *) reg [7:0] elast_mem [0:4095];
                reg [7:0] read_q;
                always @(posedge clk_312_5) begin
                    if (elast_we)
                        elast_mem[wr_ptr] <= up_data_in[8*byte_lane +: 8];
                end
                always @(posedge clk_gth) begin
                    read_q <= elast_mem[next_rd_ptr];
                end
                assign hw_read_word[8*byte_lane +: 8] = read_q;
            end

            // Unconditional data capture removes 32-load CE from same_addr_wr!
            always @(posedge clk_gth) begin
                hw_bypass_data_q <= up_data_in;
            end

            always @(posedge clk_gth or negedge rst_n) begin
                if (!rst_n) begin
                    hw_bypass_valid_q <= 1'b0;
                end else if (!gth_tx_ready || !elast_rd_ready) begin
                    hw_bypass_valid_q <= 1'b0;
                end else begin
                    hw_bypass_valid_q <= same_addr_wr;
                end
            end

            assign hw_prefetched_word = hw_bypass_valid_q ? hw_bypass_data_q : hw_read_word;
        end else begin : gen_sim_storage
            (* ram_style = "distributed" *) reg [31:0] elast_mem [0:4095];
            always @(posedge clk_312_5) begin
                if (elast_we)
                    elast_mem[wr_ptr] <= up_data_in;
            end
            assign sim_read_word      = elast_mem[rd_ptr];
            assign hw_read_word       = 32'd0;
            assign hw_prefetched_word = 32'd0;
        end
    endgenerate

    wire [31:0] selected_raw_word = (SIM_MODE == 0) ? hw_prefetched_word : sim_read_word;

    always @(posedge clk_gth or negedge rst_n) begin
        if (!rst_n) begin
            stream_started    <= 1'b0;
            tx_seq_cnt        <= 7'd0;
            rd_ptr            <= 12'd0;
            rd_ptr_p1_q       <= 12'd1;
            buf_nonempty_q    <= 1'b0;
            gt_txdata_reg     <= 32'd0;
            tx_active_reg     <= 1'b0;
            gt_txheader_out   <= 6'b000001;
            gt_txsequence_out <= 7'd0;
        end else if (!gth_tx_ready) begin
            stream_started    <= 1'b0;
            tx_seq_cnt        <= 7'd0;
            rd_ptr            <= 12'd0;
            rd_ptr_p1_q       <= 12'd1;
            buf_nonempty_q    <= 1'b0;
            gt_txdata_reg     <= 32'd0;
            tx_active_reg     <= 1'b0;
            gt_txheader_out   <= 6'b000001;
            gt_txsequence_out <= 7'd0;
        end else begin
            if (tx_seq_cnt == 7'd65)
                tx_seq_cnt <= 7'd0;
            else
                tx_seq_cnt <= tx_seq_cnt + 7'd1;

            gt_txsequence_out <= {1'b0, tx_seq_cnt[6:1]};
            gt_txheader_out   <= 6'b000001;

            if (!elast_rd_ready || !elast_wr_ready) begin
                if (!elast_rd_ready) begin
                    stream_started <= 1'b0;
                    rd_ptr         <= 12'd0;
                    rd_ptr_p1_q    <= 12'd1;
                    gt_txdata_reg  <= 32'd0;
                    tx_active_reg  <= 1'b0;
                end
                buf_nonempty_q <= 1'b0;
            end else begin
                if (!stream_started && (words_avail >= START_WORDS[11:0]))
                    stream_started <= 1'b1;

                if (elast_we && !hw_pop_now)
                    buf_nonempty_q <= 1'b1;
                else if (!elast_we && hw_pop_now)
                    buf_nonempty_q <= ~wr_eq_rd_p1;

                if (!pause_data_cycle) begin
                    if (stream_started && eff_nonempty) begin
                        gt_txdata_reg <= bit_rev32(selected_raw_word);
                        rd_ptr        <= rd_ptr_p1_q;
                        rd_ptr_p1_q   <= rd_ptr_p1_q + 12'd1;
                        tx_active_reg <= 1'b1;
                    end else begin
                        gt_txdata_reg <= 32'd0;
                        tx_active_reg <= 1'b0;
                    end
                end
            end
        end
    end

    // [Rev K11.1] Pure fabric FF drives GTHE3_CHANNEL TXDATA directly (0 LUTs)
    assign gt_txdata_out = gt_txdata_reg;

    // =======================================================
    // 3. INTERNAL ILA 1 (u_ila_0) TX STAGE TELEMETRY COUNTERS
    //    [Rev 3.4] Modulo-3117 byte & frame tracking across word boundaries
    // =======================================================
    (* mark_debug = "true", dont_touch = "true" *) reg        dbg_tx_fso_valid;
    (* mark_debug = "true", dont_touch = "true" *) reg [31:0] dbg_tx_fso_data;
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_tx_fso_byte_cnt;
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_tx_fso_frame_cnt;
    reg up_valid_d1;

    always @(posedge clk_312_5 or negedge rst_n) begin
        if (!rst_n) begin
            dbg_tx_fso_valid     <= 1'b0;
            dbg_tx_fso_data      <= 32'd0;
            dbg_tx_fso_byte_cnt  <= 16'd0;
            dbg_tx_fso_frame_cnt <= 16'd0;
            up_valid_d1          <= 1'b0;
        end else if ((SIM_MODE == 0) && !elast_wr_ready) begin
            dbg_tx_fso_valid    <= 1'b0;
            dbg_tx_fso_data     <= 32'd0;
            dbg_tx_fso_byte_cnt <= 16'd0;
            up_valid_d1         <= 1'b0;
        end else begin
            dbg_tx_fso_valid <= elast_we;
            dbg_tx_fso_data  <= up_data_in;
            up_valid_d1      <= elast_we;

            if (elast_we) begin
                if (!up_valid_d1 && (dbg_tx_fso_byte_cnt == 16'd0)) begin
                    dbg_tx_fso_byte_cnt  <= 16'd4;
                    dbg_tx_fso_frame_cnt <= dbg_tx_fso_frame_cnt + 16'd1;
                end else if (dbg_tx_fso_byte_cnt >= 16'd3114) begin
                    // [Rev K14.1] Exact integer equivalence (x + 4 > 3117 <=> x >= 3114) removes 2x CARRY8!
                    dbg_tx_fso_byte_cnt  <= dbg_tx_fso_byte_cnt - 16'd3113;
                    dbg_tx_fso_frame_cnt <= dbg_tx_fso_frame_cnt + 16'd1;
                end else begin
                    dbg_tx_fso_byte_cnt  <= dbg_tx_fso_byte_cnt + 16'd4;
                end
            end
        end
    end

endmodule