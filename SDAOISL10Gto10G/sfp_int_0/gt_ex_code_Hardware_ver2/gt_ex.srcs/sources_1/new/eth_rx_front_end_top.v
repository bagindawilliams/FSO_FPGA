`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Discard bad packets at the hardware guard or roll back direct simulation ingress.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : eth_rx_front_end_top
Description  : Top-Level 10G Ethernet Receive Front-End (Ingress from PC 1).
               Integrates the 10G Ethernet PCS/PMA RX IP Core, 32-bit XGMII 
               Parser, Ethernet Preamble & SFD Remover, and Fixed 1900-Byte 
               FSO Payload Packaging & Segmentation unit.

               Module Function & Parameter Basis:
               - RUN_MODE != 0 (Simulation / Direct XGMII Mode): Bypasses the
                 physical 10GBASE-R PCS/PMA transceiver IP and CDC bridges so
                 frozen unit/top-level testbenches drive 32-bit XGMII directly
                 in the synchronous 'clk' domain with zero cycle overhead.
               - RUN_MODE == 0 (Hardware / Shared-QPLL0 SFP1 Duplex Mode):
                 Instantiates the unified duplex 'Eth_10G_PCS_PMA_RX_TX' core
                 at GTHE3_CHANNEL_X1Y10 (SFP1, RefClk1 = 156.25 MHz at T6/T5)
                 with Shared Logic in Core (GTHE3_COMMON_X1Y2 owner, QPLL0
                 FBDIV = 66, REFCLK_DIV = 1). Simultaneously handles SFP1 RX
                 ingress from the host NIC and SFP1 TX egress driven by
                 'backend_xgmii_txd/txc' from 'eth_tx_back_end_top', while
                 exporting the 312.5 MHz Ethernet datapath clock, synchronized
                 datapath reset, PHY readiness status, and shared QPLL0 clocks.

               Revision Notes:
               1. Preserved all original architecture descriptions.
               2. Wrapped eth_10g_pcs_pma_rx_0 inside a generate block 
                  controlled by RUN_MODE (1 = Simulation / XGMII Direct Input, 
                  0 = Hardware SFP+ Mode).
               3. Matched exact port connections on u_rx_parser 
                  (xgmii_rx_parser) and physical_mac_rx_inst 
                  (eth_10g_pcs_pma_rx_0 with DRP loopback and 
                  configuration_vector) so both SIM_MODE=1 and SIM_MODE=0 
                  synthesize cleanly without [Synth 8-11365].
               4. [Rev 2.2 - 2026-10-28 14:55 KST]: Exported 'seg_valid_bytes'
                  output port to propagate exact ingress packet/segment 
                  byte length metadata to sda_encoder.
               5. [Rev 2.5 - 2026-10-29 16:42 KST - Audit Fix R12]: Connected 
                  3-bit valid byte count ('parsed_tkeep_bytes' and 
                  'clean_mac_tkeep_bytes') from u_rx_parser -> u_preamble_remover 
                  -> u_segmenter for byte-accurate non-multiple-of-4 packets.
               6. [Rev 2.8 - 2026-10-30 11:30 KST - Audit Fix A18]: Standardized 
                  'seg_valid_bytes' output port width to 14 bits ([13:0]) to 
                  match packaging_and_segmentation.v and downstream modules 
                  with zero width-mismatch warnings.
               7. [Rev 3.0 - 2026-11-04 11:30 KST - Clean 1-File-Per-Module Separation]:
                  Extracted 'eth_rx_segment_cdc' into its own standalone source 
                  file (eth_rx_segment_cdc.v) and bound 'guard' (eth_packet_cdc) 
                  with fixed OUTPUT_PACKET_GAP_CYCLES = 0 inside the hardware 
                  branch (RUN_MODE == 0).
               8. [Rev 3.1 - 2026-11-10 KST - Batch 1B.3 Unified Duplex SFP1 PHY & Shared QPLL0 Export]:
                  Replaced single-direction 'eth_10g_pcs_pma_rx_0' in RUN_MODE == 0
                  with the unified duplex 'Eth_10G_PCS_PMA_RX_TX' core (X1Y10,
                  MGTREFCLK1, QPLL0 owner), routed 'backend_xgmii_txd/txc' to the
                  core XGMII TX port for SFP1 transmission, qualified and 2-FF
                  synchronized 'eth_datapath_rst_n' with 'rst_n', '!areset_datapathclk_out',
                  and 'txuserrdy_out' in the 312.5 MHz 'txusrclk2_out' domain, and
                  exported 'txp/txn', 'eth_datapath_clk/rst_n', 'shared_qpll0_*',
                  'eth_core_status', 'eth_resetdone', and 'eth_txuserrdy'.
               9. [Rev S2.2 - 2026-11-14 KST - Candidate C Reset-Done Telemetry]:
                  Capture the PCS/PMA resetdone_out combination on coreclk_out
                  before exporting it to the 100 MHz supervisor synchronizer.
                  This adds one core-clock telemetry cycle and leaves the PHY,
                  datapath reset, ingress handshake, ports, and parameters unchanged.
                  Core-clock provenance is checked against the supplied synthesized
                  report; generated-IP simulation and CDC recognition remain pending.
               10. [Rev D.1 - 2026-11-14 KST - Local Ingress Reset Distribution]:
                  Keep the reviewed two-stage Ethernet reset synchronizer and its
                  exported reset unchanged. Add one same-clock distribution stage
                  for the parser, admission guard, preamble remover, and segmenter.
                  All four local stages release together one datapath clock later
                  in hardware; asynchronous assertion and RUN_MODE != 0 behaviour
                  are retained. MAX_FANOUT applies only to this local distribution
                  register. Upstream and downstream recovery checks remain timed;
                  physical improvement requires a new Vivado implementation.
===========================================================================
*/

module eth_rx_front_end_top #(
    parameter RUN_MODE = 1 // 1 = Simulation / XGMII Direct Mode, 0 = Hardware SFP+ Mode
)(
    input  wire        clk,                 // Downstream FSO TX Clock (tx0_clk) / Direct Sim Clock
    input  wire        rst_n,               // Active-low system reset

    // Direct XGMII Input (Used when RUN_MODE != 0)
    input  wire [31:0] xgmii_rxd,
    input  wire [3:0]  xgmii_rxc,

    // Egress XGMII TX Stream from eth_tx_back_end_top (Used when RUN_MODE == 0)
    input  wire [31:0] backend_xgmii_txd,
    input  wire [3:0]  backend_xgmii_txc,

    // Segmented 1900-Byte FSO Payload Stream & 14-Bit Length Metadata Output to sda_encoder
    output wire [31:0] fso_data_out,
    output wire        fso_valid,
    output wire        fso_last,
    input  wire        fso_ready,
    output wire [13:0] seg_valid_bytes,

    // Physical SFP1 & Clocking Ports for Unified 10G PCS/PMA RX/TX IP Core (X1Y10)
    input  wire        refclk_p,
    input  wire        refclk_n,
    input  wire        reset,
    input  wire        dclk,
    input  wire        sfp_signal_detect,   // Active-high optical signal detect (~sfp1_loss)
    input  wire        sim_speedup_control, // 1'b0 in hardware synthesis; optional 1'b1 in HW-mode sim
    input  wire        rxp,
    input  wire        rxn,
    output wire        txp,
    output wire        txn,
    output wire        phy_tx_disable,

    // Exported 312.5 MHz Ethernet Datapath Clock & Synchronized Active-Low Reset (to Back-End)
    output wire        eth_datapath_clk,
    output wire        eth_datapath_rst_n,

    // Exported Shared QPLL0 Signals (GTHE3_COMMON_X1Y2 Owner -> fso_gth_core_wrapper)
    output wire        shared_qpll0_clk,
    output wire        shared_qpll0_refclk,
    output wire        shared_qpll0_lock,

    // Exported 10G PCS/PMA Link & Reset Status Telemetry
    output wire [7:0]  eth_core_status,     // Bit [0] = 10GBASE-R PCS RX Block Lock
    output wire        eth_resetdone,       // Core TX & RX resetdone indicator
    output wire        eth_txuserrdy        // TX user clock & QPLL0 ready indicator
);

    wire phy_clk;
    wire phy_reset;
    wire phy_txuserrdy;
    wire datapath_clk;
    wire datapath_rst_n;

    generate
        if (RUN_MODE == 0) begin : native_clock
            // Qualify Ethernet datapath reset with system MMCM lock (rst_n),
            // core datapath reset release (!phy_reset), and QPLL0-backed TX user
            // readiness (phy_txuserrdy), with asynchronous assertion and 2-FF
            // synchronous deassertion in the 312.5 MHz phy_clk domain.
            wire eth_dp_raw_ok = rst_n & (~phy_reset) & phy_txuserrdy;
            (* ASYNC_REG = "TRUE" *) reg [1:0] eth_dp_rst_sync_r = 2'b00;

            always @(posedge phy_clk or negedge eth_dp_raw_ok) begin
                if (!eth_dp_raw_ok) eth_dp_rst_sync_r <= 2'b00;
                else                eth_dp_rst_sync_r <= {eth_dp_rst_sync_r[0], 1'b1};
            end

            assign datapath_clk   = phy_clk;
            assign datapath_rst_n = eth_dp_rst_sync_r[1];
        end else begin : simulation_clock
            assign datapath_clk   = clk;
            assign datapath_rst_n = rst_n;
        end
    endgenerate

    assign eth_datapath_clk   = datapath_clk;
    assign eth_datapath_rst_n = datapath_rst_n;
    assign eth_txuserrdy      = phy_txuserrdy;

    // [Rev D.1] Keep the local ingress producer/consumer pipeline in one reset
    // epoch. Delaying only the segmenter would allow an upstream handshake one
    // cycle before the segmenter can accept it. The exported PHY reset and the
    // cross-domain bridge reset inputs retain their existing source and timing.
    wire ingress_rst_n;
    generate
        if (RUN_MODE == 0) begin : gen_hw_ingress_reset_distribution
            (* MAX_FANOUT = 128 *) reg ingress_rst_n_reg = 1'b0;
            always @(posedge datapath_clk or negedge datapath_rst_n) begin
                if (!datapath_rst_n) ingress_rst_n_reg <= 1'b0;
                else                ingress_rst_n_reg <= 1'b1;
            end
            assign ingress_rst_n = ingress_rst_n_reg;
        end else begin : gen_sim_ingress_reset_distribution
            assign ingress_rst_n = datapath_rst_n;
        end
    endgenerate

    wire [31:0] active_xgmii_rxd;
    wire [3:0]  active_xgmii_rxc;

    generate
        if (RUN_MODE == 0) begin : gen_hw_eth_phy_rx
            wire [31:0] phy_xgmii_rxd;
            wire [3:0]  phy_xgmii_rxc;
            // [Rev S2.2] resetdone_out originates in the PCS/PMA core-clock
            // domain. Export a registered telemetry level, not its output gate.
            // The functional datapath reset remains independent of this monitor.
            wire        phy_coreclk;
            wire        phy_core_reset;
            wire        phy_resetdone_raw;
            reg         eth_resetdone_core_r = 1'b0;
            always @(posedge phy_coreclk) begin
                if (phy_core_reset) eth_resetdone_core_r <= 1'b0;
                else                eth_resetdone_core_r <= phy_resetdone_raw;
            end
            assign eth_resetdone = eth_resetdone_core_r;

            wire        drp_gnt_w;
            wire        drp_den_w;
            wire        drp_dwe_w;
            wire [15:0] drp_daddr_w;
            wire [15:0] drp_di_w;
            wire        drp_drdy_w;
            wire [15:0] drp_drpdo_w;

            Eth_10G_PCS_PMA_RX_TX physical_mac_rx_tx_inst (
                .dclk                   (dclk),
                .rxrecclk_out           (),
                .refclk_p               (refclk_p),
                .refclk_n               (refclk_n),
                .sim_speedup_control    (sim_speedup_control),
                .coreclk_out            (phy_coreclk),
                .qpll0outclk_out        (shared_qpll0_clk),
                .qpll0outrefclk_out     (shared_qpll0_refclk),
                .qpll0lock_out          (shared_qpll0_lock),
                .txusrclk_out           (),
                .txusrclk2_out          (phy_clk),
                .areset_datapathclk_out (phy_reset),
                .areset_coreclk_out     (phy_core_reset),
                .gttxreset_out          (),
                .gtrxreset_out          (),
                .txuserrdy_out          (phy_txuserrdy),
                .reset_counter_done_out (),
                .reset                  (reset),
                .xgmii_txd              (backend_xgmii_txd),
                .xgmii_txc              (backend_xgmii_txc),
                .xgmii_rxd              (phy_xgmii_rxd),
                .xgmii_rxc              (phy_xgmii_rxc),
                .txp                    (txp),
                .txn                    (txn),
                .rxp                    (rxp),
                .rxn                    (rxn),
                // MDIO is enabled in the generated XCI. No management transactions:
                // MDC idle low, pulled-up MDIO, PHY address zero; reset defaults apply.
                .mdc                    (1'b0),
                .mdio_in                (1'b1),
                .mdio_out               (),
                .mdio_tri               (),
                .prtad                  (5'd0),
                .core_status            (eth_core_status),
                .resetdone_out          (phy_resetdone_raw),
                .signal_detect          (sfp_signal_detect),
                .tx_fault               (1'b0),
                .drp_req                (drp_gnt_w),
                .drp_gnt                (drp_gnt_w),
                .core_to_gt_drpen       (drp_den_w),
                .core_to_gt_drpwe       (drp_dwe_w),
                .core_to_gt_drpaddr     (drp_daddr_w),
                .core_to_gt_drpdi       (drp_di_w),
                .gt_drprdy              (drp_drdy_w),
                .gt_drpdo               (drp_drpdo_w),
                .gt_drpen               (drp_den_w),
                .gt_drpwe               (drp_dwe_w),
                .gt_drpaddr             (drp_daddr_w),
                .gt_drpdi               (drp_di_w),
                .core_to_gt_drprdy      (drp_drdy_w),
                .core_to_gt_drpdo       (drp_drpdo_w),
                .pma_pmd_type           (3'b101),
                .tx_disable             (phy_tx_disable)
            );

            // 2026-11-21: clock the complete PCS RX beat before the parser.
            // Control and four data lanes travel together, including /S/ and /T/.
            reg [31:0] pcs_data_q;
            reg [3:0] pcs_control_q;
            always @(posedge datapath_clk or negedge ingress_rst_n) begin
                if (!ingress_rst_n) begin
                    pcs_data_q    <= 32'h07070707;
                    pcs_control_q <= 4'hf;
                end else begin
                    pcs_data_q    <= phy_xgmii_rxd;
                    pcs_control_q <= phy_xgmii_rxc;
                end
            end
            assign active_xgmii_rxd = pcs_data_q;
            assign active_xgmii_rxc = pcs_control_q;
        end else begin : gen_sim_eth_phy_rx_bypass
            assign phy_clk             = 1'b0;
            assign phy_reset           = 1'b0;
            assign phy_txuserrdy       = 1'b0;
            assign txp                 = 1'b0;
            assign txn                 = 1'b1;
            assign phy_tx_disable      = 1'b0;
            assign shared_qpll0_clk    = 1'b0;
            assign shared_qpll0_refclk = 1'b0;
            assign shared_qpll0_lock   = 1'b0;
            assign eth_core_status     = 8'd0;
            assign eth_resetdone       = 1'b0;
            assign active_xgmii_rxd    = xgmii_rxd;
            assign active_xgmii_rxc    = xgmii_rxc;
        end
    endgenerate

    wire [31:0] segment_data;
    wire        segment_valid, segment_last, segment_ready;
    wire [13:0] segment_bytes;

    generate
        if (RUN_MODE == 0) begin : stream_cdc
            // Synchronize downstream FSO TX domain reset to 'clk' (tx0_clk) so
            // read-side pointer reset release is clean in the destination domain.
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_clk_rst_sync_r = 2'b00;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) m_clk_rst_sync_r <= 2'b00;
                else        m_clk_rst_sync_r <= {m_clk_rst_sync_r[0], 1'b1};
            end
            wire m_clk_rst_n = m_clk_rst_sync_r[1];

            eth_rx_segment_cdc bridge (
                .s_clk   (datapath_clk),
                .m_clk   (clk),
                .rst_n   (datapath_rst_n & m_clk_rst_n),
                .s_data  (segment_data),
                .s_valid (segment_valid),
                .s_last  (segment_last),
                .s_bytes (segment_bytes),
                .s_ready (segment_ready),
                .m_data  (fso_data_out),
                .m_valid (fso_valid),
                .m_last  (fso_last),
                .m_bytes (seg_valid_bytes),
                .m_ready (fso_ready)
            );
        end else begin : stream_direct
            assign fso_data_out    = segment_data;
            assign fso_valid       = segment_valid;
            assign fso_last        = segment_last;
            assign seg_valid_bytes = segment_bytes;
            assign segment_ready   = fso_ready;
        end
    endgenerate

    // Stage 1: 32-bit XGMII Receive Frame Delimiter Parser (/S/ 0xFB & /T/ 0xFD)
    wire [31:0] parsed_tdata;
    wire        parsed_tvalid;
    wire        parsed_tlast, parsed_bad;
    wire        parsed_tready;
    wire [2:0]  parsed_tkeep_bytes;

    xgmii_rx_parser u_rx_parser (
        .clk                (datapath_clk),
        .rst_n              (ingress_rst_n),
        .xgmii_rxd          (active_xgmii_rxd),
        .xgmii_rxc          (active_xgmii_rxc),
        .m_axis_tdata       (parsed_tdata),
        .m_axis_tvalid      (parsed_tvalid),
        .m_axis_tlast       (parsed_tlast),
        .m_axis_tuser_bad   (parsed_bad),
        .m_axis_tkeep_bytes (parsed_tkeep_bytes)
    );

    wire [31:0] guarded_data;
    wire        guarded_valid, guarded_last, guarded_bad;
    wire [2:0]  guarded_keep;

    generate
        if (RUN_MODE == 0) begin : ingress_admission
            wire [31:0] dropped_packets, overflow_words, underflow_count;
            eth_packet_cdc #(
                .DATA_WIDTH               (35),
                .USE_S_BAD                (1),
                .END_ON_VALID_GAP         (0),
                .OUTPUT_PACKET_GAP_CYCLES (0)
            ) guard (
                .s_clk            (datapath_clk),
                .s_rst_n          (ingress_rst_n),
                .m_clk            (datapath_clk),
                .m_rst_n          (ingress_rst_n),
                .s_data           ({parsed_tkeep_bytes, parsed_tdata}),
                .s_valid          (parsed_tvalid),
                .s_last           (parsed_tlast),
                .s_bad            (parsed_bad),
                .m_data           ({guarded_keep, guarded_data}),
                .m_valid          (guarded_valid),
                .m_last           (guarded_last),
                .m_ready          (parsed_tready),
                .dropped_packets  (dropped_packets),
                .overflow_words   (overflow_words),
                .underflow_count  (underflow_count),
                .source_occupancy ()
            );
            assign guarded_bad = 1'b0;
        end else begin : ingress_direct
            assign guarded_data  = parsed_tdata;
            assign guarded_valid = parsed_tvalid;
            assign guarded_last  = parsed_tlast;
            assign guarded_bad   = parsed_bad;
            assign guarded_keep  = parsed_tkeep_bytes;
        end
    endgenerate

    // Stage 2: 8-Byte Ethernet Preamble & SFD (0x55..0xD5) Remover
    wire [31:0] clean_mac_tdata;
    wire        clean_mac_tvalid;
    wire        clean_mac_tlast, clean_mac_bad;
    wire        clean_mac_tready;
    wire [2:0]  clean_mac_tkeep_bytes;

    eth_preamble_remover u_preamble_remover (
        .clk                (datapath_clk),
        .rst_n              (ingress_rst_n),
        .s_axis_tdata       (guarded_data),
        .s_axis_tvalid      (guarded_valid),
        .s_axis_tlast       (guarded_last),
        .s_axis_tuser_bad   (guarded_bad),
        .m_axis_tuser_bad   (clean_mac_bad),
        .s_axis_tready      (parsed_tready),
        .s_axis_tkeep_bytes (guarded_keep),
        .m_axis_tdata       (clean_mac_tdata),
        .m_axis_tvalid      (clean_mac_tvalid),
        .m_axis_tlast       (clean_mac_tlast),
        .m_axis_tready      (clean_mac_tready),
        .m_axis_tkeep_bytes (clean_mac_tkeep_bytes)
    );

    // Stage 3: Fixed 1900-Byte (475-Word) FSO Payload Segmentation & Padding
    packaging_and_segmentation #(.USE_S_BAD(RUN_MODE != 0)) u_segmenter (
        .clk                (datapath_clk),
        .rst_n              (ingress_rst_n),
        .s_axis_tdata       (clean_mac_tdata),
        .s_axis_tvalid      (clean_mac_tvalid),
        .s_axis_tlast       (clean_mac_tlast),
        .s_axis_tuser_bad   (clean_mac_bad),
        .s_axis_tready      (clean_mac_tready),
        .s_axis_tkeep_bytes (clean_mac_tkeep_bytes),
        .m_axis_tdata       (segment_data),
        .m_axis_tvalid      (segment_valid),
        .m_axis_tlast       (segment_last),
        .m_axis_tready      (segment_ready),
        .seg_valid_bytes    (segment_bytes)
    );

endmodule
