`timescale 1ns / 100ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : fso_gth_core_wrapper
Description  : Hardware/Simulation Wrapper for UltraScale GTH 64B/66B IP
               (gth_fso_64b66b.xci) with Internal 64/66 Gearbox Adapter.
               References: AMD Xilinx PG182 & UG576.

Module Function & Parameter Basis:
  - Encapsulates the single-channel UltraScale GTH transceiver core
    (gth_fso_64b66b, site GTHE3_CHANNEL_X1Y9 on SFP2, 10.3125 Gbps line rate,
    32-bit external synchronous 64B/66B gearbox @ 322.265625 MHz) with
    compile-time elaboration switching controlled by SIM_MODE:
      * SIM_MODE != 0 (Simulation Standalone Mode): Instantiates local
        IBUFDS_GTE3 reference clock buffer and Example-Design-derived
        gth_fso_64b66b_gthe3_common_wrapper (QPLL0_FBDIV = 66, REFCLK_DIV = 1)
        so standalone and top-level loopback testbenches operate independently
        when the 10G Ethernet PCS/PMA PHY is bypassed.
      * SIM_MODE == 0 (Hardware / Shared-QPLL0 Mode): Excludes local
        IBUFDS_GTE3 and GTHE3_COMMON primitives, consumes shared QPLL0 clock,
        refclk, and lock outputs from the 10G Ethernet PCS/PMA owner core at
        GTHE3_CHANNEL_X1Y10 / GTHE3_COMMON_X1Y2, isolates FSO QPLL0 reset
        requests from the shared PLL, and runs a 100 MHz free-running FSO
        datapath startup and recovery supervisor compliant with PG182.
  - Timing Parameter Basis (@ 100.0 MHz clk_100_freerun, 10 ns/cycle):
      * FSO_WAIT_TIMEOUT_CYC   = 24'd500_000 (5.00 ms; exceeds the 358,787-cycle
        / 3.59 ms maximum RX CDR lock timeout in gtwizard_ultrascale_gtwiz_reset).
      * FSO_RETRY_COOLDOWN_CYC = 24'd100_000 (1.00 ms inter-retry cooldown).
      * QPLL_STABLE_QUAL_CYC   = 8'd64       (640 ns continuous QPLL0 lock filter).
      * DP_QUIESCE_CYC         = 4'd8        (80 ns pre-reset readiness quiesce).
      * DP_RST_PULSE_CYC       = 5'd16       (160 ns active-high datapath reset).

Revision History:
  - Rev 1.0 (Initial) : GTH 64B/66B IP wrapper with BUFG_GT clocking and 64/66 rate-matching adapter.
  - Rev 2.0 (2026-10-27 04:19 KST) : [Target B1.3 - ETRI Audit Item 1, SDA OISL Page 23, Table 2-8]
    Updated simulation rate-matching adapter start trigger (line 118) to detect the 
    bit-reversed first 32-bit word of the official SDA OISL Preamble 
    (bit_rev32(32'h77AD_5B58) = 32'h1ADA_B5EE) in addition to the legacy marker 
    (bit_rev32(32'h5555_5555) = 32'hAAAA_AAAA).
  - Rev 2.1 (2026-11-01 15:49 KST) : [Audit Fix OISL-GTH-002 - Unified Synchronous Gearbox TX Datapath]
    Removed the simulation-only 312.5 MHz resampler so both simulation and hardware
    synthesis drive 'gth_userdata_tx_mux' directly from the gearbox-paced 'gt_txdata_in'
    stream produced by gth64b66b_tx.v in the tx0_clk domain.
  - Rev 2.2 (2026-11-10 KST) : [Batch 1B.2 - Dual-Mode Shared QPLL0 Integration & PG182 Datapath Recovery]
    1. Added elaboration parameter 'SIM_MODE' (default 1 for backward compatibility
       with frozen unit/top testbenches; 0 for shared-QPLL0 hardware/simulation).
    2. Instantiated 'IBUFDS_GTE3' and 'gth_fso_64b66b_gthe3_common_wrapper' strictly
       under 'SIM_MODE != 0' (connecting clock, refclk, lock, and QPLL0 reset locally),
       while routing shared Ethernet QPLL0 signals under 'SIM_MODE == 0' with zero
       duplicate transceiver common or refclk buffer primitives.
    3. Upgraded 'tx_usrclk_active' and 'rx_usrclk_active' to 2-stage (* ASYNC_REG = "TRUE" *)
       synchronizers matching 'gth_fso_64b66b_example_gtwiz_userclk_tx/rx.v' while
       preserving 'u_bufg_gt_tx' and 'u_bufg_gt_rx' instance names for XDC compatibility.
    4. Implemented a 100 MHz PG182-compliant FSO datapath startup and recovery FSM
       under 'SIM_MODE == 0' with GTPOWERGOOD gating, QPLL0 re-lock qualification,
       completion timeout, inter-retry cooldown, rising-edge external datapath reset
       handling, and immediate QPLL0-lock-qualified tx/rx readiness gating. Left
       reserved port 'gtwiz_reset_rx_cdr_stable_out' unconnected per PG182 Table 2-3.
  - Rev 2.3 (2026-11-11 KST) : [Batch 1B.6 Fix - Pre-Reset Quiesce & RX Output Masking in SIM_MODE == 0]
    1. Added 'FSO_ST_QUIESCE_DP' (80 ns pre-reset quiesce state) and 'fso_dp_quiesce'
       gate in 'SIM_MODE == 0' so 'gth_tx_ready' and 'gth_rx_ready' deassert cleanly
       while user clocks are still running before 'gtwiz_reset_tx/rx_datapath_in'
       pulses hit the GTHE3_CHANNEL primitive.
    2. Masked raw GTH RX data/header/valid outputs with 'gth_rx_ready' strictly in
       'SIM_MODE == 0' to prevent GTHE3_CHANNEL reset-window unknown ('X') values
       from propagating through the decoder/backend XGMII path into SFP1 PCS.
  - Rev 2.4 (2026-11-11 KST) : [Batch 1B.7 Audit Closure - Exact Pulse Width, Request Retention, Directional Quiesce & Sticky Lock-Loss]
    1. Removed unconditional clearing of 'ext_tx_req_lat' and 'ext_rx_req_lat' inside
       'FSO_ST_PULSE_DP_RST'; each request latch is cleared strictly on the cycle its
       direction is consumed into 'pending_tx/rx_dp_rst', with rising-edge set priority
       placed last so simultaneous or overlapping TX/RX reset requests are never lost.
    2. Widened 'pulse_cnt' to 6 bits and asserted 'rec_tx/rx_dp_rst' across counts
       0 .. DP_RST_PULSE_CYC-1 with terminal deassertion at count == DP_RST_PULSE_CYC,
       producing an exact N-cycle (160.0 ns @ 100 MHz for N=16) datapath reset pulse.
    3. Split single 'fso_dp_quiesce' into directional 'fso_tx_quiesce' and 'fso_rx_quiesce'
       so single-direction local datapath resets keep the healthy direction's readiness
       uninterrupted, while shared QPLL0 faults still quiesce both directions.
    4. Added FDCE-style sticky lock-ok latch ('qpll0_ok_sticky_100m') asynchronously
       cleared by '!shared_qpll0_lock' (fault priority overrides synchronous re-arm)
       and re-armed only while directional quiesce is firmly held in recovery/startup,
       eliminating premature ~7.45 ns user-clock readiness bounce on transient (10 ns)
       QPLL0 lock drops while keeping 'tx/rx_usrclk_active' independent of app readiness
       (hardware minimum detectable glitch width remains bounded by FDCE T_RPW).
  - Rev S2.2 (2026-11-14 KST) : [Candidate C - Registered Readiness CDC Sources]
    Added reset-done to the existing asynchronous readiness qualifiers and exported
    each two-stage release chain directly. Readiness still deasserts immediately
    on lock loss, directional quiesce, or reset-done loss, including stopped clocks.
    Readiness assertion now requires two local user-clock edges after all inputs
    are valid. Local RX masking and independent user-clock-active generation remain.
    All ports, parameters, pulse widths, timeout values, and gearbox data are retained.
    Local model regression is supplied; vendor simulation and Vivado CDC remain pending.
===========================================================================
*/

module fso_gth_core_wrapper #(
    parameter integer SIM_MODE               = 1,
    parameter [23:0]  FSO_WAIT_TIMEOUT_CYC   = 24'd500_000,
    parameter [23:0]  FSO_RETRY_COOLDOWN_CYC = 24'd100_000,
    parameter [7:0]   QPLL_STABLE_QUAL_CYC   = 8'd64,
    parameter [3:0]   DP_QUIESCE_CYC         = 4'd8,
    parameter [4:0]   DP_RST_PULSE_CYC       = 5'd16
)(
    // System Free-Running Clock (100 MHz) & Master Reset
    input  wire        clk_100_freerun,
    input  wire        sys_rst_n,

    // Physical Differential Reference Clock (156.25 MHz - Used when SIM_MODE != 0)
    input  wire        gt_refclk_p,
    input  wire        gt_refclk_n,

    // Shared QPLL0 Interface from 10G Ethernet PCS/PMA Owner (Used when SIM_MODE == 0)
    input  wire        shared_qpll0_clk,
    input  wire        shared_qpll0_refclk,
    input  wire        shared_qpll0_lock,

    // Local FSO Datapath Reset Requests (Rising-Edge Triggered in SIM_MODE == 0)
    input  wire        ext_tx_datapath_rst,
    input  wire        ext_rx_datapath_rst,

    // High-Speed Serial SFP+ Pins (10.3125 Gbps, Channel X1Y9 / SFP2)
    output wire        txp_out,
    output wire        txn_out,
    input  wire        rxp_in,
    input  wire        rxn_in,

    // Generated Parallel User Clocks (322.265625 MHz) & Link Status
    output wire        tx0_clk,
    output wire        rx0_clk,
    output wire        gth_tx_ready,
    output wire        gth_rx_ready,
    output wire        gth_link_up,

    // Transceiver Power-Good & Recovery Telemetry (100 MHz Domain)
    output wire        fso_gtpowergood,
    output wire        fso_qpll0_reset_req_unused,
    output wire [2:0]  fso_rec_state_out,
    output wire [7:0]  fso_rec_retry_cnt_out,

    // Interface from gth64b66b_tx.v (TX Synchronous Gearbox)
    input  wire [31:0] gt_txdata_in,
    input  wire [5:0]  gt_txheader_in,
    input  wire [6:0]  gt_txsequence_in,

    // Interface to gth64b66b_rx.v (RX Synchronous Gearbox)
    output wire [31:0] gt_rxdata_out,
    output wire [1:0]  gt_rxdatavalid_out,
    output wire [5:0]  gt_rxheader_out,
    output wire [1:0]  gt_rxheadervalid_out,
    output wire [1:0]  gt_rxstartofseq_out,
    input  wire        gt_rxgearboxslip_in
);

    // =======================================================
    // 1. QPLL0 SOURCE & RESET MULTIPLEXING (SIM_MODE != 0 vs SIM_MODE == 0)
    // =======================================================
    wire active_qpll0_clk;
    wire active_qpll0_refclk;
    wire active_qpll0_lock;

    wire gtwiz_reset_all_mux;
    wire gtwiz_reset_tx_dp_mux;
    wire gtwiz_reset_rx_dp_mux;

    wire gtwiz_reset_tx_done_int;
    wire gtwiz_reset_rx_done_int;
    wire gtwiz_reset_qpll0reset_int;
    wire gtpowergood_int;

    wire [31:0] raw_gt_rxdata_out;
    wire [1:0]  raw_gt_rxdatavalid_out;
    wire [5:0]  raw_gt_rxheader_out;
    wire [1:0]  raw_gt_rxheadervalid_out;
    wire [1:0]  raw_gt_rxstartofseq_out;

    // Synchronize GTPOWERGOOD into the 100 MHz free-running clock domain
    (* ASYNC_REG = "TRUE" *) reg [1:0] gtpowergood_sync_r = 2'b00;
    always @(posedge clk_100_freerun) begin
        gtpowergood_sync_r <= {gtpowergood_sync_r[0], gtpowergood_int};
    end
    wire gtpowergood_sync = gtpowergood_sync_r[1];

    assign fso_gtpowergood            = gtpowergood_sync;
    assign fso_qpll0_reset_req_unused = gtwiz_reset_qpll0reset_int;

    generate
        if (SIM_MODE != 0) begin : gen_sim_local_common
            // -----------------------------------------------------------------
            // SIMULATION MODE (SIM_MODE != 0):
            // Instantiates local IBUFDS_GTE3 and Example-Design GTHE3_COMMON
            // so standalone simulation runs independently when Ethernet PHY is
            // bypassed. Connects clock, refclk, lock, and QPLL0 reset locally.
            // -----------------------------------------------------------------
            wire gtrefclk00_int;
            wire sim_qpll0_clk;
            wire sim_qpll0_refclk;
            wire sim_qpll0_lock;

            IBUFDS_GTE3 #(
                .REFCLK_EN_TX_PATH  (1'b0),
                .REFCLK_HROW_CK_SEL (2'b00),
                .REFCLK_ICNTL_RX    (2'b00)
            ) u_ibufds_gte3_refclk (
                .I     (gt_refclk_p),
                .IB    (gt_refclk_n),
                .CEB   (1'b0),
                .O     (gtrefclk00_int),
                .ODIV2 ()
            );

            gth_fso_64b66b_gthe3_common_wrapper u_sim_local_gthe3_common (
                .GTHE3_COMMON_BGBYPASSB         (1'b1),
                .GTHE3_COMMON_BGMONITORENB      (1'b1),
                .GTHE3_COMMON_BGPDB             (1'b1),
                .GTHE3_COMMON_BGRCALOVRD        (5'b11111),
                .GTHE3_COMMON_BGRCALOVRDENB     (1'b1),
                .GTHE3_COMMON_DRPADDR           (9'b000000000),
                .GTHE3_COMMON_DRPCLK            (1'b0),
                .GTHE3_COMMON_DRPDI             (16'b0000000000000000),
                .GTHE3_COMMON_DRPEN             (1'b0),
                .GTHE3_COMMON_DRPWE             (1'b0),
                .GTHE3_COMMON_GTGREFCLK0        (1'b0),
                .GTHE3_COMMON_GTGREFCLK1        (1'b0),
                .GTHE3_COMMON_GTNORTHREFCLK00   (1'b0),
                .GTHE3_COMMON_GTNORTHREFCLK01   (1'b0),
                .GTHE3_COMMON_GTNORTHREFCLK10   (1'b0),
                .GTHE3_COMMON_GTNORTHREFCLK11   (1'b0),
                .GTHE3_COMMON_GTREFCLK00        (gtrefclk00_int),
                .GTHE3_COMMON_GTREFCLK01        (1'b0),
                .GTHE3_COMMON_GTREFCLK10        (1'b0),
                .GTHE3_COMMON_GTREFCLK11        (1'b0),
                .GTHE3_COMMON_GTSOUTHREFCLK00   (1'b0),
                .GTHE3_COMMON_GTSOUTHREFCLK01   (1'b0),
                .GTHE3_COMMON_GTSOUTHREFCLK10   (1'b0),
                .GTHE3_COMMON_GTSOUTHREFCLK11   (1'b0),
                .GTHE3_COMMON_PMARSVD0          (8'b00000000),
                .GTHE3_COMMON_PMARSVD1          (8'b00000000),
                .GTHE3_COMMON_QPLL0CLKRSVD0     (1'b0),
                .GTHE3_COMMON_QPLL0CLKRSVD1     (1'b0),
                .GTHE3_COMMON_QPLL0LOCKDETCLK   (1'b0),
                .GTHE3_COMMON_QPLL0LOCKEN       (1'b1),
                .GTHE3_COMMON_QPLL0PD           (1'b0),
                .GTHE3_COMMON_QPLL0REFCLKSEL    (3'b001),
                .GTHE3_COMMON_QPLL0RESET        (gtwiz_reset_qpll0reset_int),
                .GTHE3_COMMON_QPLL1CLKRSVD0     (1'b0),
                .GTHE3_COMMON_QPLL1CLKRSVD1     (1'b0),
                .GTHE3_COMMON_QPLL1LOCKDETCLK   (1'b0),
                .GTHE3_COMMON_QPLL1LOCKEN       (1'b0),
                .GTHE3_COMMON_QPLL1PD           (1'b1),
                .GTHE3_COMMON_QPLL1REFCLKSEL    (3'b001),
                .GTHE3_COMMON_QPLL1RESET        (1'b1),
                .GTHE3_COMMON_QPLLRSVD1         (8'b00000000),
                .GTHE3_COMMON_QPLLRSVD2         (5'b00000),
                .GTHE3_COMMON_QPLLRSVD3         (5'b00000),
                .GTHE3_COMMON_QPLLRSVD4         (8'b00000000),
                .GTHE3_COMMON_RCALENB           (1'b1),
                .GTHE3_COMMON_DRPDO             (),
                .GTHE3_COMMON_DRPRDY            (),
                .GTHE3_COMMON_PMARSVDOUT0       (),
                .GTHE3_COMMON_PMARSVDOUT1       (),
                .GTHE3_COMMON_QPLL0FBCLKLOST    (),
                .GTHE3_COMMON_QPLL0LOCK         (sim_qpll0_lock),
                .GTHE3_COMMON_QPLL0OUTCLK       (sim_qpll0_clk),
                .GTHE3_COMMON_QPLL0OUTREFCLK    (sim_qpll0_refclk),
                .GTHE3_COMMON_QPLL0REFCLKLOST   (),
                .GTHE3_COMMON_QPLL1FBCLKLOST    (),
                .GTHE3_COMMON_QPLL1LOCK         (),
                .GTHE3_COMMON_QPLL1OUTCLK       (),
                .GTHE3_COMMON_QPLL1OUTREFCLK    (),
                .GTHE3_COMMON_QPLL1REFCLKLOST   (),
                .GTHE3_COMMON_QPLLDMONITOR0     (),
                .GTHE3_COMMON_QPLLDMONITOR1     (),
                .GTHE3_COMMON_REFCLKOUTMONITOR0 (),
                .GTHE3_COMMON_REFCLKOUTMONITOR1 (),
                .GTHE3_COMMON_RXRECCLK0_SEL     (),
                .GTHE3_COMMON_RXRECCLK1_SEL     ()
            );

            assign active_qpll0_clk      = sim_qpll0_clk;
            assign active_qpll0_refclk   = sim_qpll0_refclk;
            assign active_qpll0_lock     = sim_qpll0_lock;

            assign gtwiz_reset_all_mux   = ~sys_rst_n;
            assign gtwiz_reset_tx_dp_mux = 1'b0;
            assign gtwiz_reset_rx_dp_mux = 1'b0;

            assign gth_tx_ready          = gtwiz_reset_tx_done_int;
            assign gth_rx_ready          = gtwiz_reset_rx_done_int;
            assign gth_link_up           = gtwiz_reset_tx_done_int & gtwiz_reset_rx_done_int;

            assign gt_rxdata_out         = raw_gt_rxdata_out;
            assign gt_rxdatavalid_out    = raw_gt_rxdatavalid_out;
            assign gt_rxheader_out       = raw_gt_rxheader_out;
            assign gt_rxheadervalid_out  = raw_gt_rxheadervalid_out;
            assign gt_rxstartofseq_out   = raw_gt_rxstartofseq_out;

            assign fso_rec_state_out     = 3'd2;
            assign fso_rec_retry_cnt_out = 8'd0;

        end else begin : gen_hw_shared_qpll
            // -----------------------------------------------------------------
            // HARDWARE / SHARED-QPLL0 MODE (SIM_MODE == 0):
            // Consumes shared QPLL0 from Ethernet PCS/PMA owner (GTHE3_COMMON_X1Y2).
            // Runs 100 MHz PG182-compliant FSO datapath startup and recovery FSM
            // without ever asserting QPLL0 reset on the shared PLL.
            // -----------------------------------------------------------------
            assign active_qpll0_clk    = shared_qpll0_clk;
            assign active_qpll0_refclk = shared_qpll0_refclk;
            assign active_qpll0_lock   = shared_qpll0_lock;

            // 2-FF Synchronizers into 100 MHz free-running supervisor domain
            (* ASYNC_REG = "TRUE" *) reg [1:0] sys_rst_n_sync_r  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] qpll0_lock_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] tx_done_sync_r    = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rx_done_sync_r    = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] ext_tx_rst_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] ext_rx_rst_sync_r = 2'b00;

            always @(posedge clk_100_freerun or negedge sys_rst_n) begin
                if (!sys_rst_n) sys_rst_n_sync_r <= 2'b00;
                else            sys_rst_n_sync_r <= {sys_rst_n_sync_r[0], 1'b1};
            end

            always @(posedge clk_100_freerun) begin
                qpll0_lock_sync_r <= {qpll0_lock_sync_r[0], shared_qpll0_lock};
                tx_done_sync_r    <= {tx_done_sync_r[0],    gtwiz_reset_tx_done_int};
                rx_done_sync_r    <= {rx_done_sync_r[0],    gtwiz_reset_rx_done_int};
                ext_tx_rst_sync_r <= {ext_tx_rst_sync_r[0], ext_tx_datapath_rst};
                ext_rx_rst_sync_r <= {ext_rx_rst_sync_r[0], ext_rx_datapath_rst};
            end

            wire sys_rst_n_sync  = sys_rst_n_sync_r[1];
            wire qpll0_lock_sync = qpll0_lock_sync_r[1];
            wire tx_done_sync    = tx_done_sync_r[1];
            wire rx_done_sync    = rx_done_sync_r[1];

            // Rising-edge detectors & request latches for external/VIO datapath resets
            reg ext_tx_rst_d1  = 1'b0;
            reg ext_rx_rst_d1  = 1'b0;
            reg ext_tx_req_lat = 1'b0;
            reg ext_rx_req_lat = 1'b0;

            wire ext_tx_rst_rise = ext_tx_rst_sync_r[1] & ~ext_tx_rst_d1;
            wire ext_rx_rst_rise = ext_rx_rst_sync_r[1] & ~ext_rx_rst_d1;

            // PG182 FSO Datapath Startup & Recovery FSM States
            localparam [2:0] FSO_ST_POR_WAIT       = 3'd0; // Wait for sys_rst_n & GTPOWERGOOD
            localparam [2:0] FSO_ST_STARTUP_WAIT   = 3'd1; // Allow initial helper startup without collision
            localparam [2:0] FSO_ST_NORMAL         = 3'd2; // Link active; monitor lock & local reset requests
            localparam [2:0] FSO_ST_WAIT_QPLL_LOCK = 3'd3; // Wait for shared QPLL0 re-lock qualification
            localparam [2:0] FSO_ST_PULSE_DP_RST   = 3'd4; // Issue exact N-cycle TX/RX datapath reset pulse
            localparam [2:0] FSO_ST_WAIT_DONE      = 3'd5; // Wait for tx_done & rx_done with timeout guard
            localparam [2:0] FSO_ST_COOLDOWN       = 3'd6; // Inter-retry cooldown before next attempt
            localparam [2:0] FSO_ST_QUIESCE_DP     = 3'd7; // Directional ready deassertion before GTH reset

            reg [2:0]  fso_rec_state         = FSO_ST_POR_WAIT;
            reg [23:0] wait_timer            = 24'd0;
            reg [7:0]  qpll_qual_cnt         = 8'd0;
            reg [3:0]  quiesce_cnt           = 4'd0;
            reg [5:0]  pulse_cnt             = 6'd0;
            reg        startup_saw_qpll_lock = 1'b0;
            reg        startup_sticky_armed  = 1'b0;
            reg        fso_tx_quiesce        = 1'b1;
            reg        fso_rx_quiesce        = 1'b1;
            reg        pending_tx_dp_rst     = 1'b0;
            reg        pending_rx_dp_rst     = 1'b0;
            reg        rec_tx_dp_rst         = 1'b0;
            reg        rec_rx_dp_rst         = 1'b0;
            reg [7:0]  fso_rec_retry_cnt     = 8'd0;

            // [Rev 2.4] FDCE-style Sticky QPLL0 Lock-OK Detector:
            // - Asynchronously cleared immediately when shared_qpll0_lock == 0 so
            //   any new lock-loss event has hardware priority over synchronous re-arm
            //   and holds user-clock gth_tx/rx_ready low without ~7.45 ns bounce
            //   until the 100 MHz FSM completes full PG182 datapath re-initialization.
            // - Re-armed ONLY while both fso_tx_quiesce & fso_rx_quiesce are held high
            //   (initial startup lock acquisition or FSO_ST_WAIT_QPLL_LOCK cycle 0).
            // - Hardware note: minimum detectable glitch width on silicon is bounded
            //   by the UltraScale FDCE asynchronous CLR pulse width (T_RPW in DS892).
            wire qpll0_loss_async_clr  = ~shared_qpll0_lock;
            wire rearm_qpll0_ok_sticky = ((fso_rec_state == FSO_ST_STARTUP_WAIT) &&
                                          qpll0_lock_sync && !startup_saw_qpll_lock) ||
                                         ((fso_rec_state == FSO_ST_WAIT_QPLL_LOCK) &&
                                          qpll0_lock_sync && (qpll_qual_cnt == 8'd0));

            reg qpll0_ok_sticky_100m = 1'b0;
            always @(posedge clk_100_freerun or posedge qpll0_loss_async_clr) begin
                if (qpll0_loss_async_clr) begin
                    qpll0_ok_sticky_100m <= 1'b0;
                end else if (!sys_rst_n_sync) begin
                    qpll0_ok_sticky_100m <= 1'b0;
                end else if (rearm_qpll0_ok_sticky) begin
                    qpll0_ok_sticky_100m <= 1'b1;
                end
            end

            (* ASYNC_REG = "TRUE" *) reg [1:0] qpll0_ok_sync_r = 2'b00;
            always @(posedge clk_100_freerun) begin
                qpll0_ok_sync_r <= {qpll0_ok_sync_r[0], qpll0_ok_sticky_100m};
            end
            wire qpll0_ok_100m_sync = qpll0_ok_sync_r[1];

            always @(posedge clk_100_freerun) begin
                ext_tx_rst_d1 <= ext_tx_rst_sync_r[1];
                ext_rx_rst_d1 <= ext_rx_rst_sync_r[1];

                if (!sys_rst_n_sync) begin
                    fso_rec_state         <= FSO_ST_POR_WAIT;
                    wait_timer            <= 24'd0;
                    qpll_qual_cnt         <= 8'd0;
                    quiesce_cnt           <= 4'd0;
                    pulse_cnt             <= 6'd0;
                    startup_saw_qpll_lock <= 1'b0;
                    startup_sticky_armed  <= 1'b0;
                    fso_tx_quiesce        <= 1'b1;
                    fso_rx_quiesce        <= 1'b1;
                    pending_tx_dp_rst     <= 1'b0;
                    pending_rx_dp_rst     <= 1'b0;
                    rec_tx_dp_rst         <= 1'b0;
                    rec_rx_dp_rst         <= 1'b0;
                    ext_tx_req_lat        <= 1'b0;
                    ext_rx_req_lat        <= 1'b0;
                    fso_rec_retry_cnt     <= 8'd0;
                end else begin
                    case (fso_rec_state)
                        FSO_ST_POR_WAIT: begin
                            fso_tx_quiesce        <= 1'b1;
                            fso_rx_quiesce        <= 1'b1;
                            rec_tx_dp_rst         <= 1'b0;
                            rec_rx_dp_rst         <= 1'b0;
                            wait_timer            <= 24'd0;
                            qpll_qual_cnt         <= 8'd0;
                            quiesce_cnt           <= 4'd0;
                            pulse_cnt             <= 6'd0;
                            startup_saw_qpll_lock <= 1'b0;
                            startup_sticky_armed  <= 1'b0;
                            if (gtpowergood_sync) begin
                                fso_rec_state <= FSO_ST_STARTUP_WAIT;
                            end
                        end

                        FSO_ST_STARTUP_WAIT: begin
                            // Let internal gtwiz_reset complete its initial power-on sequence
                            // without colliding with external datapath reset pulses.
                            fso_tx_quiesce <= 1'b1;
                            fso_rx_quiesce <= 1'b1;
                            rec_tx_dp_rst  <= 1'b0;
                            rec_rx_dp_rst  <= 1'b0;

                            if (!gtpowergood_sync) begin
                                startup_saw_qpll_lock <= 1'b0;
                                startup_sticky_armed  <= 1'b0;
                                fso_rec_state         <= FSO_ST_POR_WAIT;
                            end else if (!startup_saw_qpll_lock) begin
                                wait_timer <= 24'd0;
                                if (qpll0_lock_sync) begin
                                    // First QPLL0 lock observation triggers rearm_qpll0_ok_sticky
                                    startup_saw_qpll_lock <= 1'b1;
                                end
                            end else begin
                                if (qpll0_ok_100m_sync)
                                    startup_sticky_armed <= 1'b1;

                                if (!qpll0_lock_sync ||
                                    (startup_sticky_armed && !qpll0_ok_100m_sync) ||
                                    ((wait_timer >= 24'd8) && !qpll0_ok_100m_sync)) begin
                                    // Shared QPLL0 dropped (even briefly) mid-startup; re-qualify & reset DP
                                    pending_tx_dp_rst <= 1'b1;
                                    pending_rx_dp_rst <= 1'b1;
                                    wait_timer        <= 24'd0;
                                    qpll_qual_cnt     <= 8'd0;
                                    fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                                end else if (qpll0_ok_100m_sync && tx_done_sync && rx_done_sync) begin
                                    fso_tx_quiesce <= 1'b0;
                                    fso_rx_quiesce <= 1'b0;
                                    wait_timer     <= 24'd0;
                                    fso_rec_state  <= FSO_ST_NORMAL;
                                end else if (wait_timer >= FSO_WAIT_TIMEOUT_CYC) begin
                                    pending_tx_dp_rst <= ~tx_done_sync;
                                    pending_rx_dp_rst <= 1'b1;
                                    wait_timer        <= 24'd0;
                                    if (fso_rec_retry_cnt != 8'hFF)
                                        fso_rec_retry_cnt <= fso_rec_retry_cnt + 8'd1;
                                    fso_rec_state     <= FSO_ST_COOLDOWN;
                                end else begin
                                    wait_timer <= wait_timer + 24'd1;
                                end
                            end
                        end

                        FSO_ST_NORMAL: begin
                            fso_tx_quiesce <= 1'b0;
                            fso_rx_quiesce <= 1'b0;
                            rec_tx_dp_rst  <= 1'b0;
                            rec_rx_dp_rst  <= 1'b0;
                            wait_timer     <= 24'd0;
                            qpll_qual_cnt  <= 8'd0;
                            quiesce_cnt    <= 4'd0;
                            pulse_cnt      <= 6'd0;

                            if (!gtpowergood_sync) begin
                                fso_tx_quiesce <= 1'b1;
                                fso_rx_quiesce <= 1'b1;
                                fso_rec_state  <= FSO_ST_POR_WAIT;
                            end else if (!qpll0_lock_sync || !qpll0_ok_100m_sync) begin
                                // Shared QPLL0 lost lock (sustained or transient): quiesce BOTH directions
                                fso_tx_quiesce    <= 1'b1;
                                fso_rx_quiesce    <= 1'b1;
                                pending_tx_dp_rst <= 1'b1;
                                pending_rx_dp_rst <= 1'b1;
                                fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                            end else if (!tx_done_sync || !rx_done_sync) begin
                                // Unexpected datapath reset-done drop while QPLL0 remained locked
                                fso_tx_quiesce    <= ~tx_done_sync;
                                fso_rx_quiesce    <= ~rx_done_sync;
                                pending_tx_dp_rst <= ~tx_done_sync;
                                pending_rx_dp_rst <= ~rx_done_sync;
                                quiesce_cnt       <= 4'd0;
                                fso_rec_state     <= FSO_ST_QUIESCE_DP;
                            end else if (ext_tx_req_lat || ext_rx_req_lat) begin
                                // [Rev 2.4] Directional local reset: quiesce & consume ONLY requested channel(s)
                                fso_tx_quiesce    <= ext_tx_req_lat;
                                fso_rx_quiesce    <= ext_rx_req_lat;
                                pending_tx_dp_rst <= ext_tx_req_lat;
                                pending_rx_dp_rst <= ext_rx_req_lat;
                                if (ext_tx_req_lat) ext_tx_req_lat <= 1'b0;
                                if (ext_rx_req_lat) ext_rx_req_lat <= 1'b0;
                                quiesce_cnt       <= 4'd0;
                                fso_rec_state     <= FSO_ST_QUIESCE_DP;
                            end
                        end

                        FSO_ST_QUIESCE_DP: begin
                            // Hold requested direction's ready LOW for DP_QUIESCE_CYC cycles while
                            // user clocks are still running cleanly before asserting GTH reset.
                            rec_tx_dp_rst <= 1'b0;
                            rec_rx_dp_rst <= 1'b0;

                            if (!gtpowergood_sync) begin
                                fso_tx_quiesce <= 1'b1;
                                fso_rx_quiesce <= 1'b1;
                                fso_rec_state  <= FSO_ST_POR_WAIT;
                            end else if (!qpll0_lock_sync || !qpll0_ok_100m_sync) begin
                                fso_tx_quiesce    <= 1'b1;
                                fso_rx_quiesce    <= 1'b1;
                                pending_tx_dp_rst <= 1'b1;
                                pending_rx_dp_rst <= 1'b1;
                                qpll_qual_cnt     <= 8'd0;
                                fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                            end else if ((!tx_done_sync && !pending_tx_dp_rst) ||
                                         (!rx_done_sync && !pending_rx_dp_rst)) begin
                                fso_tx_quiesce    <= fso_tx_quiesce | (~tx_done_sync);
                                fso_rx_quiesce    <= fso_rx_quiesce | (~rx_done_sync);
                                pending_tx_dp_rst <= pending_tx_dp_rst | (~tx_done_sync);
                                pending_rx_dp_rst <= pending_rx_dp_rst | (~rx_done_sync);
                                quiesce_cnt       <= 4'd0;
                            end else if (quiesce_cnt >= DP_QUIESCE_CYC - 4'd1) begin
                                quiesce_cnt   <= 4'd0;
                                pulse_cnt     <= 6'd0;
                                fso_rec_state <= FSO_ST_PULSE_DP_RST;
                            end else begin
                                quiesce_cnt <= quiesce_cnt + 4'd1;
                            end
                        end

                        FSO_ST_WAIT_QPLL_LOCK: begin
                            fso_tx_quiesce <= 1'b1;
                            fso_rx_quiesce <= 1'b1;
                            rec_tx_dp_rst  <= 1'b0;
                            rec_rx_dp_rst  <= 1'b0;
                            wait_timer     <= 24'd0;

                            if (!gtpowergood_sync) begin
                                fso_rec_state <= FSO_ST_POR_WAIT;
                            end else if (qpll0_lock_sync) begin
                                if (qpll_qual_cnt == 8'd0) begin
                                    // Cycle 0 triggers rearm_qpll0_ok_sticky while quiesce stays 1
                                    qpll_qual_cnt <= 8'd1;
                                end else if ((qpll_qual_cnt >= 8'd4) && !qpll0_ok_100m_sync) begin
                                    // Transient lock glitch occurred during qualification; restart
                                    qpll_qual_cnt <= 8'd0;
                                end else if (qpll_qual_cnt >= QPLL_STABLE_QUAL_CYC - 8'd1) begin
                                    if (qpll0_ok_100m_sync) begin
                                        qpll_qual_cnt <= 8'd0;
                                        pulse_cnt     <= 6'd0;
                                        fso_rec_state <= FSO_ST_PULSE_DP_RST;
                                    end else begin
                                        qpll_qual_cnt <= 8'd0;
                                    end
                                end else begin
                                    qpll_qual_cnt <= qpll_qual_cnt + 8'd1;
                                end
                            end else begin
                                qpll_qual_cnt <= 8'd0;
                            end
                        end

                        FSO_ST_PULSE_DP_RST: begin
                            // [Rev 2.4] Exact N-cycle pulse (pulse_cnt = 0 .. DP_RST_PULSE_CYC-1 drives 1;
                            // terminal count == DP_RST_PULSE_CYC drives 0). Does NOT clear ext_*_req_lat!
                            if (!gtpowergood_sync) begin
                                fso_tx_quiesce <= 1'b1;
                                fso_rx_quiesce <= 1'b1;
                                rec_tx_dp_rst  <= 1'b0;
                                rec_rx_dp_rst  <= 1'b0;
                                pulse_cnt      <= 6'd0;
                                fso_rec_state  <= FSO_ST_POR_WAIT;
                            end else if (!qpll0_lock_sync || !qpll0_ok_100m_sync) begin
                                fso_tx_quiesce    <= 1'b1;
                                fso_rx_quiesce    <= 1'b1;
                                rec_tx_dp_rst     <= 1'b0;
                                rec_rx_dp_rst     <= 1'b0;
                                pending_tx_dp_rst <= 1'b1;
                                pending_rx_dp_rst <= 1'b1;
                                pulse_cnt         <= 6'd0;
                                qpll_qual_cnt     <= 8'd0;
                                fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                            end else if (pulse_cnt >= {1'b0, DP_RST_PULSE_CYC}) begin
                                rec_tx_dp_rst <= 1'b0;
                                rec_rx_dp_rst <= 1'b0;
                                pulse_cnt     <= 6'd0;
                                wait_timer    <= 24'd0;
                                fso_rec_state <= FSO_ST_WAIT_DONE;
                            end else begin
                                rec_tx_dp_rst <= pending_tx_dp_rst;
                                rec_rx_dp_rst <= pending_rx_dp_rst;
                                pulse_cnt     <= pulse_cnt + 6'd1;
                            end
                        end

                        FSO_ST_WAIT_DONE: begin
                            rec_tx_dp_rst <= 1'b0;
                            rec_rx_dp_rst <= 1'b0;

                            if (!gtpowergood_sync) begin
                                fso_tx_quiesce <= 1'b1;
                                fso_rx_quiesce <= 1'b1;
                                fso_rec_state  <= FSO_ST_POR_WAIT;
                            end else if (!qpll0_lock_sync || !qpll0_ok_100m_sync) begin
                                fso_tx_quiesce    <= 1'b1;
                                fso_rx_quiesce    <= 1'b1;
                                pending_tx_dp_rst <= 1'b1;
                                pending_rx_dp_rst <= 1'b1;
                                qpll_qual_cnt     <= 8'd0;
                                fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                            end else if ((wait_timer >= 24'd8) && tx_done_sync && rx_done_sync) begin
                                fso_tx_quiesce    <= 1'b0;
                                fso_rx_quiesce    <= 1'b0;
                                pending_tx_dp_rst <= 1'b0;
                                pending_rx_dp_rst <= 1'b0;
                                wait_timer        <= 24'd0;
                                fso_rec_state     <= FSO_ST_NORMAL;
                            end else if (wait_timer >= FSO_WAIT_TIMEOUT_CYC) begin
                                fso_tx_quiesce    <= fso_tx_quiesce | (~tx_done_sync);
                                fso_rx_quiesce    <= fso_rx_quiesce | (~rx_done_sync) | pending_rx_dp_rst;
                                pending_tx_dp_rst <= ~tx_done_sync;
                                pending_rx_dp_rst <= ~rx_done_sync | pending_rx_dp_rst;
                                wait_timer        <= 24'd0;
                                if (fso_rec_retry_cnt != 8'hFF)
                                    fso_rec_retry_cnt <= fso_rec_retry_cnt + 8'd1;
                                fso_rec_state     <= FSO_ST_COOLDOWN;
                            end else begin
                                wait_timer <= wait_timer + 24'd1;
                            end
                        end

                        FSO_ST_COOLDOWN: begin
                            rec_tx_dp_rst <= 1'b0;
                            rec_rx_dp_rst <= 1'b0;

                            if (!gtpowergood_sync) begin
                                fso_tx_quiesce <= 1'b1;
                                fso_rx_quiesce <= 1'b1;
                                fso_rec_state  <= FSO_ST_POR_WAIT;
                            end else if (!qpll0_lock_sync || !qpll0_ok_100m_sync) begin
                                fso_tx_quiesce    <= 1'b1;
                                fso_rx_quiesce    <= 1'b1;
                                pending_tx_dp_rst <= 1'b1;
                                pending_rx_dp_rst <= 1'b1;
                                wait_timer        <= 24'd0;
                                qpll_qual_cnt     <= 8'd0;
                                fso_rec_state     <= FSO_ST_WAIT_QPLL_LOCK;
                            end else if (wait_timer >= FSO_RETRY_COOLDOWN_CYC) begin
                                wait_timer <= 24'd0;
                                if (tx_done_sync && rx_done_sync &&
                                    !pending_tx_dp_rst && !pending_rx_dp_rst &&
                                    !ext_tx_req_lat && !ext_rx_req_lat) begin
                                    fso_tx_quiesce <= 1'b0;
                                    fso_rx_quiesce <= 1'b0;
                                    fso_rec_state  <= FSO_ST_NORMAL;
                                end else begin
                                    pending_tx_dp_rst <= (~tx_done_sync) | pending_tx_dp_rst | ext_tx_req_lat;
                                    pending_rx_dp_rst <= (~rx_done_sync) | pending_rx_dp_rst | ext_rx_req_lat;
                                    fso_tx_quiesce    <= fso_tx_quiesce | (~tx_done_sync) | pending_tx_dp_rst | ext_tx_req_lat;
                                    fso_rx_quiesce    <= fso_rx_quiesce | (~rx_done_sync) | pending_rx_dp_rst | ext_rx_req_lat;
                                    if (ext_tx_req_lat) ext_tx_req_lat <= 1'b0;
                                    if (ext_rx_req_lat) ext_rx_req_lat <= 1'b0;

                                    if (((~tx_done_sync | pending_tx_dp_rst | ext_tx_req_lat) && !fso_tx_quiesce) ||
                                        ((~rx_done_sync | pending_rx_dp_rst | ext_rx_req_lat) && !fso_rx_quiesce)) begin
                                        quiesce_cnt   <= 4'd0;
                                        fso_rec_state <= FSO_ST_QUIESCE_DP;
                                    end else begin
                                        pulse_cnt     <= 6'd0;
                                        fso_rec_state <= FSO_ST_PULSE_DP_RST;
                                    end
                                end
                            end else begin
                                wait_timer <= wait_timer + 24'd1;
                            end
                        end

                        default: begin
                            fso_tx_quiesce <= 1'b1;
                            fso_rx_quiesce <= 1'b1;
                            fso_rec_state  <= FSO_ST_POR_WAIT;
                        end
                    endcase

                    // [Rev 2.4] Set-priority override placed AFTER FSM consumption so a new
                    // rising edge arriving on the exact consumption cycle is always retained!
                    if (ext_tx_rst_rise) ext_tx_req_lat <= 1'b1;
                    if (ext_rx_rst_rise) ext_rx_req_lat <= 1'b1;
                end
            end

            // Qualify master reset with GTPOWERGOOD per PG182 startup sequencing
            assign gtwiz_reset_all_mux   = (~sys_rst_n_sync) & gtpowergood_sync;
            assign gtwiz_reset_tx_dp_mux = rec_tx_dp_rst;
            assign gtwiz_reset_rx_dp_mux = rec_rx_dp_rst;

            // [Rev 2.4] Directional quiesce & sticky lock-ok gating in tx0_clk and rx0_clk:
            // Keeps gth_tx/rx_ready strictly low from the instant shared_qpll0_lock drops
            // until the 100 MHz FSM completes PG182 datapath reset & returns to NORMAL.
            // [Rev S2.2] Qualify the existing asynchronous-assert/synchronous-release
            // chains with reset-done as well. Their Q outputs are now registered
            // launch sources for all readiness CDCs; no combinational AND follows.
            // Immediate invalidation is retained even if a user clock stops.
            wire tx_ready_gate_async_n = shared_qpll0_lock & qpll0_ok_sticky_100m &
                                         (~fso_tx_quiesce) & gtwiz_reset_tx_done_int;
            wire rx_ready_gate_async_n = shared_qpll0_lock & qpll0_ok_sticky_100m &
                                         (~fso_rx_quiesce) & gtwiz_reset_rx_done_int;

            (* ASYNC_REG = "TRUE" *) reg [1:0] tx_qplllock_usr_sync = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rx_qplllock_usr_sync = 2'b00;

            always @(posedge tx0_clk or negedge tx_ready_gate_async_n) begin
                if (!tx_ready_gate_async_n) tx_qplllock_usr_sync <= 2'b00;
                else                        tx_qplllock_usr_sync <= {tx_qplllock_usr_sync[0], 1'b1};
            end

            always @(posedge rx0_clk or negedge rx_ready_gate_async_n) begin
                if (!rx_ready_gate_async_n) rx_qplllock_usr_sync <= 2'b00;
                else                        rx_qplllock_usr_sync <= {rx_qplllock_usr_sync[0], 1'b1};
            end

            assign gth_tx_ready = tx_qplllock_usr_sync[1];
            assign gth_rx_ready = rx_qplllock_usr_sync[1];
            assign gth_link_up  = gth_tx_ready & gth_rx_ready;

            // Mask raw GTHE3_CHANNEL RX outputs while !gth_rx_ready so reset-window 'X'
            // values never leak into downstream decoder/backend XGMII logic.
            assign gt_rxdata_out        = gth_rx_ready ? raw_gt_rxdata_out        : 32'd0;
            assign gt_rxdatavalid_out   = gth_rx_ready ? raw_gt_rxdatavalid_out   : 2'b00;
            assign gt_rxheader_out      = gth_rx_ready ? raw_gt_rxheader_out      : 6'd0;
            assign gt_rxheadervalid_out = gth_rx_ready ? raw_gt_rxheadervalid_out : 2'b00;
            assign gt_rxstartofseq_out  = gth_rx_ready ? raw_gt_rxstartofseq_out  : 2'b00;

            assign fso_rec_state_out     = fso_rec_state;
            assign fso_rec_retry_cnt_out = fso_rec_retry_cnt;
        end
    endgenerate

    // =======================================================
    // 2. USER CLOCKING NETWORK (BUFG_GT @ 322.265625 MHz)
    //    Preserves 'u_bufg_gt_tx' & 'u_bufg_gt_rx' instance names for XDC
    //    and aligns active indicators to 2-stage ASYNC_REG helper structure.
    //    Strictly independent of application gth_tx_ready / gth_rx_ready.
    // =======================================================
    wire txoutclk_int;
    wire rxoutclk_int;
    wire txpmaresetdone_int;
    wire rxpmaresetdone_int;

    wire userclk_tx_rst = ~txpmaresetdone_int;
    wire userclk_rx_rst = ~rxpmaresetdone_int;

    BUFG_GT u_bufg_gt_tx (
        .O       (tx0_clk),
        .CE      (1'b1),
        .CEMASK  (1'b0),
        .CLR     (userclk_tx_rst),
        .CLRMASK (1'b0),
        .DIV     (3'b000),
        .I       (txoutclk_int)
    );

    BUFG_GT u_bufg_gt_rx (
        .O       (rx0_clk),
        .CE      (1'b1),
        .CEMASK  (1'b0),
        .CLR     (userclk_rx_rst),
        .CLRMASK (1'b0),
        .DIV     (3'b000),
        .I       (rxoutclk_int)
    );

    (* ASYNC_REG = "TRUE" *) reg tx_usrclk_active_meta = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg tx_usrclk_active      = 1'b0;

    always @(posedge tx0_clk or posedge userclk_tx_rst) begin
        if (userclk_tx_rst) begin
            tx_usrclk_active_meta <= 1'b0;
            tx_usrclk_active      <= 1'b0;
        end else begin
            tx_usrclk_active_meta <= 1'b1;
            tx_usrclk_active      <= tx_usrclk_active_meta;
        end
    end

    (* ASYNC_REG = "TRUE" *) reg rx_usrclk_active_meta = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg rx_usrclk_active      = 1'b0;

    always @(posedge rx0_clk or posedge userclk_rx_rst) begin
        if (userclk_rx_rst) begin
            rx_usrclk_active_meta <= 1'b0;
            rx_usrclk_active      <= 1'b0;
        end else begin
            rx_usrclk_active_meta <= 1'b1;
            rx_usrclk_active      <= rx_usrclk_active_meta;
        end
    end

    // =======================================================
    // 3. INTERNAL 64/66 GEARBOX RATE-MATCHING ADAPTER
    // Absorbs the 2-cycle pause when gt_txsequence_in == 7'd32
    // =======================================================
    wire [31:0] gth_userdata_tx_mux;

    // [Rev 2.1 - OISL-GTH-002] Simulation and synthesis use the same synchronous
    // gearbox inputs directly from gth64b66b_tx.v without secondary resampling.
    assign gth_userdata_tx_mux = gt_txdata_in;

    // =======================================================
    // 4. INSTANTIATION OF GTH IP CORE (gth_fso_64b66b.xci)
    //    Configured at GTHE3_CHANNEL_X1Y9 with External Common
    // =======================================================
    gth_fso_64b66b u_gth_fso_64b66b (
        .gtwiz_userclk_tx_active_in         (tx_usrclk_active),
        .gtwiz_userclk_rx_active_in         (rx_usrclk_active),
        .gtwiz_reset_clk_freerun_in         (clk_100_freerun),
        .gtwiz_reset_all_in                 (gtwiz_reset_all_mux),
        .gtwiz_reset_tx_pll_and_datapath_in (1'b0),
        .gtwiz_reset_tx_datapath_in         (gtwiz_reset_tx_dp_mux),
        .gtwiz_reset_rx_pll_and_datapath_in (1'b0),
        .gtwiz_reset_rx_datapath_in         (gtwiz_reset_rx_dp_mux),
        .gtwiz_reset_qpll0lock_in           (active_qpll0_lock),
        .gtwiz_reset_rx_cdr_stable_out      (), // Reserved per PG182 Table 2-3; do not use
        .gtwiz_reset_tx_done_out            (gtwiz_reset_tx_done_int),
        .gtwiz_reset_rx_done_out            (gtwiz_reset_rx_done_int),
        .gtwiz_reset_qpll0reset_out         (gtwiz_reset_qpll0reset_int),
        .gtwiz_userdata_tx_in               (gth_userdata_tx_mux),
        .gtwiz_userdata_rx_out              (raw_gt_rxdata_out),
        .gthrxn_in                          (rxn_in),
        .gthrxp_in                          (rxp_in),
        .qpll0clk_in                        (active_qpll0_clk),
        .qpll0refclk_in                     (active_qpll0_refclk),
        .qpll1clk_in                        (1'b0),
        .qpll1refclk_in                     (1'b0),
        .rxgearboxslip_in                   (gt_rxgearboxslip_in),
        .rxusrclk_in                        (rx0_clk),
        .rxusrclk2_in                       (rx0_clk),
        .txheader_in                        (gt_txheader_in),
        .txsequence_in                      (gt_txsequence_in),
        .txusrclk_in                        (tx0_clk),
        .txusrclk2_in                       (tx0_clk),
        .gthtxn_out                         (txn_out),
        .gthtxp_out                         (txp_out),
        .gtpowergood_out                    (gtpowergood_int),
        .rxdatavalid_out                    (raw_gt_rxdatavalid_out),
        .rxheader_out                       (raw_gt_rxheader_out),
        .rxheadervalid_out                  (raw_gt_rxheadervalid_out),
        .rxoutclk_out                       (rxoutclk_int),
        .rxpmaresetdone_out                 (rxpmaresetdone_int),
        .rxstartofseq_out                   (raw_gt_rxstartofseq_out),
        .txoutclk_out                       (txoutclk_int),
        .txpmaresetdone_out                 (txpmaresetdone_int)
    );

endmodule