`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : tb_SDAOISL10Gto10G_top_Hardwaremode
Description  : Hardware-Mode (SIM_MODE = 0) Shared-QPLL0 Startup, Fault
               Isolation, and Recovery Verification Testbench for
               SDAOISL10Gto10G_top on ALINX AXKU062 (Quad X1Y2).

Module Function & Parameter Basis:
  - Instantiates SDAOISL10Gto10G_top with SIM_MODE = 0 so both SFP1
    (Eth_10G_PCS_PMA_RX_TX @ GTHE3_CHANNEL_X1Y10, GTHE3_COMMON_X1Y2 owner)
    and SFP2 (gth_fso_64b66b @ GTHE3_CHANNEL_X1Y9, shared QPLL0 consumer)
    elaborate their exact hardware synthesis clock/reset/transceiver paths.
  - Verifies mandatory Batch 1B physical/transceiver integration contracts:
      1. Cold Startup: Single shared QPLL0 locks cleanly; SFP1 achieves
         steady-state 10GBASE-R PCS Block Lock and SFP2 achieves 64B/66B
         gearbox lock + initial 72-bit SDA OISL Preamble & Header CRC-16 lock
         with zero circular reset dependencies.
      2. Local FSO Datapath Reset Isolation, Directional Quiesce & Overlap:
         Asserting RX-only reset holds gth_rx_ready low while keeping
         gth_tx_ready high; injecting a TX reset while the RX reset pulse is
         actively high retains and subsequently serves the TX reset with zero
         glitches on shared_qpll0_lock, eth_reset, qpllreset, eth_resetdone,
         or SFP1 PCS block lock.
      3. SFP2 Optical LOS Pin Status Isolation: Asserting sfp_loss[1] on SFP2
         (with serial loopback still active) never triggers QPLL0 owner reset
         or SFP1 Ethernet link disruption.
      4. Transient (10.0 ns) Shared QPLL0 Lock-Loss & Zero Readiness Bounce:
         A brief 10.0 ns lock drop immediately gates gth_tx_ready/gth_rx_ready
         and holds both strictly at 1'b0 without user-clock bounce until full
         owner QPLL0 re-lock and PG182 FSO datapath reset complete.
      5. Sustained Shared QPLL0 Lock-Loss, Timeout/Cooldown & Recovery:
         Sustained QPLL0 lock loss exercises QPLL_SUP_RELOCK_WAIT timeout
         into QPLL_SUP_COOLDOWN (preventing continuous reset oscillation),
         followed by owner PHY reset re-locking GTHE3_COMMON, SFP1 PCS
         block lock restoration, and automatic PG182 FSO datapath reset
         recovery back to gth_link_up & 64B/66B rx_block_locked.
  - Simulation Timer Scaling Basis (@ 100.0 MHz clk_100M, 10 ns/cycle):
      * ETH_SIM_SPEEDUP          = 1'b1      (1,515-cycle = ~4.85 us RX wait)
      * QPLL_STARTUP_TIMEOUT_CYC = 24'd3_000 (30.0 us lock/relock wait window)
      * QPLL_RETRY_COOLDOWN_CYC  = 24'd1_000 (10.0 us quiet cooldown window)
      * QPLL_LOCK_QUAL_CYC       = 8'd64     (640 ns hardware lock qualifier)
      * ETH_PHY_RST_PULSE_CYC    = 6'd32     (320 ns controlled PHY reset pulse)

Revision History:
  - Rev 1.0 (2026-11-10 KST) : Initial Batch 1B.6 Shared-QPLL0 hardware-mode
    startup, local FSO reset isolation, SFP2 LOS guard, and QPLL0 lock-loss
    timeout/cooldown/recovery self-checking verification testbench
    (tb_SDAOISL10Gto10G_top_Hardwaremode).
  - Rev 1.1 (2026-11-11 KST) : Scoped Phase 4 completion to Batch 1B physical
    QPLL0 + SFP1 PCS + SFP2 64B/66B recovery (~100 us total runtime, 200 us
    watchdog) with a fixed 10 us post-recovery observation window logging
    baseband frame re-alignment status as baseline evidence for Batch 2
    partial-frame FIFO/deframer flush.
  - Rev 1.2 (2026-11-11 KST) : Added 4.0 us (400-cycle @ 100 MHz) continuous
    SFP1 PCS block-lock stability qualification ('eth_steady_locked') in
    Phase 1 and Phase 4 so internal 10GBASE-R startup cable_pull/cable_unpull
    RX reset settling completes before Phase 2 isolation monitoring begins,
    and included '!eth_resetdone' in the Phase 2 glitch monitor.
  - Rev 1.3 (2026-11-11 KST) : [Batch 1B.7 Audit Closure - Strict Assertions & Transient Lock-Loss]
    1. Upgraded Phase 2 to sequential overlapping RX-then-TX reset injection
       (asserting TX reset while RX reset pulse is actively high), verifying
       both directional quiesce and exact pulse counts (1 RX pulse + 1 TX pulse).
    2. Added Phase 4 dedicated 10.0 ns transient shared_qpll0_lock drop test in
       full xsim with continuous event-driven readiness bounce monitoring to
       confirm zero premature gth_tx_ready/gth_rx_ready bounce prior to recovery.
    3. Added mandatory waveform pulse-width assertions requiring exact 320.0 ns
       for all controlled post-startup 'eth_reset' pulses and exact 160.0 ns for
       all 'fso_tx/rx_dp_rst_puls' pulses (logging cold POR hold separately).
    4. Upgraded isolation/stability monitors to explicit 4-state ('!==') and
       continuous event-sensitive checks so 'X'/'Z' values or sub-10ns glitches
       fail immediately, and refined Phase 3 LOS pin-isolation & post-recovery
       baseband observation reporting labels.
  - Rev 1.4 (2026-11-11 KST) : [Batch 1B.8 Final TB Verification Hardening & Report Polish]
    1. Upgraded Phase 2 healthy-direction readiness checks from single-point
       snapshots to continuous event-driven + 100 MHz 4-state window monitors
       ('mon_rx_rst_healthy_tx_win' across the entire RX reset window and
       'mon_tx_rst_healthy_rx_win' across the entire retained TX reset window).
    2. Strengthened recovery completion and Phase 4 bounce-gate qualification
       ('p2_hw_reinit_verified', 'p4_hw_reinit_verified', 'p5_hw_reinit_verified')
       to require completed reset pulses (rose then returned to 1'b0) and raw IP
       reset-done drop-and-reassertion ('gtwiz_reset_tx/rx_done_int', 'eth_resetdone')
       independently of FSM 'NORMAL' state alone, plus waveform verification that
       owner 'qpllreset' completes within the 320.0 ns post-'eth_reset' settle guard.
    3. Recorded actual 'qpll_retry_cnt' at the completion of Phase 4 into
       'p4_owner_retries_recorded' and printed the recorded register in the report.
    4. Updated Line 7 report note to "packet/ARQ recovery pending verification
       in Batch 2" per final Audit review.
===========================================================================
*/

module tb_SDAOISL10Gto10G_top_Hardwaremode ();

    // =========================================================================
    // 1. CLOCKS & SERIAL LOOPBACK WIRES (SFP1 Ch0 @ X1Y10, SFP2 Ch1 @ X1Y9)
    // =========================================================================
    reg        sys_clk_p    = 1'b0; // 200.0 MHz System Differential Clock (AK17/AK16)
    wire       sys_clk_n    = ~sys_clk_p;

    reg        fso_refclk_p = 1'b0; // 156.25 MHz Shared Bank 226 MGTREFCLK1 (T6/T5)
    wire       fso_refclk_n = ~fso_refclk_p;

    reg        mgtrefclk_p  = 1'b0; // Unused in SIM_MODE = 0
    wire       mgtrefclk_n  = ~mgtrefclk_p;

    wire [1:0] tx_disable;
    wire       fan;
    wire [3:0] TXP_OUT;
    wire [3:0] TXN_OUT;
    wire [3:0] RXP_IN = TXP_OUT;
    wire [3:0] RXN_IN = TXN_OUT;

    wire [31:0] tx_fso_data_out;
    wire        tx_fso_valid_out;
    wire [31:0] rx_fso_data_out;
    wire        rx_fso_valid_out;
    wire [7:0]  rx_dec_hdr_tdata;
    wire        rx_dec_hdr_tvalid;
    wire [31:0] rx_dec_pld_tdata;
    wire        rx_dec_pld_tvalid;
    wire [31:0] pc2_xgmii_txd;
    wire [3:0]  pc2_xgmii_txc;
    wire        rx_preamble_locked;
    wire        rx_block_locked;
    wire        gth_link_up;
    wire        eth_data_error_flag;

    always #2.5 sys_clk_p    = ~sys_clk_p;    // 200.00 MHz (5.000 ns)
    always #3.2 fso_refclk_p = ~fso_refclk_p; // 156.25 MHz (6.400 ns)
    always #3.2 mgtrefclk_p  = ~mgtrefclk_p;

    // =========================================================================
    // 2. DUT INSTANTIATION IN HARDWARE SHARED-QPLL0 MODE (SIM_MODE = 0)
    // =========================================================================
    SDAOISL10Gto10G_top #(
        .SIM_MODE                 (0),
        .ETH_SIM_SPEEDUP          (1'b1),
        .QPLL_STARTUP_TIMEOUT_CYC (24'd3_000),
        .QPLL_RETRY_COOLDOWN_CYC  (24'd1_000),
        .QPLL_LOCK_QUAL_CYC       (8'd64),
        .ETH_PHY_RST_PULSE_CYC    (6'd32)
    ) u_dut (
        .sys_clk_p           (sys_clk_p),
        .sys_clk_n           (sys_clk_n),
        .tx_disable          (tx_disable),
        .fso_refclk_n        (fso_refclk_n),
        .fso_refclk_p        (fso_refclk_p),
        .fan                 (fan),
        .mgtrefclk_n         (mgtrefclk_n),
        .mgtrefclk_p         (mgtrefclk_p),
        .RXN_IN              (RXN_IN),
        .RXP_IN              (RXP_IN),
        .TXN_OUT             (TXN_OUT),
        .TXP_OUT             (TXP_OUT),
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

    // Ensure a clean 0 -> 1 rising edge on sim_speedup_control after GSR (100 ns)
    // and 5-stage coreclk synchronizer flush so RXRESETTIME latches 1,515 cycles
    initial begin
        force u_dut.front_end_inst.sim_speedup_control = 1'b0;
        #400;
        release u_dut.front_end_inst.sim_speedup_control;
    end

    // =========================================================================
    // 3. WAVEFORM-READY HIERARCHICAL PROBES & STRICT ASSERTION MONITORS
    //    Note: Probes tap raw 4-state IP wires without artificial X-masking.
    // =========================================================================
    wire       clk_100m           = u_dut.clk_100M;
    wire       clk_rx0            = u_dut.rx0_clk;
    wire       shared_qpll0_lock  = u_dut.shared_qpll0_lock;
    wire       eth_reset          = u_dut.eth_reset;
    wire       eth_resetdone      = u_dut.eth_resetdone;
    wire       eth_txuserrdy      = u_dut.eth_txuserrdy;
    wire       eth_pcs_block_lock = u_dut.eth_core_status[0];
    wire       eth_dp_rst_n       = u_dut.eth_datapath_rst_n;
    wire       qpllreset_owner    = u_dut.front_end_inst.gen_hw_eth_phy_rx.physical_mac_rx_tx_inst.inst.qpllreset;

    wire [2:0] qpll_sup_state     = u_dut.gen_hw_supervisor_and_vio.qpll_sup_state;
    wire [3:0] qpll_retry_cnt     = u_dut.gen_hw_supervisor_and_vio.qpll_owner_retry_cnt;
    wire [2:0] fso_rec_state      = u_dut.fso_rec_state;
    wire [7:0] fso_retry_cnt      = u_dut.fso_rec_retry_cnt;
    wire       fso_gtpowergood    = u_dut.fso_gtpowergood;
    wire       gth_tx_ready       = u_dut.gth_tx_ready;
    wire       gth_rx_ready       = u_dut.gth_rx_ready;
    wire       fso_tx_dp_rst_puls = u_dut.u_fso_gth_core.gtwiz_reset_tx_dp_mux;
    wire       fso_rx_dp_rst_puls = u_dut.u_fso_gth_core.gtwiz_reset_rx_dp_mux;
    wire       fso_raw_tx_done    = u_dut.u_fso_gth_core.gtwiz_reset_tx_done_int;
    wire       fso_raw_rx_done    = u_dut.u_fso_gth_core.gtwiz_reset_rx_done_int;
    wire       fso_tx_quiesce     = u_dut.u_fso_gth_core.gen_hw_shared_qpll.fso_tx_quiesce;
    wire       fso_rx_quiesce     = u_dut.u_fso_gth_core.gen_hw_shared_qpll.fso_rx_quiesce;
    wire       fso_ext_tx_req_lat = u_dut.u_fso_gth_core.gen_hw_shared_qpll.ext_tx_req_lat;
    wire       fso_qpll_ok_sticky = u_dut.u_fso_gth_core.gen_hw_shared_qpll.qpll0_ok_sticky_100m;

    wire       rx_preamble_ev     = u_dut.sda_decoder_inst.u_core_rx.preamble_valid;
    wire [71:0]rx_preamble_word   = u_dut.sda_decoder_inst.u_core_rx.preamble_extracted;
    wire       rx_hdr_done_ev     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.hdr_check_done;
    wire       rx_hdr_crc_ok      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.hdr_crc_ok;

    // Steady-State SFP1 10GBASE-R Link Qualification Counter (400 cycles = 4.0 us):
    // Uses strict 4-state equality (===) so 'X' never counts as locked.
    reg  [8:0] eth_steady_cnt    = 9'd0;
    wire       eth_steady_locked = (eth_steady_cnt == 9'd400);

    always @(posedge clk_100m) begin
        if ((shared_qpll0_lock === 1'b1) && (eth_resetdone === 1'b1) &&
            (eth_txuserrdy === 1'b1) && (eth_dp_rst_n === 1'b1) &&
            (eth_pcs_block_lock === 1'b1)) begin
            if (eth_steady_cnt < 9'd400)
                eth_steady_cnt <= eth_steady_cnt + 9'd1;
        end else begin
            eth_steady_cnt <= 9'd0;
        end
    end

    // -------------------------------------------------------------------------
    // 3A. Exact Edge-Triggered Waveform Pulse-Width & Settle-Guard Assertions
    //     - Cold POR eth_reset is logged separately (unconstrained hold).
    //     - Every controlled post-startup eth_reset MUST equal 320.0 ns.
    //     - Every post-startup owner qpllreset MUST complete within <= 320.0 ns
    //       after eth_reset falls (verifying SDAOISL10Gto10G_top settle guard).
    //     - Every fso_tx_dp_rst_puls and fso_rx_dp_rst_puls MUST equal 160.0 ns.
    // -------------------------------------------------------------------------
    reg     phase1_startup_ok       = 1'b0;

    reg     eth_rst_is_high         = 1'b0;
    real    eth_rst_rise_ns         = 0.0;
    real    last_ctrl_eth_fall_ns   = 0.0;
    real    cold_por_eth_rst_ns     = 0.0;
    real    last_ctrl_eth_rst_ns    = 0.0;
    integer controlled_eth_rst_cnt  = 0;
    integer eth_rst_width_err       = 0;

    reg     qpll_rst_is_high        = 1'b0;
    real    qpll_rst_rise_ns        = 0.0;
    real    last_qpllreset_width_ns = 0.0;
    real    last_qpll_end_delay_ns  = 0.0;
    integer qpllreset_pulse_cnt     = 0;
    integer qpll_settle_guard_err   = 0;

    reg     fso_tx_dp_is_high       = 1'b0;
    real    fso_tx_dp_rise_ns       = 0.0;
    real    last_fso_tx_dp_ns       = 0.0;
    integer fso_tx_dp_pulse_cnt     = 0;

    reg     fso_rx_dp_is_high       = 1'b0;
    real    fso_rx_dp_rise_ns       = 0.0;
    real    last_fso_rx_dp_ns       = 0.0;
    integer fso_rx_dp_pulse_cnt     = 0;
    integer fso_dp_width_err        = 0;

    initial begin
        #0;
        if (eth_reset === 1'b1) begin
            eth_rst_is_high = 1'b1;
            eth_rst_rise_ns = 0.0;
        end
    end

    always @(eth_reset) begin
        if ((eth_reset === 1'b1) && !eth_rst_is_high) begin
            eth_rst_is_high <= 1'b1;
            eth_rst_rise_ns <= $realtime;
        end else if ((eth_reset === 1'b0) && eth_rst_is_high) begin
            eth_rst_is_high <= 1'b0;
            if (!phase1_startup_ok) begin
                cold_por_eth_rst_ns = $realtime - eth_rst_rise_ns;
                $display(" [%0.1f ns] [COLD POR LOG] Initial power-up eth_reset hold = %0.1f ns (includes MMCM/POR settle)",
                         $realtime, cold_por_eth_rst_ns);
            end else begin
                last_ctrl_eth_fall_ns  = $realtime;
                last_ctrl_eth_rst_ns   = $realtime - eth_rst_rise_ns;
                controlled_eth_rst_cnt = controlled_eth_rst_cnt + 1;
                $display(" [%0.1f ns] [WAVEFORM ASSERT] Controlled eth_reset pulse #%0d width = %0.1f ns (Target = 320.0 ns)",
                         $realtime, controlled_eth_rst_cnt, last_ctrl_eth_rst_ns);
                if ((last_ctrl_eth_rst_ns < 319.95) || (last_ctrl_eth_rst_ns > 320.05)) begin
                    eth_rst_width_err = eth_rst_width_err + 1;
                    $display(" [%0.1f ns] [ASSERT ERROR] Controlled eth_reset width %0.3f ns != 320.0 ns!",
                             $realtime, last_ctrl_eth_rst_ns);
                end
            end
        end else if (($realtime > 100.0) && ((eth_reset === 1'bx) || (eth_reset === 1'bz))) begin
            eth_rst_width_err = eth_rst_width_err + 1;
        end
    end

    always @(qpllreset_owner) begin
        if ((qpllreset_owner === 1'b1) && !qpll_rst_is_high) begin
            qpll_rst_is_high <= 1'b1;
            qpll_rst_rise_ns <= $realtime;
        end else if ((qpllreset_owner === 1'b0) && qpll_rst_is_high) begin
            qpll_rst_is_high        <= 1'b0;
            last_qpllreset_width_ns = $realtime - qpll_rst_rise_ns;
            qpllreset_pulse_cnt     = qpllreset_pulse_cnt + 1;
            if (!phase1_startup_ok) begin
                $display(" [%0.1f ns] [WAVEFORM MEASURE] Cold-startup owner qpllreset pulse #%0d width = %0.1f ns",
                         $realtime, qpllreset_pulse_cnt, last_qpllreset_width_ns);
            end else begin
                last_qpll_end_delay_ns = $realtime - last_ctrl_eth_fall_ns;
                $display(" [%0.1f ns] [WAVEFORM ASSERT] Internal owner qpllreset pulse #%0d width = %0.1f ns (window = +%0.1f .. +%0.1f ns post eth_reset; SettleGuard = 320.0 ns)",
                         $realtime, qpllreset_pulse_cnt, last_qpllreset_width_ns,
                         (qpll_rst_rise_ns - last_ctrl_eth_fall_ns), last_qpll_end_delay_ns);
                if (((qpll_rst_rise_ns - last_ctrl_eth_fall_ns) < 0.0) || (last_qpll_end_delay_ns > 320.0)) begin
                    qpll_settle_guard_err = qpll_settle_guard_err + 1;
                    $display(" [%0.1f ns] [ASSERT ERROR] Owner qpllreset exceeded 320.0 ns settle guard (%0.1f ns)!",
                             $realtime, last_qpll_end_delay_ns);
                end
            end
        end
    end

    always @(fso_tx_dp_rst_puls) begin
        if ((fso_tx_dp_rst_puls === 1'b1) && !fso_tx_dp_is_high) begin
            fso_tx_dp_is_high <= 1'b1;
            fso_tx_dp_rise_ns <= $realtime;
        end else if ((fso_tx_dp_rst_puls === 1'b0) && fso_tx_dp_is_high) begin
            fso_tx_dp_is_high   <= 1'b0;
            last_fso_tx_dp_ns   = $realtime - fso_tx_dp_rise_ns;
            fso_tx_dp_pulse_cnt = fso_tx_dp_pulse_cnt + 1;
            $display(" [%0.1f ns] [WAVEFORM ASSERT] FSO TX datapath reset pulse #%0d width = %0.1f ns (Target = 160.0 ns)",
                     $realtime, fso_tx_dp_pulse_cnt, last_fso_tx_dp_ns);
            if ((last_fso_tx_dp_ns < 159.95) || (last_fso_tx_dp_ns > 160.05)) begin
                fso_dp_width_err = fso_dp_width_err + 1;
                $display(" [%0.1f ns] [ASSERT ERROR] FSO TX DP reset width %0.3f ns != 160.0 ns!",
                         $realtime, last_fso_tx_dp_ns);
            end
        end else if (($realtime > 100.0) && ((fso_tx_dp_rst_puls === 1'bx) || (fso_tx_dp_rst_puls === 1'bz))) begin
            fso_dp_width_err = fso_dp_width_err + 1;
        end
    end

    always @(fso_rx_dp_rst_puls) begin
        if ((fso_rx_dp_rst_puls === 1'b1) && !fso_rx_dp_is_high) begin
            fso_rx_dp_is_high <= 1'b1;
            fso_rx_dp_rise_ns <= $realtime;
        end else if ((fso_rx_dp_rst_puls === 1'b0) && fso_rx_dp_is_high) begin
            fso_rx_dp_is_high   <= 1'b0;
            last_fso_rx_dp_ns   = $realtime - fso_rx_dp_rise_ns;
            fso_rx_dp_pulse_cnt = fso_rx_dp_pulse_cnt + 1;
            $display(" [%0.1f ns] [WAVEFORM ASSERT] FSO RX datapath reset pulse #%0d width = %0.1f ns (Target = 160.0 ns)",
                     $realtime, fso_rx_dp_pulse_cnt, last_fso_rx_dp_ns);
            if ((last_fso_rx_dp_ns < 159.95) || (last_fso_rx_dp_ns > 160.05)) begin
                fso_dp_width_err = fso_dp_width_err + 1;
                $display(" [%0.1f ns] [ASSERT ERROR] FSO RX DP reset width %0.3f ns != 160.0 ns!",
                         $realtime, last_fso_rx_dp_ns);
            end
        end else if (($realtime > 100.0) && ((fso_rx_dp_rst_puls === 1'bx) || (fso_rx_dp_rst_puls === 1'bz))) begin
            fso_dp_width_err = fso_dp_width_err + 1;
        end
    end

    // -------------------------------------------------------------------------
    // 3B. Continuous Healthy-Direction, Isolation & Independent Recovery Monitors
    // -------------------------------------------------------------------------
    reg     mon_fso_local_rst_window   = 1'b0;
    integer fso_local_isolation_err    = 0;

    // [Rev 1.4] Continuous healthy-direction monitors across opposite reset windows
    reg     mon_rx_rst_healthy_tx_win  = 1'b0;
    integer healthy_tx_during_rx_err   = 0;
    integer healthy_tx_mon_samples     = 0;

    reg     mon_tx_rst_healthy_rx_win  = 1'b0;
    integer healthy_rx_during_tx_err   = 0;
    integer healthy_rx_mon_samples     = 0;

    // [Rev 1.4] Phase 2 independent pulse-completion & raw reset_done trackers
    reg     p2_saw_rx_puls_rise        = 1'b0;
    reg     p2_saw_rx_puls_done        = 1'b0;
    reg     p2_saw_rx_done_low         = 1'b0;
    reg     p2_saw_tx_puls_rise        = 1'b0;
    reg     p2_saw_tx_puls_done        = 1'b0;
    reg     p2_saw_tx_done_low         = 1'b0;

    reg     mon_sfp2_los_window        = 1'b0;
    integer sfp2_los_isolation_err     = 0;

    // [Rev 1.4] Phase 4 independent pulse-completion & raw reset_done trackers
    reg     mon_transient_lock_window  = 1'b0;
    reg     p4_saw_ready_drop          = 1'b0;
    reg     p4_saw_eth_rst_rise        = 1'b0;
    reg     p4_saw_eth_rst_done        = 1'b0;
    reg     p4_saw_qpll_rst_rise       = 1'b0;
    reg     p4_saw_qpll_rst_done       = 1'b0;
    reg     p4_saw_eth_rstdone_low     = 1'b0;
    reg     p4_saw_tx_puls_rise        = 1'b0;
    reg     p4_saw_tx_puls_done        = 1'b0;
    reg     p4_saw_rx_puls_rise        = 1'b0;
    reg     p4_saw_rx_puls_done        = 1'b0;
    reg     p4_saw_tx_done_low         = 1'b0;
    reg     p4_saw_rx_done_low         = 1'b0;
    reg     p4_saw_fso_left_normal     = 1'b0;
    integer transient_ready_bounce_err = 0;

    // [Rev 1.4] Phase 5 independent post-cooldown pulse & raw reset_done trackers
    reg     mon_qpll_fault_window      = 1'b0;
    reg     saw_sup_pulse_rst          = 1'b0;
    reg     saw_sup_relock_wait        = 1'b0;
    reg     saw_sup_cooldown           = 1'b0;
    integer cooldown_eth_rst_err       = 0;
    reg     saw_fso_wait_qpll_state    = 1'b0;
    reg     p5_post_cd_eth_rst_rise    = 1'b0;
    reg     p5_post_cd_eth_rst_done    = 1'b0;
    reg     p5_post_cd_qpll_rst_rise   = 1'b0;
    reg     p5_post_cd_qpll_rst_done   = 1'b0;
    reg     p5_saw_eth_rstdone_low     = 1'b0;
    reg     p5_saw_tx_puls_rise        = 1'b0;
    reg     p5_saw_tx_puls_done        = 1'b0;
    reg     p5_saw_rx_puls_rise        = 1'b0;
    reg     p5_saw_rx_puls_done        = 1'b0;
    reg     p5_saw_tx_done_low         = 1'b0;
    reg     p5_saw_rx_done_low         = 1'b0;

    wire eth_qpll_4state_violation   = (shared_qpll0_lock   !== 1'b1) ||
                                       (eth_reset           !== 1'b0) ||
                                       (qpllreset_owner     !== 1'b0) ||
                                       (eth_resetdone       !== 1'b1) ||
                                       (eth_pcs_block_lock  !== 1'b1) ||
                                       (eth_dp_rst_n        !== 1'b1);

    wire healthy_tx_4state_violation = (gth_tx_ready        !== 1'b1) ||
                                       (fso_tx_quiesce      !== 1'b0) ||
                                       (fso_raw_tx_done     !== 1'b1) ||
                                       (fso_tx_dp_rst_puls  !== 1'b0);

    wire healthy_rx_4state_violation = (gth_rx_ready        !== 1'b1) ||
                                       (fso_rx_quiesce      !== 1'b0) ||
                                       (fso_raw_rx_done     !== 1'b1) ||
                                       (fso_rx_dp_rst_puls  !== 1'b0);

    // Continuous event-driven glitch & X detector on Shared QPLL0 / SFP1 Ethernet
    always @(shared_qpll0_lock or eth_reset or qpllreset_owner or
             eth_resetdone or eth_pcs_block_lock or eth_dp_rst_n or qpll_sup_state) begin
        if (mon_fso_local_rst_window && eth_qpll_4state_violation)
            fso_local_isolation_err = fso_local_isolation_err + 1;

        if (mon_sfp2_los_window && (eth_qpll_4state_violation || (qpll_sup_state !== 3'd2)))
            sfp2_los_isolation_err = sfp2_los_isolation_err + 1;
    end

    // [Rev 1.4] Continuous 1 ps event-driven healthy-TX readiness monitor during RX reset
    always @(gth_tx_ready or fso_tx_quiesce or fso_raw_tx_done or fso_tx_dp_rst_puls) begin
        if (mon_rx_rst_healthy_tx_win && healthy_tx_4state_violation) begin
            healthy_tx_during_rx_err = healthy_tx_during_rx_err + 1;
            $display(" [%0.3f ns] [ASSERT ERROR] Healthy TX disturbed during RX reset! tx_rdy=%b tx_quiesce=%b raw_tx_done=%b tx_puls=%b",
                     $realtime, gth_tx_ready, fso_tx_quiesce, fso_raw_tx_done, fso_tx_dp_rst_puls);
        end
    end

    // [Rev 1.4] Continuous 1 ps event-driven healthy-RX readiness monitor during TX reset
    always @(gth_rx_ready or fso_rx_quiesce or fso_raw_rx_done or fso_rx_dp_rst_puls) begin
        if (mon_tx_rst_healthy_rx_win && healthy_rx_4state_violation) begin
            healthy_rx_during_tx_err = healthy_rx_during_tx_err + 1;
            $display(" [%0.3f ns] [ASSERT ERROR] Healthy RX disturbed during TX reset! rx_rdy=%b rx_quiesce=%b raw_rx_done=%b rx_puls=%b",
                     $realtime, gth_rx_ready, fso_rx_quiesce, fso_raw_rx_done, fso_rx_dp_rst_puls);
        end
    end

    // [Rev 1.4] Phase 2 independent pulse-finished & raw reset_done milestone tracker
    always @(fso_rx_dp_rst_puls or fso_raw_rx_done or fso_tx_dp_rst_puls or fso_raw_tx_done) begin
        if (mon_fso_local_rst_window) begin
            if (fso_rx_dp_rst_puls === 1'b1)                        p2_saw_rx_puls_rise = 1'b1;
            if (p2_saw_rx_puls_rise && (fso_rx_dp_rst_puls === 1'b0)) p2_saw_rx_puls_done = 1'b1;
            if (p2_saw_rx_puls_rise && (fso_raw_rx_done    === 1'b0)) p2_saw_rx_done_low  = 1'b1;

            if (fso_tx_dp_rst_puls === 1'b1)                        p2_saw_tx_puls_rise = 1'b1;
            if (p2_saw_tx_puls_rise && (fso_tx_dp_rst_puls === 1'b0)) p2_saw_tx_puls_done = 1'b1;
            if (p2_saw_tx_puls_rise && (fso_raw_tx_done    === 1'b0)) p2_saw_tx_done_low  = 1'b1;
        end
    end

    wire p2_rx_hw_reinit_verified = p2_saw_rx_puls_done && (fso_rx_dp_rst_puls === 1'b0) &&
                                    p2_saw_rx_done_low  && (fso_raw_rx_done    === 1'b1);

    wire p2_hw_reinit_verified    = p2_rx_hw_reinit_verified &&
                                    p2_saw_tx_puls_done && (fso_tx_dp_rst_puls === 1'b0) &&
                                    p2_saw_tx_done_low  && (fso_raw_tx_done    === 1'b1) &&
                                    (gth_tx_ready === 1'b1) && (gth_rx_ready   === 1'b1);

    // [Rev 1.4] Phase 4 independent hardware recovery proof & bounce-monitor gate:
    // Requires completed eth_reset + qpllreset + QPLL0 re-lock + completed FSO TX/RX
    // pulses (returned to 1'b0) + raw gtwiz_reset_tx/rx_done drop-and-reassertion,
    // preventing a premature FSM jump to NORMAL from masking a readiness bounce.
    always @(eth_reset or qpllreset_owner or eth_resetdone or fso_rec_state or
             fso_tx_dp_rst_puls or fso_rx_dp_rst_puls or fso_raw_tx_done or fso_raw_rx_done) begin
        if (mon_transient_lock_window) begin
            if (eth_reset === 1'b1)                                     p4_saw_eth_rst_rise  = 1'b1;
            if (p4_saw_eth_rst_rise  && (eth_reset === 1'b0))           p4_saw_eth_rst_done  = 1'b1;
            if (qpllreset_owner === 1'b1)                               p4_saw_qpll_rst_rise = 1'b1;
            if (p4_saw_qpll_rst_rise && (qpllreset_owner === 1'b0))     p4_saw_qpll_rst_done = 1'b1;
            if (p4_saw_eth_rst_rise  && (eth_resetdone === 1'b0))       p4_saw_eth_rstdone_low = 1'b1;

            if (fso_rec_state !== 3'd2)                                 p4_saw_fso_left_normal = 1'b1;

            if (p4_saw_qpll_rst_done && (shared_qpll0_lock === 1'b1)) begin
                if (fso_tx_dp_rst_puls === 1'b1)                        p4_saw_tx_puls_rise = 1'b1;
                if (p4_saw_tx_puls_rise && (fso_tx_dp_rst_puls === 1'b0)) p4_saw_tx_puls_done = 1'b1;
                if (fso_rx_dp_rst_puls === 1'b1)                        p4_saw_rx_puls_rise = 1'b1;
                if (p4_saw_rx_puls_rise && (fso_rx_dp_rst_puls === 1'b0)) p4_saw_rx_puls_done = 1'b1;
                if (p4_saw_tx_puls_rise && (fso_raw_tx_done === 1'b0))  p4_saw_tx_done_low  = 1'b1;
                if (p4_saw_rx_puls_rise && (fso_raw_rx_done === 1'b0))  p4_saw_rx_done_low  = 1'b1;
            end
        end
    end

    wire p4_fso_hw_reinit_verified = p4_saw_eth_rst_done  &&
                                     p4_saw_qpll_rst_done &&
                                     (shared_qpll0_lock   === 1'b1) &&
                                     p4_saw_tx_puls_done  &&
                                     p4_saw_rx_puls_done  &&
                                     (fso_tx_dp_rst_puls  === 1'b0) &&
                                     (fso_rx_dp_rst_puls  === 1'b0) &&
                                     p4_saw_tx_done_low   &&
                                     p4_saw_rx_done_low   &&
                                     (fso_raw_tx_done     === 1'b1) &&
                                     (fso_raw_rx_done     === 1'b1);

    wire p4_hw_reinit_verified     = p4_fso_hw_reinit_verified &&
                                     p4_saw_eth_rstdone_low    &&
                                     (eth_resetdone === 1'b1);

    wire p4_recovery_complete_gate = p4_fso_hw_reinit_verified && (fso_rec_state === 3'd2);

    always @(fso_rec_state) begin
        if (mon_transient_lock_window && p4_saw_fso_left_normal &&
            (fso_rec_state === 3'd2) && !p4_fso_hw_reinit_verified) begin
            transient_ready_bounce_err = transient_ready_bounce_err + 1;
            $display(" [%0.3f ns] [ASSERT ERROR] FSO FSM returned to NORMAL before pulses & raw reset_done completed!",
                     $realtime);
        end
    end

    always @(gth_tx_ready or gth_rx_ready) begin
        if (mon_transient_lock_window && p4_saw_ready_drop && !p4_recovery_complete_gate) begin
            if ((gth_tx_ready !== 1'b0) || (gth_rx_ready !== 1'b0)) begin
                transient_ready_bounce_err = transient_ready_bounce_err + 1;
                $display(" [%0.3f ns] [ASSERT ERROR] Premature ready bounce/X during transient lock-loss! tx_rdy=%b rx_rdy=%b hw_verified=%b fso_state=%0d",
                         $realtime, gth_tx_ready, gth_rx_ready, p4_fso_hw_reinit_verified, fso_rec_state);
            end
        end
    end

    // [Rev 1.4] Phase 5 independent post-cooldown pulse-completion & raw reset_done tracker
    always @(eth_reset or qpllreset_owner or eth_resetdone or
             fso_tx_dp_rst_puls or fso_rx_dp_rst_puls or fso_raw_tx_done or fso_raw_rx_done) begin
        if (mon_qpll_fault_window) begin
            if (eth_resetdone === 1'b0) p5_saw_eth_rstdone_low = 1'b1;

            if (saw_sup_cooldown) begin
                if (eth_reset === 1'b1)                                         p5_post_cd_eth_rst_rise  = 1'b1;
                if (p5_post_cd_eth_rst_rise  && (eth_reset === 1'b0))           p5_post_cd_eth_rst_done  = 1'b1;
                if (p5_post_cd_eth_rst_rise  && (qpllreset_owner === 1'b1))     p5_post_cd_qpll_rst_rise = 1'b1;
                if (p5_post_cd_qpll_rst_rise && (qpllreset_owner === 1'b0))     p5_post_cd_qpll_rst_done = 1'b1;

                if (p5_post_cd_qpll_rst_done && (shared_qpll0_lock === 1'b1)) begin
                    if (fso_tx_dp_rst_puls === 1'b1)                            p5_saw_tx_puls_rise = 1'b1;
                    if (p5_saw_tx_puls_rise && (fso_tx_dp_rst_puls === 1'b0))   p5_saw_tx_puls_done = 1'b1;
                    if (fso_rx_dp_rst_puls === 1'b1)                            p5_saw_rx_puls_rise = 1'b1;
                    if (p5_saw_rx_puls_rise && (fso_rx_dp_rst_puls === 1'b0))   p5_saw_rx_puls_done = 1'b1;
                    if (p5_saw_tx_puls_rise && (fso_raw_tx_done === 1'b0))      p5_saw_tx_done_low  = 1'b1;
                    if (p5_saw_rx_puls_rise && (fso_raw_rx_done === 1'b0))      p5_saw_rx_done_low  = 1'b1;
                end
            end
        end
    end

    wire p5_hw_reinit_verified = p5_post_cd_eth_rst_done  &&
                                 p5_post_cd_qpll_rst_done &&
                                 (shared_qpll0_lock === 1'b1) &&
                                 p5_saw_eth_rstdone_low   &&
                                 (eth_resetdone     === 1'b1) &&
                                 p5_saw_tx_puls_done      &&
                                 p5_saw_rx_puls_done      &&
                                 (fso_tx_dp_rst_puls === 1'b0) &&
                                 (fso_rx_dp_rst_puls === 1'b0) &&
                                 p5_saw_tx_done_low       &&
                                 p5_saw_rx_done_low       &&
                                 (fso_raw_tx_done   === 1'b1) &&
                                 (fso_raw_rx_done   === 1'b1);

    always @(posedge clk_100m) begin
        if (mon_fso_local_rst_window && eth_qpll_4state_violation)
            fso_local_isolation_err = fso_local_isolation_err + 1;

        if (mon_rx_rst_healthy_tx_win) begin
            healthy_tx_mon_samples = healthy_tx_mon_samples + 1;
            if (healthy_tx_4state_violation)
                healthy_tx_during_rx_err = healthy_tx_during_rx_err + 1;
        end

        if (mon_tx_rst_healthy_rx_win) begin
            healthy_rx_mon_samples = healthy_rx_mon_samples + 1;
            if (healthy_rx_4state_violation)
                healthy_rx_during_tx_err = healthy_rx_during_tx_err + 1;
        end

        if (mon_sfp2_los_window && (eth_qpll_4state_violation || (qpll_sup_state !== 3'd2)))
            sfp2_los_isolation_err = sfp2_los_isolation_err + 1;

        if (mon_transient_lock_window && p4_saw_ready_drop && !p4_recovery_complete_gate) begin
            if ((gth_tx_ready !== 1'b0) || (gth_rx_ready !== 1'b0))
                transient_ready_bounce_err = transient_ready_bounce_err + 1;
        end

        if (mon_qpll_fault_window) begin
            if (qpll_sup_state === 3'd3) saw_sup_pulse_rst       <= 1'b1;
            if (qpll_sup_state === 3'd4) saw_sup_relock_wait     <= 1'b1;
            if (qpll_sup_state === 3'd5) begin
                saw_sup_cooldown <= 1'b1;
                if (eth_reset !== 1'b0) cooldown_eth_rst_err <= cooldown_eth_rst_err + 1;
            end
            if (fso_rec_state === 3'd3)  saw_fso_wait_qpll_state <= 1'b1;
        end
    end

    // Cold-startup & post-fault SDA baseband observation counters (informational only)
    integer startup_hdr_ok_cnt    = 0;
    reg     count_post_rec_frames = 1'b0;
    integer post_rec_preamble_cnt = 0;
    integer post_rec_hdr_ok_cnt   = 0;

    always @(posedge clk_rx0) begin
        if (!mon_fso_local_rst_window && !mon_transient_lock_window &&
            !mon_qpll_fault_window && !count_post_rec_frames) begin
            if ((rx_hdr_done_ev === 1'b1) && (rx_hdr_crc_ok === 1'b1))
                startup_hdr_ok_cnt <= startup_hdr_ok_cnt + 1;
        end
        if (count_post_rec_frames) begin
            if ((rx_preamble_ev === 1'b1) && (rx_preamble_word === 72'h77AD_5B58_4364_1E2E_26))
                post_rec_preamble_cnt <= post_rec_preamble_cnt + 1;
            if ((rx_hdr_done_ev === 1'b1) && (rx_hdr_crc_ok === 1'b1))
                post_rec_hdr_ok_cnt <= post_rec_hdr_ok_cnt + 1;
        end
    end

    // Global Simulation Watchdog (300 us = 300,000 ns)
    initial begin
        #300_000;
        $fatal(1, "[WATCHDOG FATAL] Shared-QPLL0 HW-Mode simulation timed out at 300 us!");
    end

    // =========================================================================
    // 4. MAIN 5-PHASE SHARED-QPLL0 VERIFICATION SEQUENCE (~128 us TOTAL)
    // =========================================================================
    reg       phase2_fso_iso_ok         = 1'b0;
    reg       phase3_los_iso_ok         = 1'b0;
    reg       phase4_transient_ok       = 1'b0;
    reg       phase5_recovery_ok        = 1'b0;
    reg       pulse_width_assert_ok     = 1'b0;

    reg [3:0] p4_owner_retries_recorded = 4'd0;
    reg       overlap_tx_latched_ok     = 1'b0;
    integer   p2_rx_dp_pulses           = 0;
    integer   p2_tx_dp_pulses           = 0;
    integer   p2_rx_base                = 0;
    integer   p2_tx_base                = 0;

    initial begin
        $display("\n================================================================================");
        $display(" STARTING tb_SDAOISL10Gto10G_top_Hardwaremode VERIFICATION (SIM_MODE = 0, REV 1.4)");
        $display(" -> SFP1 (X1Y10) : Eth_10G_PCS_PMA_RX_TX (GTHE3_COMMON_X1Y2 Owner)");
        $display(" -> SFP2 (X1Y9)  : gth_fso_64b66b (Shared QPLL0 Consumer + PG182 Supervisor)");
        $display("================================================================================\n");

        // ---------------------------------------------------------------------
        // PHASE 1: COLD STARTUP (Shared QPLL0 + Both Channels Settled Steady)
        // ---------------------------------------------------------------------
        wait(u_dut.clk_wiz_locked === 1'b1);
        $display(" [%0.1f ns] [PHASE 1] MMCM Locked (clk_100M & clk_logic active).", $realtime);

        wait(shared_qpll0_lock === 1'b1 && qpll_sup_state === 3'd2);
        $display(" [%0.1f ns] [PHASE 1] Shared QPLL0 Locked & Owner Supervisor entered QPLL_SUP_NORMAL (2).", $realtime);

        wait(eth_steady_locked === 1'b1);
        $display(" [%0.1f ns] [PHASE 1] SFP1 10GBASE-R Ethernet PHY Settled in Steady PCS Block Lock (>=4.0 us continuous)!", $realtime);

        wait(fso_gtpowergood === 1'b1 && gth_link_up === 1'b1 && fso_rec_state === 3'd2 &&
             rx_block_locked === 1'b1 && rx_preamble_locked === 1'b1 && startup_hdr_ok_cnt >= 1);
        $display(" [%0.1f ns] [PHASE 1] SFP2 FSO GTH Ready, 64B/66B Locked & Initial SDA Frame CRC-16 Verified!", $realtime);

        phase1_startup_ok = 1'b1;
        #1_000;

        // ---------------------------------------------------------------------
        // PHASE 2: OVERLAPPING RX-THEN-TX LOCAL FSO RESET & CONTINUOUS QUIESCE
        // ---------------------------------------------------------------------
        $display("\n [%0.1f ns] [PHASE 2] Step 2A: Enabling continuous healthy-TX monitor & requesting RX-only FSO reset...", $realtime);
        p2_rx_base                = fso_rx_dp_pulse_cnt;
        p2_tx_base                = fso_tx_dp_pulse_cnt;
        p2_saw_rx_puls_rise       = 1'b0;
        p2_saw_rx_puls_done       = 1'b0;
        p2_saw_rx_done_low        = 1'b0;
        p2_saw_tx_puls_rise       = 1'b0;
        p2_saw_tx_puls_done       = 1'b0;
        p2_saw_tx_done_low        = 1'b0;
        healthy_tx_during_rx_err  = 0;
        healthy_tx_mon_samples    = 0;
        healthy_rx_during_tx_err  = 0;
        healthy_rx_mon_samples    = 0;

        mon_fso_local_rst_window  = 1'b1;
        mon_rx_rst_healthy_tx_win = 1'b1;

        // Step 2A: Assert RX-only reset first (TX kept 0)
        @(posedge clk_100m);
        force u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw = 1'b1;

        // Wait until RX reset pulse is actively high
        wait(fso_rx_dp_rst_puls === 1'b1);
        #1.0;

        // Step 2B: Inject TX reset WHILE fso_rx_dp_rst_puls is still actively high!
        @(posedge clk_100m);
        force u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw = 1'b1;
        repeat (5) @(posedge clk_100m);
        #1.0;
        overlap_tx_latched_ok = (fso_rx_dp_rst_puls === 1'b1) && (fso_ext_tx_req_lat === 1'b1);
        $display(" [%0.1f ns] [PHASE 2] Overlapping TX request latched during active RX pulse (rx_puls=%b, tx_req_lat=%b -> OK=%0b).",
                 $realtime, fso_rx_dp_rst_puls, fso_ext_tx_req_lat, overlap_tx_latched_ok);

        release u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw;
        release u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw;

        // Keep healthy-TX monitor ON until RX reset pulse & raw rx_done & gth_rx_ready fully complete
        // (~5 ns before next clk_100m edge launches retained TX quiesce), then hand off to healthy-RX monitor!
        wait(p2_rx_hw_reinit_verified && (fso_rx_quiesce === 1'b0) && (gth_rx_ready === 1'b1));
        mon_rx_rst_healthy_tx_win = 1'b0;
        mon_tx_rst_healthy_rx_win = 1'b1;
        $display(" [%0.1f ns] [PHASE 2] RX reset finished (HealthyTX_Err=%0d over %0d samples); continuous healthy-RX monitor armed for retained TX reset.",
                 $realtime, healthy_tx_during_rx_err, healthy_tx_mon_samples);

        // Wait for retained TX reset pulse to launch, complete, re-assert raw tx_done, and re-lock 64B/66B
        wait(fso_tx_dp_rst_puls === 1'b1);
        wait(fso_tx_dp_rst_puls === 1'b0);
        wait(p2_hw_reinit_verified && (gth_link_up === 1'b1) &&
             (fso_rec_state === 3'd2) && (rx_block_locked === 1'b1));
        repeat (100) @(posedge clk_100m);
        mon_tx_rst_healthy_rx_win = 1'b0;
        mon_fso_local_rst_window  = 1'b0;

        p2_rx_dp_pulses   = fso_rx_dp_pulse_cnt - p2_rx_base;
        p2_tx_dp_pulses   = fso_tx_dp_pulse_cnt - p2_tx_base;
        phase2_fso_iso_ok = (p2_rx_dp_pulses == 1) && (p2_tx_dp_pulses == 1) &&
                            overlap_tx_latched_ok && p2_hw_reinit_verified &&
                            (healthy_tx_mon_samples > 20) && (healthy_rx_mon_samples > 20) &&
                            (healthy_tx_during_rx_err == 0) && (healthy_rx_during_tx_err == 0) &&
                            (fso_local_isolation_err == 0);
        $display(" [%0.1f ns] [PHASE 2] Overlapping RX->TX Reset Complete! rx_pulses=%0d tx_pulses=%0d | HealthyTX_Err=%0d (%0d cyc) | HealthyRX_Err=%0d (%0d cyc) | Iso4StateErr=%0d",
                 $realtime, p2_rx_dp_pulses, p2_tx_dp_pulses,
                 healthy_tx_during_rx_err, healthy_tx_mon_samples,
                 healthy_rx_during_tx_err, healthy_rx_mon_samples, fso_local_isolation_err);

        // ---------------------------------------------------------------------
        // PHASE 3: SFP2 LOS PIN STATUS ISOLATION TEST
        //          (Serial loopback stays active; optical stream break deferred)
        // ---------------------------------------------------------------------
        $display("\n [%0.1f ns] [PHASE 3] Asserting SFP2 LOS status pin (sfp_loss_in[1]=1) for 2.0 us (status-isolation check)...", $realtime);
        mon_sfp2_los_window = 1'b1;
        force u_dut.sfp_loss_in = 2'b10;
        #2_000;
        release u_dut.sfp_loss_in;
        repeat (50) @(posedge clk_100m);
        mon_sfp2_los_window = 1'b0;

        phase3_los_iso_ok = (sfp2_los_isolation_err == 0);
        $display(" [%0.1f ns] [PHASE 3] SFP2 LOS Pin Status Isolation Verified! 4-State Violations=%0d.",
                 $realtime, sfp2_los_isolation_err);

        // ---------------------------------------------------------------------
        // PHASE 4: TRANSIENT 10.0 ns SHARED QPLL0 LOCK-LOSS & ZERO READY BOUNCE
        // ---------------------------------------------------------------------
        $display("\n [%0.1f ns] [PHASE 4] Injecting transient 10.0 ns Shared QPLL0 lock drop (verifying 0 ps readiness bounce)...", $realtime);
        @(posedge clk_100m);
        #2.0; // Offset 2.0 ns from clk_100m posedge so lock returns high before 2-FF sync settles
        p4_saw_ready_drop          = 1'b0;
        p4_saw_eth_rst_rise        = 1'b0;
        p4_saw_eth_rst_done        = 1'b0;
        p4_saw_qpll_rst_rise       = 1'b0;
        p4_saw_qpll_rst_done       = 1'b0;
        p4_saw_eth_rstdone_low    = 1'b0;
        p4_saw_tx_puls_rise        = 1'b0;
        p4_saw_tx_puls_done        = 1'b0;
        p4_saw_rx_puls_rise        = 1'b0;
        p4_saw_rx_puls_done        = 1'b0;
        p4_saw_tx_done_low         = 1'b0;
        p4_saw_rx_done_low         = 1'b0;
        p4_saw_fso_left_normal     = 1'b0;
        transient_ready_bounce_err = 0;
        mon_transient_lock_window  = 1'b1;

        force u_dut.shared_qpll0_lock = 1'b0;
        #1.0;
        if ((gth_tx_ready === 1'b0) && (gth_rx_ready === 1'b0) && (fso_qpll_ok_sticky === 1'b0)) begin
            p4_saw_ready_drop = 1'b1;
        end
        #9.0; // Total transient lock-low duration = exact 10.0 ns
        release u_dut.shared_qpll0_lock;
        $display(" [%0.1f ns] [PHASE 4] Released 10.0 ns transient glitch (shared_qpll0_lock=%b, sticky=%b, tx_rdy=%b, rx_rdy=%b).",
                 $realtime, shared_qpll0_lock, fso_qpll_ok_sticky, gth_tx_ready, gth_rx_ready);

        // Wait for independent hardware proof (pulses finished + raw reset_dones re-asserted) & steady locks
        wait(p4_saw_qpll_rst_done === 1'b1);
        wait(shared_qpll0_lock === 1'b1 && qpll_sup_state === 3'd2);
        wait(eth_steady_locked === 1'b1);
        wait(p4_hw_reinit_verified && (gth_link_up === 1'b1) &&
             (fso_rec_state === 3'd2) && (rx_block_locked === 1'b1));
        mon_transient_lock_window = 1'b0;

        // [Rev 1.4] Capture actual Phase 4 retry count register for reporting & assertion
        p4_owner_retries_recorded = qpll_retry_cnt;

        phase4_transient_ok = p4_saw_ready_drop && p4_hw_reinit_verified &&
                              (transient_ready_bounce_err == 0) &&
                              (p4_owner_retries_recorded === 4'd1) &&
                              eth_steady_locked && (gth_link_up === 1'b1) &&
                              (rx_block_locked === 1'b1);
        $display(" [%0.1f ns] [PHASE 4] 10.0 ns Transient Lock-Loss Recovered! ReadyBounceErr=%0d | HW_ReinitVerified=%0b | RecordedRetriesAfterP4=%0d",
                 $realtime, transient_ready_bounce_err, p4_hw_reinit_verified, p4_owner_retries_recorded);

        // ---------------------------------------------------------------------
        // PHASE 5: SUSTAINED SHARED QPLL0 LOCK-LOSS, TIMEOUT/COOLDOWN & RECOVERY
        // ---------------------------------------------------------------------
        $display("\n [%0.1f ns] [PHASE 5] Injecting sustained Shared QPLL0 lock loss (testing Timeout -> Cooldown -> Retry Recovery)...", $realtime);
        p5_post_cd_eth_rst_rise  = 1'b0;
        p5_post_cd_eth_rst_done  = 1'b0;
        p5_post_cd_qpll_rst_rise = 1'b0;
        p5_post_cd_qpll_rst_done = 1'b0;
        p5_saw_eth_rstdone_low   = 1'b0;
        p5_saw_tx_puls_rise      = 1'b0;
        p5_saw_tx_puls_done      = 1'b0;
        p5_saw_rx_puls_rise      = 1'b0;
        p5_saw_rx_puls_done      = 1'b0;
        p5_saw_tx_done_low       = 1'b0;
        p5_saw_rx_done_low       = 1'b0;
        mon_qpll_fault_window    = 1'b1;

        force u_dut.shared_qpll0_lock = 1'b0;

        wait(gth_tx_ready === 1'b0 && gth_rx_ready === 1'b0 && fso_rec_state === 3'd3);
        $display(" [%0.1f ns] [PHASE 5] FSO immediately gated gth_tx/rx_ready=0 and entered FSO_ST_WAIT_QPLL_LOCK (3).", $realtime);

        wait(qpll_sup_state === 3'd5);
        $display(" [%0.1f ns] [PHASE 5] Owner Supervisor timed out cleanly into QPLL_SUP_COOLDOWN (5) (no reset oscillation).", $realtime);

        wait(qpll_sup_state === 3'd3 && eth_reset === 1'b1);
        $display(" [%0.1f ns] [PHASE 5] Cooldown completed -> Controlled eth_reset #%0d asserted; releasing fault on qpllreset...",
                 $realtime, qpll_retry_cnt);

        wait(qpllreset_owner === 1'b1);
        #50;
        release u_dut.shared_qpll0_lock;

        wait(shared_qpll0_lock === 1'b1 && qpll_sup_state === 3'd2);
        $display(" [%0.1f ns] [PHASE 5] Shared QPLL0 Re-Locked & Owner Supervisor returned to QPLL_SUP_NORMAL (2)!", $realtime);

        wait(eth_steady_locked === 1'b1);
        $display(" [%0.1f ns] [PHASE 5] SFP1 10GBASE-R Ethernet PHY & Steady PCS Block Lock Restored (eth_resetdone=%b)!",
                 $realtime, eth_resetdone);

        wait(p5_hw_reinit_verified && (gth_link_up === 1'b1) &&
             (fso_rec_state === 3'd2) && (rx_block_locked === 1'b1));
        $display(" [%0.1f ns] [PHASE 5] SFP2 FSO Datapath Re-Initialized (HW_ReinitVerified=%0b, raw_tx/rx_done=%b/%b) & 64B/66B Re-Locked!",
                 $realtime, p5_hw_reinit_verified, fso_raw_tx_done, fso_raw_rx_done);

        // Informational 10 us post-recovery observation window (Batch 2 scope pending)
        count_post_rec_frames = 1'b1;
        #10_000;
        count_post_rec_frames = 1'b0;
        mon_qpll_fault_window = 1'b0;

        phase5_recovery_ok    = saw_sup_pulse_rst && saw_sup_relock_wait && saw_sup_cooldown &&
                                (cooldown_eth_rst_err == 0) && saw_fso_wait_qpll_state &&
                                p5_hw_reinit_verified && (qpll_retry_cnt === 4'd3) &&
                                (shared_qpll0_lock === 1'b1) && eth_steady_locked &&
                                (gth_link_up === 1'b1) && (rx_block_locked === 1'b1);

        pulse_width_assert_ok = (controlled_eth_rst_cnt == 3) && (eth_rst_width_err == 0) &&
                                (qpll_settle_guard_err == 0) &&
                                (fso_tx_dp_pulse_cnt == 3) && (fso_rx_dp_pulse_cnt == 3) &&
                                (fso_dp_width_err == 0);

        // =====================================================================
        // 5. FINAL SHARED-QPLL0 HARDWARE-MODE REPORT (BATCH 1B.8 FINAL FREEZE)
        // =====================================================================
        $display("\n================================================================================");
        $display(" tb_SDAOISL10Gto10G_top_Hardwaremode (SIM_MODE=0, REV 1.4) VERIFICATION REPORT");
        $display("================================================================================");
        $display(" 1. Phase 1 Cold Startup             : PASS=%0b | qpll_lock=%0b | eth_steady=%0b | fso_link_up=%0b | StartupHdrOK=%0d",
                 phase1_startup_ok, shared_qpll0_lock, eth_steady_locked, gth_link_up, startup_hdr_ok_cnt);
        $display(" 2. Phase 2 RX->TX Overlap & Quiesce : PASS=%0b | rx_pulses=%0d tx_pulses=%0d | ContHealthyErr(TX=%0d/%0dcyc, RX=%0d/%0dcyc) | 4StateErr=%0d",
                 phase2_fso_iso_ok, p2_rx_dp_pulses, p2_tx_dp_pulses,
                 healthy_tx_during_rx_err, healthy_tx_mon_samples,
                 healthy_rx_during_tx_err, healthy_rx_mon_samples, fso_local_isolation_err);
        $display(" 3. Phase 3 SFP2 LOS Pin Isolation   : PASS=%0b | 4StateViolations=%0d (status-pin check; serial loopback active)",
                 phase3_los_iso_ok, sfp2_los_isolation_err);
        $display(" 4. Phase 4 10ns Transient Lock-Loss : PASS=%0b | ReadyBounceErr=%0d | HW_ReinitOK=%0b | OwnerRetriesAfterP4=%0d",
                 phase4_transient_ok, transient_ready_bounce_err, p4_hw_reinit_verified, p4_owner_retries_recorded);
        $display(" 5. Phase 5 Sustained Loss/Cooldown  : PASS=%0b | CooldownSeen=%0b (OscErr=%0d) | HW_ReinitOK=%0b | TotalOwnerRetries=%0d | SFP1_PCS=%0b | SFP2_64B66B=%0b",
                 phase5_recovery_ok, saw_sup_cooldown, cooldown_eth_rst_err, p5_hw_reinit_verified, qpll_retry_cnt, eth_pcs_block_lock, rx_block_locked);
        $display(" 6. Pulse & Settle-Guard Assertions  : PASS=%0b | CtrlEthRst=%0.1f ns (%0d pulses, Err=%0d) | FSO_DP(TX=%0.1f ns, RX=%0.1f ns, Err=%0d) | Helper_qpllreset=%0.1f ns (End@+%0.1f ns <= 320ns Guard, Err=%0d | ColdPOR=%0.1f ns)",
                 pulse_width_assert_ok, last_ctrl_eth_rst_ns, controlled_eth_rst_cnt, eth_rst_width_err,
                 last_fso_tx_dp_ns, last_fso_rx_dp_ns, fso_dp_width_err,
                 last_qpllreset_width_ns, last_qpll_end_delay_ns, qpll_settle_guard_err, cold_por_eth_rst_ns);
        $display(" 7. Post-Recovery 10us Observation   : PreambleEv=%0d | HdrCRCOK=%0d | EndPreambleLock=%0b (Informational; packet/ARQ recovery pending verification in Batch 2)",
                 post_rec_preamble_cnt, post_rec_hdr_ok_cnt, rx_preamble_locked);

        if (phase1_startup_ok && phase2_fso_iso_ok && phase3_los_iso_ok &&
            phase4_transient_ok && phase5_recovery_ok && pulse_width_assert_ok) begin
            $display("--------------------------------------------------------------------------------");
            $display(" FINAL VERDICT: [PASS] BATCH 1B.8 SHARED-QPLL0 HARDWARE-MODE VERIFICATION FROZEN & VERIFIED!");
        end else begin
            $fatal(1, "FINAL VERDICT: [FAIL] Shared-QPLL0 hardware-mode verification failed!");
        end
        $display("================================================================================\n");
        $finish;
    end

endmodule