`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : tb_SDAOISL_batch2_sustained_tp
Description  : Batch 2 Long-Duration Sustained Throughput, Multi-Window
               Table 2-4 Cadence, Pointer/Ledger/Gray Wrap-Around (>=128 Pkts),
               Unique Packet ID Anti-Loss/Anti-Duplicate, FIFO Equilibrium,
               and Direct Timestamp Pipelined Egress Verification Testbench.

Module Function & Parameter Basis:
  - Instantiates unmodified SDAOISL10Gto10G_top (Rev 3.6) with SIM_MODE == 0
    and production hardware defaults intact (LOOPBACK_ARQ_DIRECT = 0,
    ARQ_SIM_SCALE_ENABLE = 0, ARQ_HOLDOFF_CFG = 8'd255, ARQ_HOLDOFF_MULT = 16,
    ARQ_MAX_RETX = 3'd5, END_ON_VALID_GAP = 1, USE_S_READY_HANDSHAKE = 1).
    Note: ETH_SIM_SPEEDUP = 1'b1 is used strictly in simulation to accelerate
    10GBASE-R CDR startup reset; hardware synthesis retains ETH_SIM_SPEEDUP = 0.
  - Injects 132 uniquely tagged Ethernet packets (63,100 words = 252,400 MAC B)
    over SFP1 10GBASE-R with zero forces on DUT datapath signals:
      * Phase A : 16 x 2,000B Jumbo frames (32 segments: 1,900B + 100B).
      * Phase B : 116 x 1,900B single-segment frames (29 bursts x 4 back-to-back).
  - Observation boundary: u_dut.pc2_xgmii_txd/txc (pre-PC2 physical NIC).

Revision History:
  - Rev 1.0 (2026-11-11 KST) : Initial Batch 2 Tahap 5A sustained-traffic TB.
  - Rev 1.1 (2026-11-11 KST) : Added 4.0 us steady 10GBASE-R PCS lock qualifier.
  - Rev 1.2 (2026-11-11 KST) : Added TX 200M / Opt RX / RX 200M cadence checks.
  - Rev 1.3 (2026-11-11 KST) : [Auditor 5-Priority Closure] Expanded to 132
    uniquely tagged packets (wrapping 32-slot ledger 4x, 6-bit Gray counter 2x,
    and 4,096-word RAM pointers 15x), chained consecutive 25-frame cadence
    windows, verified 1st-half vs 2nd-half FIFO occupancy equilibrium, added
    direct launch-before-prior-/T/ timestamp proof, and separated PASS labels.
===========================================================================
*/

module tb_SDAOISL_batch2_sustained_tp ();

    localparam [71:0]  STD_PREAMBLE_OISL = 72'h77_AD_5B_58_43_64_1E_2E_26;
    localparam integer PHASE_A_PKTS      = 16;  // 16 x 2,000B (32 segments: 1900B + 100B)
    localparam integer PHASE_B_PKTS      = 116; // 116 x 1,900B (29 x 4-pkt pipelined bursts)
    localparam integer TOTAL_TEST_PKTS   = PHASE_A_PKTS + PHASE_B_PKTS; // 132 packets (>=128)
    localparam integer TOTAL_EXP_SEGS    = (PHASE_A_PKTS * 2) + PHASE_B_PKTS; // 148 segments
    localparam integer TOTAL_EXP_WORDS   = (PHASE_A_PKTS * 500) + (PHASE_B_PKTS * 475); // 63,100 words

    // =========================================================================
    // 1. CLOCKS & SERIAL LINKS (SFP1 External NIC <-> DUT, SFP2 Optical Loopback)
    // =========================================================================
    reg        sys_clk_p    = 1'b0;
    wire       sys_clk_n    = ~sys_clk_p;
    reg        fso_refclk_p = 1'b0;
    wire       fso_refclk_n = ~fso_refclk_p;
    reg        mgtrefclk_p  = 1'b0;
    wire       mgtrefclk_n  = ~mgtrefclk_p;

    always #2.5 sys_clk_p    = ~sys_clk_p;    // 200.00 MHz (5.000 ns)
    always #3.2 fso_refclk_p = ~fso_refclk_p; // 156.25 MHz (6.400 ns)
    always #3.2 mgtrefclk_p  = ~mgtrefclk_p;

    wire [1:0]  tx_disable;
    wire        fan;
    wire [3:0]  dut_txp_out, dut_txn_out;
    wire [3:0]  dut_rxp_in,  dut_rxn_in;
    wire        pc_nic_txp,  pc_nic_txn;

    assign dut_rxp_in = {2'b00, dut_txp_out[1], pc_nic_txp};
    assign dut_rxn_in = {2'b00, dut_txn_out[1], pc_nic_txn};

    wire [31:0] tx_fso_data_out, rx_fso_data_out, rx_dec_pld_tdata, pc2_xgmii_txd;
    wire [7:0]  rx_dec_hdr_tdata;
    wire [3:0]  pc2_xgmii_txc;
    wire        tx_fso_valid_out, rx_fso_valid_out, rx_dec_hdr_tvalid, rx_dec_pld_tvalid;
    wire        rx_preamble_locked, rx_block_locked, gth_link_up, eth_data_error_flag;

    // =========================================================================
    // 2. UNMODIFIED PRODUCTION DUT (SIM_MODE == 0)
    // =========================================================================
    SDAOISL10Gto10G_top #(
        .SIM_MODE        (0),
        .ETH_SIM_SPEEDUP (1'b1)
    ) u_dut (
        .sys_clk_p           (sys_clk_p),
        .sys_clk_n           (sys_clk_n),
        .tx_disable          (tx_disable),
        .fso_refclk_n        (fso_refclk_n),
        .fso_refclk_p        (fso_refclk_p),
        .fan                 (fan),
        .mgtrefclk_n         (mgtrefclk_n),
        .mgtrefclk_p         (mgtrefclk_p),
        .RXN_IN              (dut_rxn_in),
        .RXP_IN              (dut_rxp_in),
        .TXN_OUT             (dut_txn_out),
        .TXP_OUT             (dut_txp_out),
        .tx_fso_data_out     (tx_fso_data_out),
        .tx_fso_valid_out    (tx_fso_valid_out),
        .rx_fso_data_out     (rx_fso_data_out),
        .rx_fso_valid_out    (rx_fso_valid_out),
        .rx_dec_hdr_tdata    (rx_dec_hdr_tdata),
        .rx_dec_hdr_tvalid   (rx_dec_hdr_tvalid),
        .rx_dec_pld_tdata    (rx_dec_pld_tdata),
        .rx_dec_pld_tvalid   (rx_dec_pld_tvalid),
        .pc2_xgmii_txd       (pc2_xgmii_txd),
        .pc2_xgmii_txc       (pc2_xgmii_txc),
        .rx_preamble_locked  (rx_preamble_locked),
        .rx_block_locked     (rx_block_locked),
        .gth_link_up         (gth_link_up),
        .eth_data_error_flag (eth_data_error_flag)
    );

    reg tb_eth_speedup = 1'b0;
    initial begin
        force u_dut.front_end_inst.sim_speedup_control = 1'b0;
        #400;
        tb_eth_speedup = 1'b1;
        release u_dut.front_end_inst.sim_speedup_control;
    end

    // =========================================================================
    // 3. EXTERNAL PC1 10GBASE-R SFP+ NIC WITH UNIQUE PACKET-ID AXIS GENERATOR
    // =========================================================================
    wire        pc_nic_clk, pc_nic_rst_n, pc_nic_resetdone, pc_nic_txuserrdy, pc_nic_qpll_lock;
    wire [7:0]  pc_nic_status;
    reg  [31:0] pc1_axis_tdata  = 32'd0;
    reg  [3:0]  pc1_axis_tkeep  = 4'hF;
    reg         pc1_axis_tvalid = 1'b0;
    reg         pc1_axis_tlast  = 1'b0;
    wire        pc1_axis_tready;
    wire [31:0] pc1_xgmii_txd;
    wire [3:0]  pc1_xgmii_txc;

    reg  [6:0]  pc_nic_por_cnt = 7'd0;
    reg         pc_nic_rst     = 1'b1;
    always @(posedge u_dut.clk_100M) begin
        if (!u_dut.clk_wiz_locked) begin
            pc_nic_por_cnt <= 7'd0;
            pc_nic_rst     <= 1'b1;
        end else if (pc_nic_por_cnt < 7'd48) begin
            pc_nic_por_cnt <= pc_nic_por_cnt + 7'd1;
            pc_nic_rst     <= 1'b1;
        end else begin
            pc_nic_rst     <= 1'b0;
        end
    end

    xgmii_tx_encoder u_pc1_xgmii_enc (
        .clk           (pc_nic_clk),
        .rst_n         (pc_nic_rst_n),
        .s_axis_tdata  (pc1_axis_tdata),
        .s_axis_tkeep  (pc1_axis_tkeep),
        .s_axis_tvalid (pc1_axis_tvalid),
        .s_axis_tlast  (pc1_axis_tlast),
        .s_axis_tready (pc1_axis_tready),
        .xgmii_txd     (pc1_xgmii_txd),
        .xgmii_txc     (pc1_xgmii_txc)
    );

    eth_rx_front_end_top #(
        .RUN_MODE (0)
    ) u_pc_sfp_nic (
        .clk                 (u_dut.tx0_clk),
        .rst_n               (u_dut.rst_n),
        .xgmii_rxd           (32'd0),
        .xgmii_rxc           (4'd0),
        .backend_xgmii_txd   (pc1_xgmii_txd),
        .backend_xgmii_txc   (pc1_xgmii_txc),
        .fso_data_out        (),
        .fso_valid           (),
        .fso_last            (),
        .fso_ready           (1'b1),
        .seg_valid_bytes     (),
        .refclk_p            (fso_refclk_p),
        .refclk_n            (fso_refclk_n),
        .reset               (pc_nic_rst),
        .dclk                (u_dut.clk_100M),
        .sfp_signal_detect   (1'b1),
        .sim_speedup_control (tb_eth_speedup),
        .rxp                 (dut_txp_out[0]),
        .rxn                 (dut_txn_out[0]),
        .txp                 (pc_nic_txp),
        .txn                 (pc_nic_txn),
        .phy_tx_disable      (),
        .eth_datapath_clk    (pc_nic_clk),
        .eth_datapath_rst_n  (pc_nic_rst_n),
        .shared_qpll0_clk    (),
        .shared_qpll0_refclk (),
        .shared_qpll0_lock   (pc_nic_qpll_lock),
        .eth_core_status     (pc_nic_status),
        .eth_resetdone       (pc_nic_resetdone),
        .eth_txuserrdy       (pc_nic_txuserrdy)
    );

    reg  [8:0] dut_eth_steady_cnt    = 9'd0;
    reg  [8:0] pc_eth_steady_cnt     = 9'd0;
    wire       dut_eth_steady_locked = (dut_eth_steady_cnt == 9'd400);
    wire       pc_eth_steady_locked  = (pc_eth_steady_cnt  == 9'd400);

    always @(posedge u_dut.clk_100M) begin
        if ((u_dut.shared_qpll0_lock === 1'b1) && (u_dut.eth_resetdone === 1'b1) &&
            (u_dut.eth_txuserrdy === 1'b1)     && (u_dut.eth_datapath_rst_n === 1'b1) &&
            (u_dut.eth_core_status[0] === 1'b1)) begin
            if (dut_eth_steady_cnt < 9'd400) dut_eth_steady_cnt <= dut_eth_steady_cnt + 9'd1;
        end else begin
            dut_eth_steady_cnt <= 9'd0;
        end

        if ((pc_nic_qpll_lock === 1'b1) && (pc_nic_resetdone === 1'b1) &&
            (pc_nic_txuserrdy === 1'b1) && (pc_nic_rst_n === 1'b1) &&
            (pc_nic_status[0] === 1'b1)) begin
            if (pc_eth_steady_cnt < 9'd400) pc_eth_steady_cnt <= pc_eth_steady_cnt + 9'd1;
        end else begin
            pc_eth_steady_cnt <= 9'd0;
        end
    end

    // Deterministic Unique Packet Word Builder:
    // - Word 3  : {16'hB21D, pkt_id} (Header ID)
    // - Word 5  : {8'hFB, 8'hFD, pkt_id} (Data-lane /S/ & /T/ immunity test!)
    // - Word 9..11 : "Kookmin FSO "
    // - Word N-2: {16'hFA11, pkt_id} (Tags the 100B continuation segment too!)
    // - Word N-1: 32'hDEAD_BEEF (Preserves baseline FCS marker)
    function [31:0] build_unique_pkt_word(
        input [15:0] pkt_id,
        input [15:0] w_idx,
        input [15:0] total_words
    );
        begin
            if (w_idx == 16'd0)                     build_unique_pkt_word = 32'hDA02_0304;
            else if (w_idx == 16'd1)                build_unique_pkt_word = 32'h0506_5A01;
            else if (w_idx == 16'd2)                build_unique_pkt_word = 32'h0203_0800;
            else if (w_idx == 16'd3)                build_unique_pkt_word = {16'hB21D, pkt_id};
            else if (w_idx == 16'd4)                build_unique_pkt_word = {~pkt_id, pkt_id} ^ 32'hA55A_3CC3;
            else if (w_idx == 16'd5)                build_unique_pkt_word = {8'hFB, 8'hFD, pkt_id};
            else if (w_idx == 16'd9)                build_unique_pkt_word = "Kook";
            else if (w_idx == 16'd10)               build_unique_pkt_word = "min ";
            else if (w_idx == 16'd11)               build_unique_pkt_word = "FSO ";
            else if (w_idx == (total_words - 16'd2))build_unique_pkt_word = {16'hFA11, pkt_id};
            else if (w_idx == (total_words - 16'd1))build_unique_pkt_word = 32'hDEAD_BEEF;
            else                                    build_unique_pkt_word = ({pkt_id, w_idx} ^ 32'h5C3A_96E1) + {16'd0, pkt_id};
        end
    endfunction

    task send_pc1_packet(input [15:0] pkt_id, input [15:0] total_words);
        integer w;
        begin
            for (w = 0; w < total_words; w = w + 1) begin
                pc1_axis_tdata  <= build_unique_pkt_word(pkt_id, w[15:0], total_words);
                pc1_axis_tkeep  <= 4'hF;
                pc1_axis_tvalid <= 1'b1;
                pc1_axis_tlast  <= (w == (total_words - 1));
                @(posedge pc_nic_clk);
                while (pc1_axis_tready !== 1'b1) @(posedge pc_nic_clk);
            end
            pc1_axis_tvalid <= 1'b0;
            pc1_axis_tlast  <= 1'b0;
            repeat (4) @(posedge pc_nic_clk);
        end
    endtask

    // =========================================================================
    // 4. EXTERNAL 3,117B SOF MONITOR & CONSECUTIVE MULTI-WINDOW CADENCE CHECKS
    // =========================================================================
    wire clk_200m    = u_dut.clk_logic;
    wire clk_tx      = u_dut.tx0_clk;
    wire clk_rx      = u_dut.rx0_clk;
    wire clk_eth_egr = u_dut.eth_datapath_clk;

    reg  measure_windows_en = 1'b0;

    function [31:0] tb_bit_rev32(input [31:0] d);
        integer b_i;
        begin
            for (b_i = 0; b_i < 32; b_i = b_i + 1)
                tb_bit_rev32[b_i] = d[31 - b_i];
        end
    endfunction

    reg  [71:0] ext_rx_win72             = 72'd0;
    reg         ext_sof_locked           = 1'b0;
    integer     ext_byte_in_frame        = 0;
    integer     ext_verified_sof_frames  = 0;
    integer     ext_sof_continuity_err   = 0;
    integer     ext_invalid_sync_hdr_err = 0;

    integer     opt_win_sub_cnt          = 0;
    integer     opt_win_pass_cnt         = 0;
    integer     opt_win_fail_cnt         = 0;
    real        opt_win_start_ns         = 0.0;
    real        opt_cur_span_ns          = 0.0;
    real        opt_min_win_ns           = 1.0e9;
    real        opt_max_win_ns           = 0.0;
    real        opt_sum_win_ns           = 0.0;

    task ext_inspect_optical_byte(input [7:0] rx_b, input real byte_time_ns);
    begin
        ext_rx_win72 = {ext_rx_win72[63:0], rx_b};
        if (!ext_sof_locked) begin
            if (ext_rx_win72 === STD_PREAMBLE_OISL) begin
                ext_sof_locked          = 1'b1;
                ext_byte_in_frame       = 9;
                ext_verified_sof_frames = 1;
            end
        end else begin
            if (ext_byte_in_frame == 3117) ext_byte_in_frame = 1;
            else                           ext_byte_in_frame = ext_byte_in_frame + 1;

            if (ext_byte_in_frame == 9) begin
                if (ext_rx_win72 !== STD_PREAMBLE_OISL) begin
                    ext_sof_continuity_err = ext_sof_continuity_err + 1;
                    $fatal(1, "[EXT OPTICAL SOF FATAL] Frame #%0d lost 3,117B boundary! Got 0x%018X",
                           ext_verified_sof_frames + 1, ext_rx_win72);
                end else begin
                    ext_verified_sof_frames = ext_verified_sof_frames + 1;
                    if (measure_windows_en) begin
                        if (opt_win_sub_cnt == 0) begin
                            opt_win_start_ns = byte_time_ns;
                            opt_win_sub_cnt  = 1;
                        end else if (opt_win_sub_cnt < 25) begin
                            opt_win_sub_cnt  = opt_win_sub_cnt + 1;
                        end else begin
                            opt_cur_span_ns  = byte_time_ns - opt_win_start_ns;
                            opt_sum_win_ns   = opt_sum_win_ns + opt_cur_span_ns;
                            if (opt_cur_span_ns < opt_min_win_ns) opt_min_win_ns = opt_cur_span_ns;
                            if (opt_cur_span_ns > opt_max_win_ns) opt_max_win_ns = opt_cur_span_ns;
                            if ((opt_cur_span_ns >= 62328.0) && (opt_cur_span_ns <= 62352.0))
                                opt_win_pass_cnt = opt_win_pass_cnt + 1;
                            else
                                opt_win_fail_cnt = opt_win_fail_cnt + 1;
                            opt_win_start_ns = byte_time_ns;
                            opt_win_sub_cnt  = 1;
                        end
                    end
                end
            end
        end
    end
    endtask

    reg [31:0] ext_cur_word;
    always @(posedge clk_rx) begin
        if (u_dut.rst_n_rx0 && u_dut.gth_rx_ready && rx_block_locked) begin
            if ((u_dut.gt_rxheadervalid_int[0] === 1'b1) && (u_dut.gt_rxheader_int[1:0] !== 2'b01))
                ext_invalid_sync_hdr_err <= ext_invalid_sync_hdr_err + 1;
            if (u_dut.gt_rxdatavalid_int[0] === 1'b1) begin
                ext_cur_word = tb_bit_rev32(u_dut.gt_rxdata_int);
                ext_inspect_optical_byte(ext_cur_word[31:24], $realtime);
                ext_inspect_optical_byte(ext_cur_word[23:16], $realtime + 0.775758);
                ext_inspect_optical_byte(ext_cur_word[15:8],  $realtime + 1.551515);
                ext_inspect_optical_byte(ext_cur_word[7:0],   $realtime + 2.327273);
            end
        end
    end

    // Chained Consecutive 25-Frame Window Monitors on TX 200M & RX 200M
    reg     tx_cdc1_hdr_d1   = 1'b0;
    integer tx_win_sub_cnt   = 0;
    integer tx_win_pass_cnt  = 0;
    integer tx_win_fail_cnt  = 0;
    real    tx_win_start_ns  = 0.0;
    real    tx_cur_span_ns   = 0.0;
    real    tx_min_win_ns    = 1.0e9;
    real    tx_max_win_ns    = 0.0;
    real    tx_sum_win_ns    = 0.0;

    integer rx_win_sub_cnt   = 0;
    integer rx_win_pass_cnt  = 0;
    integer rx_win_fail_cnt  = 0;
    real    rx_win_start_ns  = 0.0;
    real    rx_cur_span_ns   = 0.0;
    real    rx_sum_win_ns    = 0.0;

    always @(posedge clk_200m) begin
        if (u_dut.rst_n) begin
            tx_cdc1_hdr_d1 <= u_dut.sda_encoder_inst.eff_cdc1_hdr_dv;
            if (measure_windows_en && u_dut.sda_encoder_inst.eff_cdc1_hdr_dv && !tx_cdc1_hdr_d1) begin
                if (tx_win_sub_cnt == 0) begin
                    tx_win_start_ns = $realtime;
                    tx_win_sub_cnt  <= 1;
                end else if (tx_win_sub_cnt < 25) begin
                    tx_win_sub_cnt  <= tx_win_sub_cnt + 1;
                end else begin
                    tx_cur_span_ns = $realtime - tx_win_start_ns;
                    tx_sum_win_ns  = tx_sum_win_ns + tx_cur_span_ns;
                    if (tx_cur_span_ns < tx_min_win_ns) tx_min_win_ns = tx_cur_span_ns;
                    if (tx_cur_span_ns > tx_max_win_ns) tx_max_win_ns = tx_cur_span_ns;
                    if ((tx_cur_span_ns >= 62339.9) && (tx_cur_span_ns <= 62340.1))
                        tx_win_pass_cnt <= tx_win_pass_cnt + 1;
                    else
                        tx_win_fail_cnt <= tx_win_fail_cnt + 1;
                    tx_win_start_ns = $realtime;
                    tx_win_sub_cnt  <= 1;
                end
            end

            if (measure_windows_en && u_dut.sda_decoder_inst.u_core_rx.preamble_valid) begin
                if (rx_win_sub_cnt == 0) begin
                    rx_win_start_ns = $realtime;
                    rx_win_sub_cnt  <= 1;
                end else if (rx_win_sub_cnt < 25) begin
                    rx_win_sub_cnt  <= rx_win_sub_cnt + 1;
                end else begin
                    rx_cur_span_ns = $realtime - rx_win_start_ns;
                    rx_sum_win_ns  = rx_sum_win_ns + rx_cur_span_ns;
                    if ((rx_cur_span_ns >= 62320.0) && (rx_cur_span_ns <= 62360.0))
                        rx_win_pass_cnt <= rx_win_pass_cnt + 1;
                    else
                        rx_win_fail_cnt <= rx_win_fail_cnt + 1;
                    rx_win_start_ns = $realtime;
                    rx_win_sub_cnt  <= 1;
                end
            end
        end
    end

    // =========================================================================
    // 5. WRAP-AROUND, FIFO EQUILIBRIUM, ARQ CLEAN SLOT & TIMESTAMP PIPELINE PROBES
    // =========================================================================
    wire [12:0] ing_cdc_occ       = u_dut.front_end_inst.ingress_admission.guard.source_occupancy;
    wire [31:0] ing_cdc_dropped   = u_dut.front_end_inst.ingress_admission.guard.dropped_packets;
    wire [31:0] ing_cdc_overflow  = u_dut.front_end_inst.ingress_admission.guard.overflow_words;
    wire [31:0] ing_cdc_underflow = u_dut.front_end_inst.ingress_admission.guard.underflow_count;

    wire        crc_is_data_word  = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.is_data_word;
    wire        crc_drain_active  = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.drain_active;
    wire [8:0]  crc_wr_idx        = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.wr_idx;
    wire [8:0]  crc_rd_idx        = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.rd_idx;
    wire        hdr_done_ev       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.hdr_check_done;
    wire        pld_done_ev       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.pld_check_done;
    wire        hdr_crc_ok_ev     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.hdr_crc_ok;
    wire        pld_crc_ok_ev     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.pld_crc_ok;

    wire [5:0]  egr_uncommitted_cnt   = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.uncommitted_cnt;
    wire        egr_reserve_slot_now  = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.reserve_slot_now;
    wire [4:0]  egr_ledger_alloc_ptr  = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.ledger_alloc_ptr;
    wire [4:0]  egr_ledger_commit_ptr = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.ledger_commit_ptr;
    wire [12:0] egr_wr_ptr_ext        = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.wr_ptr_ext;
    wire [12:0] egr_commit_rd_ptr_ext = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.commit_rd_ptr_ext;
    wire [12:0] reasm_buf_used        = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.buf_used;

    wire [5:0]  eg_clean_term_bin     = u_dut.back_end_inst.stream_cdc.eg_clean_term_bin;
    wire [12:0] eg_cdc_occupancy      = u_dut.back_end_inst.stream_cdc.bridge.source_occupancy;
    wire [31:0] eg_cdc_dropped        = u_dut.back_end_inst.stream_cdc.bridge.dropped_packets;
    wire [31:0] eg_cdc_overflow       = u_dut.back_end_inst.stream_cdc.bridge.overflow_words;
    wire [31:0] eg_cdc_underflow      = u_dut.back_end_inst.stream_cdc.bridge.underflow_count;

    // ARQ Clean-Channel Lifecycle Counters (clk_tx)
    integer tx_arq_alloc_cnt = 0;
    integer tx_arq_retx_cnt  = 0;
    integer tx_arq_del_cnt   = 0;
    integer tx_peer_ack_cnt  = 0;
    integer tx_peer_nak_cnt  = 0;
    integer seg_count_obs    = 0;
    integer seg_size_err_cnt = 0;

    // 1st-Half vs 2nd-Half Sustained Phase B Peak Occupancy Trackers
    reg     in_phase_b_first_half  = 1'b0;
    reg     in_phase_b_second_half = 1'b0;
    integer fifo_bound_err_cnt     = 0;

    integer p1_tx_elast = 0, p2_tx_elast = 0;
    integer p1_rx_elast = 0, p2_rx_elast = 0;
    integer p1_demux_q  = 0, p2_demux_q  = 0;
    integer p1_reasm    = 0, p2_reasm    = 0;
    integer p1_eg_cdc   = 0, p2_eg_cdc   = 0;
    integer p1_ing_cdc  = 0, p2_ing_cdc  = 0;

    always @(posedge clk_tx) begin
        if (u_dut.rst_n_tx0) begin
            if (u_dut.u_gth64b66b_tx.words_avail >= 12'd4090) fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;
            if (ing_cdc_occ > 13'd3582)                       fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;
            if (in_phase_b_first_half) begin
                if (u_dut.u_gth64b66b_tx.words_avail > p1_tx_elast) p1_tx_elast <= u_dut.u_gth64b66b_tx.words_avail;
                if (ing_cdc_occ > p1_ing_cdc)                       p1_ing_cdc  <= ing_cdc_occ;
            end
            if (in_phase_b_second_half) begin
                if (u_dut.u_gth64b66b_tx.words_avail > p2_tx_elast) p2_tx_elast <= u_dut.u_gth64b66b_tx.words_avail;
                if (ing_cdc_occ > p2_ing_cdc)                       p2_ing_cdc  <= ing_cdc_occ;
            end

            if (u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_write_req)  tx_arq_alloc_cnt <= tx_arq_alloc_cnt + 1;
            if (u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_read_req)   tx_arq_retx_cnt  <= tx_arq_retx_cnt + 1;
            if (u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_delete_req) tx_arq_del_cnt   <= tx_arq_del_cnt + 1;
            if (u_dut.sda_encoder_inst.peer_valid_pulse) begin
                if (u_dut.sda_encoder_inst.peer_ack_coherent) tx_peer_ack_cnt <= tx_peer_ack_cnt + 1;
                else                                          tx_peer_nak_cnt <= tx_peer_nak_cnt + 1;
            end

            if (u_dut.seg_axis_tvalid && u_dut.seg_axis_tready && u_dut.seg_axis_tlast) begin
                if (seg_count_obs < 32) begin
                    if (((seg_count_obs % 2 == 0) && (u_dut.seg_valid_bytes !== 14'd1900)) ||
                        ((seg_count_obs % 2 == 1) && (u_dut.seg_valid_bytes !== 14'd100)))
                        seg_size_err_cnt <= seg_size_err_cnt + 1;
                end else begin
                    if (u_dut.seg_valid_bytes !== 14'd1900)
                        seg_size_err_cnt <= seg_size_err_cnt + 1;
                end
                seg_count_obs <= seg_count_obs + 1;
            end
        end
    end

    always @(posedge clk_200m) begin
        if (u_dut.rst_n) begin
            if (u_dut.sda_decoder_inst.u_core_rx.demux_inst.q_word_cnt >= 10'd500)
                fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;
            if (in_phase_b_first_half && (u_dut.sda_decoder_inst.u_core_rx.demux_inst.q_word_cnt > p1_demux_q))
                p1_demux_q <= u_dut.sda_decoder_inst.u_core_rx.demux_inst.q_word_cnt;
            if (in_phase_b_second_half && (u_dut.sda_decoder_inst.u_core_rx.demux_inst.q_word_cnt > p2_demux_q))
                p2_demux_q <= u_dut.sda_decoder_inst.u_core_rx.demux_inst.q_word_cnt;
        end
    end

    // Wrap-around edge detectors, CRC overlap & Egress Launch Timestamps (clk_rx / clk_eth_egr)
    reg  [4:0]  prev_alloc_ptr     = 5'd0;
    reg  [4:0]  prev_commit_ptr    = 5'd0;
    reg  [12:0] prev_wr_ptr_ext    = 13'd0;
    reg  [12:0] prev_cm_rd_ptr_ext = 13'd0;
    reg  [5:0]  prev_term_bin      = 6'd0;

    integer ledger_alloc_wraps        = 0;
    integer ledger_commit_wraps       = 0;
    integer reasm_wr_addr_wraps       = 0;
    integer reasm_wr_msb_toggles      = 0;
    integer reasm_cm_addr_wraps       = 0;
    integer reasm_cm_msb_toggles      = 0;
    integer term_bin_64_wraps         = 0;

    integer crc_overlap_cycles        = 0;
    integer crc_overlap_frame_starts  = 0;
    integer crc_ownership_err         = 0;
    integer rx_hdr_pass_cnt           = 0;
    integer rx_hdr_fail_cnt           = 0;
    integer rx_pld_pass_cnt           = 0;
    integer rx_pld_fail_cnt           = 0;
    integer max_uncommitted_observed  = 0;

    reg     bridge_pkt_open           = 1'b0;
    integer bridge_pkt_launch_idx     = 0;
    integer reserve_pkt_launch_idx    = 0;
    real    pkt_reserve_ns      [0:255];
    real    pkt_bridge_first_ns [0:255];
    real    pkt_xgmii_term_ns   [0:255];

    always @(posedge clk_rx) begin
        if (u_dut.rst_n_rx0) begin
            if (u_dut.u_gth64b66b_rx.words_in_buf >= 12'd4000) fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;
            if (reasm_buf_used >= 13'd4000)                    fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;
            if (eg_cdc_occupancy > 13'd3582)                   fifo_bound_err_cnt <= fifo_bound_err_cnt + 1;

            if (in_phase_b_first_half) begin
                if (u_dut.u_gth64b66b_rx.words_in_buf > p1_rx_elast) p1_rx_elast <= u_dut.u_gth64b66b_rx.words_in_buf;
                if (reasm_buf_used > p1_reasm)                       p1_reasm    <= reasm_buf_used;
                if (eg_cdc_occupancy > p1_eg_cdc)                    p1_eg_cdc   <= eg_cdc_occupancy;
            end
            if (in_phase_b_second_half) begin
                if (u_dut.u_gth64b66b_rx.words_in_buf > p2_rx_elast) p2_rx_elast <= u_dut.u_gth64b66b_rx.words_in_buf;
                if (reasm_buf_used > p2_reasm)                       p2_reasm    <= reasm_buf_used;
                if (eg_cdc_occupancy > p2_eg_cdc)                    p2_eg_cdc   <= eg_cdc_occupancy;
            end

            // Wrap-around transition counters
            prev_alloc_ptr     <= egr_ledger_alloc_ptr;
            prev_commit_ptr    <= egr_ledger_commit_ptr;
            prev_wr_ptr_ext    <= egr_wr_ptr_ext;
            prev_cm_rd_ptr_ext <= egr_commit_rd_ptr_ext;

            if (egr_ledger_alloc_ptr < prev_alloc_ptr)             ledger_alloc_wraps   <= ledger_alloc_wraps + 1;
            if (egr_ledger_commit_ptr < prev_commit_ptr)           ledger_commit_wraps  <= ledger_commit_wraps + 1;
            if (egr_wr_ptr_ext[11:0] < prev_wr_ptr_ext[11:0])      reasm_wr_addr_wraps  <= reasm_wr_addr_wraps + 1;
            if (egr_wr_ptr_ext[12] != prev_wr_ptr_ext[12])         reasm_wr_msb_toggles <= reasm_wr_msb_toggles + 1;
            if (egr_commit_rd_ptr_ext[11:0] < prev_cm_rd_ptr_ext[11:0]) reasm_cm_addr_wraps <= reasm_cm_addr_wraps + 1;
            if (egr_commit_rd_ptr_ext[12] != prev_cm_rd_ptr_ext[12])    reasm_cm_msb_toggles<= reasm_cm_msb_toggles + 1;

            // CRC-32 concurrent capture + drain overlap
            if (crc_is_data_word && crc_drain_active) begin
                crc_overlap_cycles <= crc_overlap_cycles + 1;
                if (crc_wr_idx == 9'd0) crc_overlap_frame_starts <= crc_overlap_frame_starts + 1;
                if (!(crc_wr_idx < crc_rd_idx)) crc_ownership_err <= crc_ownership_err + 1;
            end

            if (hdr_done_ev) begin
                if (hdr_crc_ok_ev === 1'b1) rx_hdr_pass_cnt <= rx_hdr_pass_cnt + 1;
                else                        rx_hdr_fail_cnt <= rx_hdr_fail_cnt + 1;
            end
            if (pld_done_ev) begin
                if (pld_crc_ok_ev === 1'b1) rx_pld_pass_cnt <= rx_pld_pass_cnt + 1;
                else                        rx_pld_fail_cnt <= rx_pld_fail_cnt + 1;
            end

            if (egr_uncommitted_cnt > max_uncommitted_observed)
                max_uncommitted_observed <= egr_uncommitted_cnt;

            // Direct Timestamp Capture: Next Packet Reserve & First Accepted Bridge Beat
            if (egr_reserve_slot_now) begin
                if (reserve_pkt_launch_idx < 256)
                    pkt_reserve_ns[reserve_pkt_launch_idx] = $realtime;
                reserve_pkt_launch_idx <= reserve_pkt_launch_idx + 1;
            end
            if (u_dut.reassembled_eth_tvalid && u_dut.reassembled_eth_tready) begin
                if (!bridge_pkt_open) begin
                    if (bridge_pkt_launch_idx < 256)
                        pkt_bridge_first_ns[bridge_pkt_launch_idx] = $realtime;
                    bridge_pkt_open <= 1'b1;
                end
                if (u_dut.reassembled_eth_tlast) begin
                    bridge_pkt_open       <= 1'b0;
                    bridge_pkt_launch_idx <= bridge_pkt_launch_idx + 1;
                end
            end
        end
    end

    always @(posedge clk_eth_egr) begin
        if (u_dut.eth_datapath_rst_n) begin
            prev_term_bin <= eg_clean_term_bin;
            if (eg_clean_term_bin < prev_term_bin)
                term_bin_64_wraps <= term_bin_64_wraps + 1;
        end
    end

    // =========================================================================
    // 6. UNIQUE PACKET-ID & BIT-EXACT XGMII SCOREBOARD (u_dut.pc2_xgmii_txd/txc)
    // =========================================================================
    reg [31:0] scb_words_mem [0:65535];
    integer    scb_pkt_words [0:255];
    integer    scb_wr_ptr        = 0;
    integer    scb_pkt_wr_idx    = 0;
    integer    cur_gen_words     = 0;

    wire       pc1_word_accepted = pc_nic_rst_n && pc1_axis_tvalid && pc1_axis_tready;

    always @(posedge pc_nic_clk) begin
        if (pc1_word_accepted) begin
            scb_words_mem[scb_wr_ptr] <= pc1_axis_tdata;
            scb_wr_ptr                <= scb_wr_ptr + 1;
            if (pc1_axis_tlast) begin
                scb_pkt_words[scb_pkt_wr_idx] <= cur_gen_words + 1;
                scb_pkt_wr_idx                <= scb_pkt_wr_idx + 1;
                cur_gen_words                 <= 0;
            end else begin
                cur_gen_words <= cur_gen_words + 1;
            end
        end
    end

    localparam [2:0] XG_IDLE = 3'd0, XG_SFD = 3'd1, XG_DATA = 3'd2, XG_TERM = 3'd3, XG_IPG = 3'd4;
    reg [2:0]                xg_state           = XG_IDLE;
    reg [TOTAL_TEST_PKTS-1:0]pkt_seen_bitmap    = {TOTAL_TEST_PKTS{1'b0}};
    integer                  xg_rd_ptr          = 0;
    integer                  xg_pkt_idx         = 0;
    integer                  xg_word_in_pkt     = 0;
    integer                  xg_matched_words   = 0;
    integer                  xg_word_mismatches = 0;
    integer                  xg_ctrl_errors     = 0;
    integer                  pkt_id_order_err   = 0;
    integer                  pkt_dup_err        = 0;
    integer                  xg_ipg_cnt         = 0;
    integer                  xg_pkts_verified   = 0;
    real                     first_egr_start_ns = 0.0;
    real                     last_egr_term_ns   = 0.0;

    always @(posedge clk_eth_egr) begin
        if (!u_dut.eth_datapath_rst_n) begin
            xg_state <= XG_IDLE;
        end else begin
            case (xg_state)
                XG_IDLE: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_0707)) begin
                        // Valid XGMII idle
                    end else if ((pc2_xgmii_txc === 4'b0001) && (pc2_xgmii_txd === 32'h5555_55FB)) begin
                        if (xg_pkts_verified == 0) first_egr_start_ns <= $realtime;
                        xg_state <= XG_SFD;
                    end else begin
                        xg_ctrl_errors <= xg_ctrl_errors + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] Invalid IDLE word: txd=0x%08X txc=0x%X", pc2_xgmii_txd, pc2_xgmii_txc);
                    end
                end
                XG_SFD: begin
                    if ((pc2_xgmii_txc === 4'b0000) && (pc2_xgmii_txd === 32'hD555_5555)) begin
                        xg_word_in_pkt <= 0;
                        xg_state       <= XG_DATA;
                    end else begin
                        xg_ctrl_errors <= xg_ctrl_errors + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] Invalid SFD word: txd=0x%08X txc=0x%X", pc2_xgmii_txd, pc2_xgmii_txc);
                    end
                end
                XG_DATA: begin
                    if (pc2_xgmii_txc !== 4'b0000) begin
                        xg_ctrl_errors <= xg_ctrl_errors + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] Control lane high mid-payload at word %0d!", xg_word_in_pkt);
                    end
                    // Check Unique Packet ID, Strict Order & Anti-Duplication on Word 3
                    if (xg_word_in_pkt == 3) begin
                        if (pc2_xgmii_txd[31:16] !== 16'hB21D) begin
                            pkt_id_order_err <= pkt_id_order_err + 1;
                        end else begin
                            if (pc2_xgmii_txd[15:0] !== xg_pkt_idx[15:0])
                                pkt_id_order_err <= pkt_id_order_err + 1;
                            if (pc2_xgmii_txd[15:0] < TOTAL_TEST_PKTS) begin
                                if (pkt_seen_bitmap[pc2_xgmii_txd[15:0]] === 1'b1)
                                    pkt_dup_err <= pkt_dup_err + 1;
                                pkt_seen_bitmap[pc2_xgmii_txd[15:0]] <= 1'b1;
                            end else begin
                                pkt_id_order_err <= pkt_id_order_err + 1;
                            end
                        end
                    end
                    // Check Tail Segment Unique Packet ID on Word N-2
                    if ((xg_word_in_pkt + 2) == scb_pkt_words[xg_pkt_idx]) begin
                        if (pc2_xgmii_txd !== {16'hFA11, xg_pkt_idx[15:0]})
                            pkt_id_order_err <= pkt_id_order_err + 1;
                    end
                    // Bit-exact 32-bit (4-byte) check on every word
                    if (pc2_xgmii_txd === scb_words_mem[xg_rd_ptr]) begin
                        xg_matched_words <= xg_matched_words + 1;
                    end else begin
                        xg_word_mismatches <= xg_word_mismatches + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] Pkt #%0d Word #%0d mismatch! Exp=0x%08X Got=0x%08X",
                               xg_pkt_idx, xg_word_in_pkt, scb_words_mem[xg_rd_ptr], pc2_xgmii_txd);
                    end
                    xg_rd_ptr <= xg_rd_ptr + 1;
                    if ((xg_word_in_pkt + 1) == scb_pkt_words[xg_pkt_idx])
                        xg_state <= XG_TERM;
                    else
                        xg_word_in_pkt <= xg_word_in_pkt + 1;
                end
                XG_TERM: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_07FD)) begin
                        if (xg_pkt_idx < 256) pkt_xgmii_term_ns[xg_pkt_idx] = $realtime;
                        last_egr_term_ns <= $realtime;
                        xg_ipg_cnt       <= 0;
                        xg_state         <= XG_IPG;
                    end else begin
                        xg_ctrl_errors <= xg_ctrl_errors + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] Missing /T/ 0x070707FD: got txd=0x%08X txc=0x%X",
                               pc2_xgmii_txd, pc2_xgmii_txc);
                    end
                end
                XG_IPG: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_0707)) begin
                        if (xg_ipg_cnt == 2) begin
                            xg_pkts_verified <= xg_pkts_verified + 1;
                            xg_pkt_idx       <= xg_pkt_idx + 1;
                            xg_state         <= XG_IDLE;
                            if (((xg_pkts_verified + 1) % 16 == 0) || ((xg_pkts_verified + 1) == TOTAL_TEST_PKTS)) begin
                                $display(" [%0.1f ns] [PROGRESS] Verified %0d/%0d Unique Packets (%0d/%0d MAC words, Wraps: Ledger=%0d Gray64=%0d RAM=%0d).",
                                         $realtime, xg_pkts_verified + 1, TOTAL_TEST_PKTS,
                                         xg_matched_words, TOTAL_EXP_WORDS,
                                         ledger_commit_wraps, term_bin_64_wraps, reasm_cm_addr_wraps);
                            end
                        end else begin
                            xg_ipg_cnt <= xg_ipg_cnt + 1;
                        end
                    end else begin
                        xg_ctrl_errors <= xg_ctrl_errors + 1;
                        $fatal(1, "[XGMII EGRESS FATAL] IPG violation (<3 idle cycles) after Packet #%0d!", xg_pkt_idx + 1);
                    end
                end
                default: xg_state <= XG_IDLE;
            endcase
        end
    end

    // =========================================================================
    // 7. SUSTAINED STIMULUS SEQUENCER & 8-CRITERION FINAL REPORT
    // =========================================================================
    integer b_idx, p_in_b, cur_pkt_id, k_ts, pkt_missing_cnt;
    integer ts_reserve_before_term_cnt = 0;
    integer ts_bridge_before_term_cnt  = 0;
    real    max_bridge_lead_ns         = 0.0;
    real    cur_lead_ns;
    real    tx_cum_avg_us, tx_cum_mbps;
    real    opt_cum_avg_us, opt_cum_mbps;
    real    rx_cum_avg_us, rx_cum_mbps;
    real    verified_mac_rate_mbps;

    reg aspect_format_ok, aspect_param_ok, aspect_throughput_ok, aspect_overlap_ok;
    reg aspect_wrap_ok, aspect_fifo_ok, aspect_arq_clean_ok, aspect_scb_ok;

    initial begin
        #2_000_000; // 2.0 ms watchdog (~880 us expected runtime)
        $fatal(1, "[WATCHDOG FATAL] Sustained TP Rev 1.3 timed out at 2.0 ms! (segs=%0d/%0d, pkts=%0d/%0d)",
               seg_count_obs, TOTAL_EXP_SEGS, xg_pkts_verified, TOTAL_TEST_PKTS);
    end

    initial begin
        $display("\n================================================================================");
        $display(" STARTING tb_SDAOISL_batch2_sustained_tp (REV 1.3 - 132 UNIQUE PKTS & WRAP PROOF)");
        $display(" -> Production Manifest : SIM_MODE=0 | LOOPBACK_DIRECT=0 | SIM_SCALE=0 | Holdoff=255x16 | MaxRetx=5");
        $display(" -> Sim Speedup Note    : ETH_SIM_SPEEDUP=1 enabled for TB PHY bring-up only (HW Synthesis default=0)");
        $display(" -> Workload            : %0d x 2,000B Jumbo + %0d x 1,900B Burst = %0d Pkts (%0d MAC Words)",
                 PHASE_A_PKTS, PHASE_B_PKTS, TOTAL_TEST_PKTS, TOTAL_EXP_WORDS);
        $display("================================================================================\n");

        wait(dut_eth_steady_locked && pc_eth_steady_locked &&
             (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1));
        measure_windows_en = 1'b1;
        repeat (100) @(posedge pc_nic_clk);
        $display(" [%0.1f ns] [READY] SFP1 10GBASE-R Steady & SFP2 SDA OISL Locked! Starting Phase A (16 x 2,000B)...", $realtime);

        cur_pkt_id = 0;

        // Phase A: 8 bursts x (2 x 2,000B Jumbo = 4 FSO segments of 1,900B/100B)
        for (b_idx = 0; b_idx < 8; b_idx = b_idx + 1) begin
            wait((ing_cdc_occ <= 13'd1200) && ((seg_count_obs - tx_peer_ack_cnt) <= 4));
            @(posedge pc_nic_clk);
            for (p_in_b = 0; p_in_b < 2; p_in_b = p_in_b + 1) begin
                send_pc1_packet(cur_pkt_id[15:0], 16'd500);
                cur_pkt_id = cur_pkt_id + 1;
            end
        end

        wait(xg_pkts_verified == PHASE_A_PKTS);
        repeat (200) @(posedge pc_nic_clk);
        $display(" [%0.1f ns] [PHASE A DONE] 16 x 2,000B (32 segments: 1900/100) Verified! Starting Sustained Phase B (116 x 1,900B)...", $realtime);

        // Phase B: 29 bursts x (4 x 1,900B back-to-back pipelined frames = 116 packets)
        for (b_idx = 0; b_idx < 29; b_idx = b_idx + 1) begin
            in_phase_b_first_half  = (b_idx < 14);
            in_phase_b_second_half = (b_idx >= 15);
            wait((ing_cdc_occ <= 13'd1000) && ((seg_count_obs - tx_peer_ack_cnt) <= 2));
            @(posedge pc_nic_clk);
            for (p_in_b = 0; p_in_b < 4; p_in_b = p_in_b + 1) begin
                send_pc1_packet(cur_pkt_id[15:0], 16'd475);
                cur_pkt_id = cur_pkt_id + 1;
            end
        end

        // Wait for all 132 packets at XGMII egress, all 148 Peer ACKs & RAM deletes, and quiescent queues
        wait((xg_pkts_verified == TOTAL_TEST_PKTS) &&
             (tx_peer_ack_cnt == TOTAL_EXP_SEGS) &&
             (tx_arq_del_cnt == TOTAL_EXP_SEGS) &&
             (egr_uncommitted_cnt == 6'd0));
        in_phase_b_first_half  = 1'b0;
        in_phase_b_second_half = 1'b0;
        measure_windows_en     = 1'b0;
        repeat (300) @(posedge clk_rx);

        // Evaluate Missing Unique Packet IDs & Real Timestamp Pipelining Proof
        pkt_missing_cnt = 0;
        for (k_ts = 0; k_ts < TOTAL_TEST_PKTS; k_ts = k_ts + 1) begin
            if (pkt_seen_bitmap[k_ts] !== 1'b1)
                pkt_missing_cnt = pkt_missing_cnt + 1;
            if (k_ts > 0) begin
                if (pkt_reserve_ns[k_ts] < pkt_xgmii_term_ns[k_ts - 1])
                    ts_reserve_before_term_cnt = ts_reserve_before_term_cnt + 1;
                if (pkt_bridge_first_ns[k_ts] < pkt_xgmii_term_ns[k_ts - 1]) begin
                    ts_bridge_before_term_cnt = ts_bridge_before_term_cnt + 1;
                    cur_lead_ns = pkt_xgmii_term_ns[k_ts - 1] - pkt_bridge_first_ns[k_ts];
                    if (cur_lead_ns > max_bridge_lead_ns) max_bridge_lead_ns = cur_lead_ns;
                end
            end
        end

        tx_cum_avg_us  = ((tx_sum_win_ns  / (tx_win_pass_cnt  * 25.0)) / 1000.0);
        tx_cum_mbps    = (1908.0 * 8.0) / tx_cum_avg_us;
        opt_cum_avg_us = ((opt_sum_win_ns / (opt_win_pass_cnt * 25.0)) / 1000.0);
        opt_cum_mbps   = (1908.0 * 8.0) / opt_cum_avg_us;
        rx_cum_avg_us  = ((rx_sum_win_ns  / (rx_win_pass_cnt  * 25.0)) / 1000.0);
        rx_cum_mbps    = (1908.0 * 8.0) / rx_cum_avg_us;

        verified_mac_rate_mbps = ((TOTAL_EXP_WORDS * 32.0) / ((last_egr_term_ns - first_egr_start_ns) / 1000.0));

        aspect_format_ok     = (ext_verified_sof_frames >= 300) && (ext_sof_continuity_err == 0) &&
                               (ext_invalid_sync_hdr_err == 0) && (seg_count_obs == TOTAL_EXP_SEGS) && (seg_size_err_cnt == 0);

        aspect_param_ok      = (u_dut.SIM_MODE == 0) && (u_dut.LOOPBACK_ARQ_DIRECT == 0) &&
                               (u_dut.ARQ_SIM_SCALE_ENABLE == 0) &&
                               (u_dut.ARQ_HOLDOFF_CFG == 8'd255) && (u_dut.ARQ_HOLDOFF_MULT == 16) &&
                               (u_dut.ARQ_MAX_RETX == 3'd5) &&
                               (u_dut.back_end_inst.stream_cdc.bridge.END_ON_VALID_GAP == 1) &&
                               (u_dut.back_end_inst.stream_cdc.bridge.USE_S_READY_HANDSHAKE == 1);

        aspect_throughput_ok = (tx_win_pass_cnt >= 10)  && (tx_win_fail_cnt == 0) &&
                               (opt_win_pass_cnt >= 10) && (opt_win_fail_cnt == 0) &&
                               (rx_win_pass_cnt >= 10)  && (rx_win_fail_cnt == 0) &&
                               (opt_cum_avg_us >= 2.49345 && opt_cum_avg_us <= 2.49375);

        aspect_overlap_ok    = (crc_overlap_frame_starts >= 250) && (crc_ownership_err == 0) &&
                               (max_uncommitted_observed >= 2) &&
                               (ts_reserve_before_term_cnt >= 50) && (ts_bridge_before_term_cnt >= 50);

        aspect_wrap_ok       = (ledger_alloc_wraps >= 4) && (ledger_commit_wraps >= 4) &&
                               (term_bin_64_wraps >= 2) &&
                               (reasm_wr_addr_wraps >= 15) && (reasm_wr_msb_toggles >= 15) &&
                               (reasm_cm_addr_wraps >= 15) && (reasm_cm_msb_toggles >= 15);

        aspect_fifo_ok       = (fifo_bound_err_cnt == 0) &&
                               (ing_cdc_dropped == 32'd0) && (ing_cdc_overflow == 32'd0) && (ing_cdc_underflow == 32'd0) &&
                               (eg_cdc_dropped == 32'd0)  && (eg_cdc_overflow == 32'd0)  && (eg_cdc_underflow == 32'd0) &&
                               (p2_tx_elast <= (p1_tx_elast + 16)) && (p2_rx_elast <= (p1_rx_elast + 8)) &&
                               (p2_demux_q  <= (p1_demux_q  + 16)) && (p2_reasm    <= (p1_reasm    + 64)) &&
                               (p2_eg_cdc   <= (p1_eg_cdc   + 64)) &&
                               (ing_cdc_occ == 13'd0) && (reasm_buf_used == 13'd0) && (eg_cdc_occupancy == 13'd0);

        aspect_arq_clean_ok  = (rx_hdr_fail_cnt == 0) && (rx_pld_fail_cnt == 0) &&
                               (tx_arq_alloc_cnt == TOTAL_EXP_SEGS) && (tx_peer_ack_cnt == TOTAL_EXP_SEGS) &&
                               (tx_arq_del_cnt == TOTAL_EXP_SEGS)   && (tx_arq_retx_cnt == 0) &&
                               (tx_peer_nak_cnt == 0) &&
                               (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.slot_busy_bitmap == 16'd0) &&
                               (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.del_q_cnt == 5'd0);

        aspect_scb_ok        = (xg_pkts_verified == TOTAL_TEST_PKTS) && (xg_matched_words == TOTAL_EXP_WORDS) &&
                               (pkt_missing_cnt == 0) && (pkt_dup_err == 0) && (pkt_id_order_err == 0) &&
                               (xg_word_mismatches == 0) && (xg_ctrl_errors == 0);

        $display("\n================================================================================");
        $display(" BATCH 2 SUSTAINED THROUGHPUT, MULTI-WINDOW & WRAP-AROUND REPORT (REV 1.3)");
        $display("================================================================================");
        $display(" 1. [OPTICAL & SEGMENTS]  PASS=%0b | 3117B SOF Frames=%0d (SOF_Err=%0d, SyncHdrErr=%0d) | Segments=%0d/%0d (32x1900/100 + 116x1900, Err=%0d)",
                 aspect_format_ok, ext_verified_sof_frames, ext_sof_continuity_err, ext_invalid_sync_hdr_err, seg_count_obs, TOTAL_EXP_SEGS, seg_size_err_cnt);
        $display(" 2. [PARAMETER MANIFEST]  PASS=%0b | SIM_MODE=%0d | LOOPBACK_DIRECT=%0d | ARQ_SIM_SCALE=%0d | Holdoff=%0dx%0d | MaxRetx=%0d | GAP=%0d | S_READY=%0d (Sim ETH_SIM_SPEEDUP=1)",
                 aspect_param_ok, u_dut.SIM_MODE, u_dut.LOOPBACK_ARQ_DIRECT, u_dut.ARQ_SIM_SCALE_ENABLE,
                 u_dut.ARQ_HOLDOFF_CFG, u_dut.ARQ_HOLDOFF_MULT, u_dut.ARQ_MAX_RETX,
                 u_dut.back_end_inst.stream_cdc.bridge.END_ON_VALID_GAP,
                 u_dut.back_end_inst.stream_cdc.bridge.USE_S_READY_HANDSHAKE);
        $display(" 3. [MULTI-WIN CADENCE]   PASS=%0b | Consecutive 25-Frm Wins: TX_200M=%0d (Fail=%0d, [%0.1f..%0.1f] ns, %0.3f Mbps) | Opt_RX=%0d (Fail=%0d, CumAvg=%0.6f us, %0.3f Mbps) | RX_200M=%0d (Fail=%0d, %0.3f Mbps)",
                 aspect_throughput_ok, tx_win_pass_cnt, tx_win_fail_cnt, tx_min_win_ns, tx_max_win_ns, tx_cum_mbps,
                 opt_win_pass_cnt, opt_win_fail_cnt, opt_cum_avg_us, opt_cum_mbps, rx_win_pass_cnt, rx_win_fail_cnt, rx_cum_mbps);
        $display("    -> Distinct Rates     : FSO Payload Cap=6,121.270 Mbps (1,908B/frm) | Ideal 1,900B Seg Cap=6,095.605 Mbps | Verified MAC-byte rate over observation window=%0.3f Mbps",
                 verified_mac_rate_mbps);
        $display(" 4. [CRC & PIPELINE TS]   PASS=%0b | CRC Overlap=%0d frms (%0d cyc, OwnErr=%0d) | LaunchBeforePrev/T/: Reserve=%0d pairs, BridgeFirstBeat=%0d pairs (MaxLead=%0.1f ns, MaxUncom=%0d/32)",
                 aspect_overlap_ok, crc_overlap_frame_starts, crc_overlap_cycles, crc_ownership_err,
                 ts_reserve_before_term_cnt, ts_bridge_before_term_cnt, max_bridge_lead_ns, max_uncommitted_observed);
        $display(" 5. [WRAP-AROUND PROOF]   PASS=%0b | Ledger32(Alloc=%0d, Commit=%0d wraps) | Gray64(/T/=%0d wraps) | RAM4096(Wr=%0d/MSB=%0d, CommitRd=%0d/MSB=%0d wraps)",
                 aspect_wrap_ok, ledger_alloc_wraps, ledger_commit_wraps, term_bin_64_wraps,
                 reasm_wr_addr_wraps, reasm_wr_msb_toggles, reasm_cm_addr_wraps, reasm_cm_msb_toggles);
        $display(" 6. [FIFO EQUILIBRIUM]    PASS=%0b | 1stHalf->2ndHalf Peaks: TX_Elast=%0d->%0d | RX_Elast=%0d->%0d | DemuxQ=%0d->%0d | Reasm=%0d->%0d | EgrCDC=%0d->%0d | EndOcc=0 | Drop/Ovfl/Udfl=0 (BoundErr=%0d)",
                 aspect_fifo_ok, p1_tx_elast, p2_tx_elast, p1_rx_elast, p2_rx_elast,
                 p1_demux_q, p2_demux_q, p1_reasm, p2_reasm, p1_eg_cdc, p2_eg_cdc, fifo_bound_err_cnt);
        $display(" 7. [CLEAN ARQ SLOT ACK]  PASS=%0b | Alloc=%0d/%0d | PeerHdrACK=%0d/%0d | RAM_Del=%0d/%0d | CleanChRetx=%0d NAK=%0d | EndBusyBitmap=0x%04X (Fault/Timeout ARQ covered in Recovery TB)",
                 aspect_arq_clean_ok, tx_arq_alloc_cnt, TOTAL_EXP_SEGS, tx_peer_ack_cnt, TOTAL_EXP_SEGS,
                 tx_arq_del_cnt, TOTAL_EXP_SEGS, tx_arq_retx_cnt, tx_peer_nak_cnt,
                 u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.slot_busy_bitmap);
        $display(" 8. [UNIQUE PKT XGMII]    PASS=%0b | Boundary=u_dut.pc2_xgmii_txd/txc (pre-PC2 NIC) | UniquePkts=%0d/%0d (Missing=%0d, Dup=%0d, OrderErr=%0d) | Words=%0d/%0d (%0dB MAC, Err=%0d)",
                 aspect_scb_ok, xg_pkts_verified, TOTAL_TEST_PKTS, pkt_missing_cnt, pkt_dup_err,
                 pkt_id_order_err, xg_matched_words, TOTAL_EXP_WORDS, TOTAL_EXP_WORDS * 4, xg_word_mismatches + xg_ctrl_errors);

        if (aspect_format_ok && aspect_param_ok && aspect_throughput_ok && aspect_overlap_ok &&
            aspect_wrap_ok && aspect_fifo_ok && aspect_arq_clean_ok && aspect_scb_ok) begin
            $display("--------------------------------------------------------------------------------");
            $display(" FINAL VERDICT: [PASS] BATCH 2 SUSTAINED THROUGHPUT REV 1.3 (132 UNIQUE PKTS, MULTI-WIN CADENCE, FULL WRAP-AROUND & EQUILIBRIUM) VERIFIED!");
        end else begin
            $fatal(1, "FINAL VERDICT: [FAIL] Batch 2 sustained throughput Rev 1.3 verification failed!");
        end
        $display("================================================================================\n");
        $finish;
    end

endmodule