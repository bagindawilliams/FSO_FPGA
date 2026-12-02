`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : tb_SDAOISL_batch2_recovery
Description  : Batch 2 Comprehensive Fault-Recovery, Cycle-Race,
               eth_packet_cdc Boundary & Queue-Pressure, Automatic Egress
               Ledger Replay, and Production Frame-Tick Timeout Testbench.

Module Function & Parameter Basis:
  - Instantiates unmodified SDAOISL10Gto10G_top (Rev 3.6) in Hardware Mode
    (SIM_MODE == 0) with all production parameters locked:
      * LOOPBACK_ARQ_DIRECT  = 0   (Two-terminal over-the-air Peer Header ACK/NAK)
      * ARQ_SIM_SCALE_ENABLE = 0   (Normative frame-tick holdoff counter active)
      * ARQ_HOLDOFF_CFG      = 255 (255 x 16 = 4,080 frames = 10.173888 ms)
      * ARQ_HOLDOFF_MULT     = 16
      * ARQ_MAX_RETX         = 5
      * ETH_SIM_SPEEDUP      = 1'b1 (Simulation PHY CDR bring-up speedup only;
                                     hardware synthesis retains ETH_SIM_SPEEDUP=0)
  - Execution Profiles Controlled by Parameter 'RUN_10MS_TIMEOUT':
      * RUN_10MS_TIMEOUT == 0 (Fast Recovery & Cycle-Race Profile):
        Executes U0, U1, R2, C1-A (near-boundary and exact 478th-word CRC
        collision), C1-B, R3, R4, C2, R5 (split into Egress Isolation, Link
        Recovery, and ARQ Completion with protected transaction reconciliation),
        R6, C3-A, C3-B, and R1 while explicitly reporting T1/T2 as 'NOT RUN'
        and full Batch 2 verification as 'INCOMPLETE'.
      * RUN_10MS_TIMEOUT != 0 (Full Normative Timeout Profile):
        Executes all recovery and race scenarios plus TWO unforced normative
        255 x 16 holdoff timeout proofs in a single pass:
          (a) T2_LOST_ACK_AUTO: DATA delivered cleanly to XGMII while its
              return ACK on SFP2 is targeted by an optical fault; checks
              automatic timeout retransmission, RX duplicate recognition,
              real optical Re-ACK, slot release, and zero XGMII duplication
              with ZERO artificial NAK injection.
          (b) T1_LOST_DATA_AUTO: Pre-CRC aborted DATA from R1; evaluates
              exact 4,080 tx_trigger_gen decrements alongside derived
              4,079-interval expiry / 4,080-interval launch timestamps,
              followed by fresh post-timeout Packet ID 17 delivery.

Revision History:
  - Rev 1.0 (2026-11-11 KST) : Initial Batch 2 recovery testbench.
  - Rev 1.1 (2026-11-12 KST) : [Auditor Review Closure] Integrated U1 bridge
    pressure harness, aligned C2 ACK stimulus to real S_EXEC_RETX launch edge
    with sda_encoder_inst.tx_link_ready_w==1 (zero tx_pipe_xfer_ready_w force),
    removed bridge.m_ready force in R6 for genuine automatic reassembly replay,
    moved register checks to post-NBA synchronous monitors, verified R4 on an
    active DATA frame + rx0_clk pause + FIFO rst_busy, tightened C1/C3 receiver
    domain race checks, added independent frame-tick counter for T1 (expiry /
    schedule / launch-accept), and added named local timeouts on critical waits.
  - Rev 1.2 (2026-11-12 KST) : [Step 3 Initial Update] Added explicit
    tx_trigger_gen == 0 wait in R3, single-send Packet ID 4 snapshot/FIFO-busy
    monitors in R4, target-TXFN binding in C1, split C3-A/C3-B scenarios, and
    N0-anchored T1 counters (halted at R3 timeout due to TXFN byte order and
    gb_valid rising-edge frame counting).
  - Rev 1.3 (2026-11-12 KST) : [Step 3 Auditor Static & Log Review Closure]
    1. Fixed R3 target frame mapping by assembling little-endian header TXFN
       bytes '{cdc1_hdr_data, enc_hdr_b0} == r3_dat2a_txfn' (single canonical
       byte order per header_generator.v) and counting mux_gearbox_128 frame
       boundaries strictly on 'eff_gb_valid && (gb_keep == 16'h1FFF)' (194 full
       words + 1 final 13-byte word), proving 72-bit preamble presence in the
       captured signature, RX signature match prior to injection, 48 corrupted
       valid payload beats ('32'hA5A5_5A5A'), and untouched '2'b01' sync headers.
    2. Separated C1-A into independent near-boundary ('pass_c1a_near') and
       mandatory exact 478th-word CRC boundary ('pass_c1a_exact478') verdicts.
    3. Replaced the tautological binary unbacked-ACK expression with a stateful
       post-NBA admission-vs-ACK/TXFN comparator and added a trace counter for
       'c_pure_idle_realign' decisions.
    4. Added explicit mid-frame drain margin telemetry ('r4_fault_req_beat' and
       'r4_sink_drop_beat') in R4, guarded 3-packet burst sequencing in R6 and
       post-replay return-ACK cleanup in R6/C3 for fast-profile tracker safety,
       and separated 'mon_t1_clr' from 'mon_t1_en' so T1 measurements remain
       latched across fresh Packet ID 17 delivery and final PASS evaluation.
  - Rev 1.4 (2026-11-12 KST) : [Step 3 R5 Readback Closure & Abort-Safe Reporting]
    1. Split R5 into three explicit checks with dedicated local waits:
       'R5_EGRESS_ISOLATION' (including all 4 scoreboard error counters == 0),
       'R5_LINK_RECOVERY' (GTH, block lock, preamble lock, and TX/RX pipe
       readiness), and 'R5_ARQ_COMPLETION' (tracker + delete queue empty).
    2. Added causal per-TXFN return-ACK lifecycle tracking (RX local ACK gen ->
       outbound header ACK pop -> SFP2 reset flush -> missing TX peer ACK) and
       enforced all 5 Auditor invariants on fast-profile directed NAK cleanup
       (verified prior RX delivery, genuine 478W snapshot replay, RX duplicate
       detection + real optical return Re-ACK, natural slot/del_q clear, and
       unchanged application packet count with zero duplicate/error flags).
    3. Replaced premature 'hit_r5 = 1' with observed proof of active datapath
       reset during SFP1 XGMII egress, SFP2 readiness drop to 0, and subsequent
       full recovery while SFP1 remains uninterrupted.
    4. Added 'T2_LOST_ACK_AUTO' in RUN_10MS_TIMEOUT != 0 to prove 100% automatic
       natural-timeout recovery of a delivered-DATA / lost-return-ACK transaction
       with zero artificial NAKs concurrently prior to R1/T1.
    5. Evaluated 'manifest_locked_ok' at simulation start, initialized all
       verdict registers to 0 (eliminating 'X' readbacks on early aborts), and
       added per-scenario state tracking ('NOT RUN', 'RUNNING', 'PASS', 'FAIL',
       'TIMEOUT', 'TARGET NOT HIT') printed before any '$fatal' termination.
  - Rev 1.5 (2026-11-12 KST) : [Unified Transaction Evidence and Timer Checks]
    Baseline: developer Rev 1.4. User-supplied XSim screenshot reports FAST
    PASS at 889137.5 ns, 15 packets / 7175 words. This evidence belongs to
    Rev 1.4 only. Rev 1.5 requires a fresh Vivado/XSim run; see VALIDATION.md.
    1. Replace low-9-bit ACK tables with 64 append-only DATA allocation records:
       full 16-bit TXFN, full snapshot address, physical slot, tracker and
       allocation generation. Reject capacity exhaustion and live tag reuse.
    2. Share guarded reconciliation across R5/R6/C3-A/C3-B. Require ordered
       accepted DATA/local ACK/header selection/full header emission/fault
       evidence before a directed NAK. Accept genuine late ACK only with
       peer ACK, controller ACK and matching delete. Report replay separately.
    3. Compare all 478 original snapshot words on replay, exact final TLAST,
       original slot/tag, RX duplicate/re-ACK, zero duplicate RAM writes and
       unchanged XGMII packet count. Ledger observers never modify DUT state.
    4. Add two independent timer observers for T1 and T2. Count 4080 actual
       frame ticks without copying the timer, compare timer after NBA every
       cycle, and bind expiry/schedule/registered replay to each own N0.
       Keep Rev 1.4 timestamp bounds explicitly as inherited acceptance
       envelopes, not a new proof of CDC propagation bounds.
    5. Retain tested R3/R4/C1/C2/C3 stimulus, observe actual R5 datapath reset
       pulses and 16-cycle stable recovery. Preserve support Rev 1.3 and RTL.
    6. Initialize completion flags, fail on X/unknown results, report T1/T2
       NOT RUN in FAST mode, and stop before long waits on invalid targets.
  - Rev 1.5.1 (2026-11-12 KST) : [N0 Allocation Identity Guard and Reissue]
    1. Preserve Rev 1.5's pre-NBA global_txfn capture at accepted DATA N0.
       Also capture alloc_phys_slot and verify the emitted write request,
       TXFN/address, tracker TXFN/slot/valid and loaded timer after NBA.
       The 1 ps observation skew does not change the N0 time reference.
    2. Require allocation identity PASS in the T1/T2 timer result and Tcl
       gates. Bind the T2 ledger record to its full address and tracker.
    3. Retain mandatory C1A near/exact478, append-only allocation records,
       complete-header evidence, 478-word replay comparison and unchanged
       support Rev 1.3. Production RTL and timing parameters are untouched.
    4. Retain the developer Rev 1.5 T2 optical fault hold of 12 us after
       observed block-lock loss. This is a TB stimulus budget, not a proven
       bound on every PHY pipeline. TargetHit still requires actual lost ACK.
    5. Add identity regression after IDLE frames using real ARQ Rev 3.2,
       plus negative allocation tests. Full Vivado/XSim validation remains
       pending for THIS revision; developer FAST PASS is separate evidence.
    Historical entries above describe their respective revisions, including
    claims subsequently tightened here. No earlier history is overwritten.
===========================================================================
*/

module tb_SDAOISL_batch2_recovery #(
    parameter integer RUN_10MS_TIMEOUT = 0,
    // TB-only optional policy; changes no production timer or RTL parameter.
    parameter integer R5_NATURAL_ACK_TIMEOUT = 0
)();

    localparam [71:0] STD_PREAMBLE_OISL = 72'h77_AD_5B_58_43_64_1E_2E_26;
    localparam integer TRK_DEPTH_TB     = 4; // Matches arq_tx_controller TRACKER_DEPTH

    // Explicit Scenario Execution State Encoding (Eliminates Ambiguous Aborts)
    localparam [2:0] ST_NOT_RUN        = 3'd0;
    localparam [2:0] ST_RUNNING        = 3'd1;
    localparam [2:0] ST_PASS           = 3'd2;
    localparam [2:0] ST_FAIL           = 3'd3;
    localparam [2:0] ST_TIMEOUT        = 3'd4;
    localparam [2:0] ST_TARGET_NOT_HIT = 3'd5;

    reg [2:0] st_u0     = ST_NOT_RUN;
    reg [2:0] st_u1     = ST_NOT_RUN;
    reg [2:0] st_r2     = ST_NOT_RUN;
    reg [2:0] st_c1a    = ST_NOT_RUN;
    reg [2:0] st_c1b    = ST_NOT_RUN;
    reg [2:0] st_r3     = ST_NOT_RUN;
    reg [2:0] st_r4     = ST_NOT_RUN;
    reg [2:0] st_c2     = ST_NOT_RUN;
    reg [2:0] st_r5_iso = ST_NOT_RUN;
    reg [2:0] st_r5_rec = ST_NOT_RUN;
    reg [2:0] st_r5_arq = ST_NOT_RUN;
    reg [2:0] st_r6     = ST_NOT_RUN;
    reg [2:0] st_c3a    = ST_NOT_RUN;
    reg [2:0] st_c3b    = ST_NOT_RUN;
    reg [2:0] st_t2     = ST_NOT_RUN;
    reg [2:0] st_r1     = ST_NOT_RUN;
    reg [2:0] st_t1     = ST_NOT_RUN;

    // =========================================================================
    // 1. SYSTEM CLOCKS & SERIAL LINK INTERCONNECT WITH OPTICAL FAULT SWITCH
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

    reg         opt_invert_serial = 1'b0;
    wire        sfp2_rxp_ch       = opt_invert_serial ? ~dut_txp_out[1] : dut_txp_out[1];
    wire        sfp2_rxn_ch       = opt_invert_serial ? ~dut_txn_out[1] : dut_txn_out[1];

    assign dut_rxp_in = {2'b00, sfp2_rxp_ch, pc_nic_txp};
    assign dut_rxn_in = {2'b00, sfp2_rxn_ch, pc_nic_txn};

    wire [31:0] tx_fso_data_out, rx_fso_data_out, rx_dec_pld_tdata, pc2_xgmii_txd;
    wire [7:0]  rx_dec_hdr_tdata;
    wire [3:0]  pc2_xgmii_txc;
    wire        tx_fso_valid_out, rx_fso_valid_out, rx_dec_hdr_tvalid, rx_dec_pld_tvalid;
    wire        rx_preamble_locked, rx_block_locked, gth_link_up, eth_data_error_flag;

    // =========================================================================
    // 2. UNMODIFIED PRODUCTION DUT (SIM_MODE == 0, ALL TIMERS AT DEFAULTS)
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
    // 3. SUPPORT HARNESS INSTANTIATIONS (U0 + U1 + PARTNER NIC / SCOREBOARD)
    // =========================================================================
    reg         u0_start = 1'b0;
    wire        u0_done_ok, u0_pass_ok, u0_target_hit_ok, u0_sticky_err;
    wire [31:0] u0_good_pkts, u0_dropped, u0_overflow, u0_underflow, u0_rx_err;

    batch2_eth_cdc_unit_harness u_cdc_harness (
        .start_run               (u0_start),
        .done_ok                 (u0_done_ok),
        .pass_ok                 (u0_pass_ok),
        .target_hit_ok           (u0_target_hit_ok),
        .good_pkts_rx            (u0_good_pkts),
        .dropped_cnt             (u0_dropped),
        .overflow_cnt            (u0_overflow),
        .underflow_cnt           (u0_underflow),
        .sticky_unexp_bridge_err (u0_sticky_err),
        .rx_err_cnt              (u0_rx_err)
    );

    reg         u1_start = 1'b0;
    wire        u1_done_ok, u1_pass_ok, u1_target_hit_ok, u1_sticky_err;
    wire [12:0] u1_peak_occ;
    wire [5:0]  u1_desc_cnt;
    wire [31:0] u1_out_pkts, u1_good_pkts, u1_replayed_pkts, u1_rx_err;

    batch2_eth_cdc_pressure_harness u_cdc_pressure (
        .start_run                 (u1_start),
        .done_ok                   (u1_done_ok),
        .pass_ok                   (u1_pass_ok),
        .target_hit_ok             (u1_target_hit_ok),
        .peak_phys_occ_words       (u1_peak_occ),
        .outstanding_pkts_at_pause (u1_out_pkts),
        .desc_cnt_at_pause         (u1_desc_cnt),
        .good_pkts_rx              (u1_good_pkts),
        .tb_replayed_pkts_cnt      (u1_replayed_pkts),
        .sticky_bridge_err         (u1_sticky_err),
        .rx_err_cnt                (u1_rx_err)
    );

    reg         allow_sfp1_abort_win = 1'b0;
    reg         c3_race_mon_en       = 1'b0;
    reg         c3_race_mon_clr      = 1'b0;
    wire        pc_nic_clk, pc_nic_rst_n, dut_eth_steady_locked, pc_eth_steady_locked;
    wire [31:0] scb_sent_pkts, scb_clean_pkts, scb_matched_words;
    wire [31:0] scb_dup_err, scb_order_err, scb_word_err, scb_healthy_xgmii_err, scb_aborted_bursts;
    wire [15:0] scb_last_pkt_id;
    wire        c3_obs_term_before_close, c3_obs_term_at_or_after_close, c3_cutoff_near_tail_pre_term;
    wire [15:0] c3_term_to_cutoff_cycles, c3_close_to_term_cycles, c3_rem_words_at_cutoff;
    wire        c3_term_obs_valid, c3_epoch_close_valid, c3_obs_term_same_cycle, c3_obs_term_after_close;
    wire [31:0] c3_term_obs_cyc, c3_epoch_close_cyc;

    batch2_pc1_nic_and_scoreboard u_nic_scb (
        .clk_100m                      (u_dut.clk_100M),
        .clk_wiz_locked                (u_dut.clk_wiz_locked),
        .dut_tx0_clk                   (u_dut.tx0_clk),
        .dut_rst_n                     (u_dut.rst_n),
        .fso_refclk_p                  (fso_refclk_p),
        .fso_refclk_n                  (fso_refclk_n),
        .tb_eth_speedup                (tb_eth_speedup),
        .dut_sfp1_txp                  (dut_txp_out[0]),
        .dut_sfp1_txn                  (dut_txn_out[0]),
        .pc_nic_txp                    (pc_nic_txp),
        .pc_nic_txn                    (pc_nic_txn),
        .pc_nic_clk                    (pc_nic_clk),
        .pc_nic_rst_n                  (pc_nic_rst_n),
        .dut_eth_steady_locked         (dut_eth_steady_locked),
        .pc_eth_steady_locked          (pc_eth_steady_locked),
        .dut_qpll0_lock                (u_dut.shared_qpll0_lock),
        .dut_eth_resetdone             (u_dut.eth_resetdone),
        .dut_eth_txuserrdy             (u_dut.eth_txuserrdy),
        .dut_eth_dp_clk                (u_dut.eth_datapath_clk),
        .dut_eth_dp_rst_n              (u_dut.eth_datapath_rst_n),
        .dut_eth_pcs_lock              (u_dut.eth_core_status[0]),
        .dut_egr_epoch_healthy         (u_dut.back_end_inst.stream_cdc.eff_epoch_healthy_m),
        .dut_fmt_rst_n                 (u_dut.back_end_inst.fmt_sub_rst_n),
        .allow_sfp1_abort_window       (allow_sfp1_abort_win),
        .c3_race_mon_en                (c3_race_mon_en),
        .c3_race_mon_clr               (c3_race_mon_clr),
        .pc2_xgmii_txd                 (pc2_xgmii_txd),
        .pc2_xgmii_txc                 (pc2_xgmii_txc),
        .scb_sent_pkt_cnt              (scb_sent_pkts),
        .scb_clean_pkt_cnt             (scb_clean_pkts),
        .scb_matched_words_cnt         (scb_matched_words),
        .scb_dup_pkt_err               (scb_dup_err),
        .scb_order_pkt_err             (scb_order_err),
        .scb_word_mismatch_err         (scb_word_err),
        .scb_healthy_xgmii_err         (scb_healthy_xgmii_err),
        .scb_aborted_fault_burst       (scb_aborted_bursts),
        .scb_last_clean_pkt_id         (scb_last_pkt_id),
        .c3_obs_term_before_close      (c3_obs_term_before_close),
        .c3_obs_term_at_or_after_close (c3_obs_term_at_or_after_close),
        .c3_cutoff_near_tail_pre_term  (c3_cutoff_near_tail_pre_term),
        .c3_term_to_cutoff_cycles      (c3_term_to_cutoff_cycles),
        .c3_close_to_term_cycles       (c3_close_to_term_cycles),
        .c3_rem_words_at_cutoff        (c3_rem_words_at_cutoff),
        .c3_term_obs_valid             (c3_term_obs_valid),
        .c3_epoch_close_valid          (c3_epoch_close_valid),
        .c3_obs_term_same_cycle        (c3_obs_term_same_cycle),
        .c3_obs_term_after_close       (c3_obs_term_after_close),
        .c3_term_obs_cyc               (c3_term_obs_cyc),
        .c3_epoch_close_cyc            (c3_epoch_close_cyc)
    );

    reg tb_completed=0, tb_failed=0, full_verification_pass=0;
    reg r5_done=0;
    // Unified Scoreboard Integrity Predicate (Required on EVERY Scenario Verdict!)
    wire scb_all_err_zero = (scb_dup_err           === 32'd0) &&
                            (scb_order_err         === 32'd0) &&
                            (scb_word_err          === 32'd0) &&
                            (scb_healthy_xgmii_err === 32'd0);

    // =========================================================================
    // 4. HIERARCHICAL PROBES & POST-NBA SYNCHRONOUS SINGLE-DOMAIN MONITORS
    // =========================================================================
    wire        clk_100m            = u_dut.clk_100M;
    wire        clk_200m            = u_dut.clk_logic;
    wire        clk_tx              = u_dut.tx0_clk;
    wire        clk_rx              = u_dut.rx0_clk;
    wire        clk_egr             = u_dut.eth_datapath_clk;

    // Encoder, Framer, Outbound ACK Queue, Tracker & Delete-Queue Probes
    wire        tx_link_ready_w     = u_dut.sda_encoder_inst.tx_link_ready_w;
    wire        tx_trig_gen         = u_dut.sda_encoder_inst.u_eth_fso_framer.tx_trigger_gen;
    wire [15:0] tx_txfn_w           = u_dut.sda_encoder_inst.u_eth_fso_framer.tx_txfn_out;
    wire [1:0]  tx_mux_sel_w        = u_dut.sda_encoder_inst.u_eth_fso_framer.payload_mux_sel;
    wire [7:0]  tx_hdr_tdata_w      = u_dut.sda_encoder_inst.u_eth_fso_framer.m_axis_hdr_tdata;
    wire        tx_hdr_tvalid_w     = u_dut.sda_encoder_inst.u_eth_fso_framer.m_axis_hdr_tvalid;
    wire        tx_hdr_tready_w     = u_dut.sda_encoder_inst.u_eth_fso_framer.m_axis_hdr_tready;
    wire        tx_ack_q_pop_w      = u_dut.sda_encoder_inst.u_eth_fso_framer.ack_q_pop;
    wire [31:0] tx_pld_tdata        = u_dut.sda_encoder_inst.framer_fso_tdata;
    wire        tx_pld_tvalid       = u_dut.sda_encoder_inst.framer_fso_tvalid;
    wire        tx_pld_tready       = u_dut.sda_encoder_inst.framer_fso_tready;
    wire        tx_pld_tlast        = u_dut.sda_encoder_inst.framer_fso_tlast;
    wire        tx_snap_busy_w      = u_dut.sda_encoder_inst.snapshot_wr_busy_w;
    wire [15:0] tx_sink_drained_w   = u_dut.sda_encoder_inst.gen_hw_tx_coord_fsm.sink_drained_frames;
    wire        tx_cdc1_busy_w      = u_dut.sda_encoder_inst.cdc1_busy_w;
    wire        tx_cdc2_busy_w      = u_dut.sda_encoder_inst.cdc2_busy_w;
    wire        tx_cdc1_fack_w      = u_dut.sda_encoder_inst.cdc1_flush_ack_w;
    wire        tx_cdc2_fack_w      = u_dut.sda_encoder_inst.cdc2_flush_ack_w;
    wire        tx_fec_fbusy_w      = u_dut.sda_encoder_inst.gen_hw_tx_coord_fsm.fec_flush_busy_w;

    wire [2:0]  arq_ctrl_state      = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.state;
    wire [1:0]  arq_target_idx      = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.target_index;
    wire [15:0] arq_target_txfn     = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[arq_target_idx];
    wire [2:0]  arq_target_retx     = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_retx[arq_target_idx];
    wire        arq_launch_acc_w    = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.tx_launch_accepted;
    wire        arq_ctrl_rx_valid   = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_valid_in;
    wire        arq_ctrl_rx_ack     = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_in;
    wire [15:0] arq_ctrl_rx_rxfn    = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_rxfn_in;
    wire        tx_ddr4_wr_req      = u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_write_req;
    wire        tx_ddr4_rd_req      = u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_read_req;
    wire [15:0] tx_ddr4_addr_w      = u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_addr;
    wire [15:0] tx_busy_bitmap      = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.slot_busy_bitmap;
    wire [15:0] tx_slot_del_pend_w  = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.slot_del_pending;
    wire [4:0]  tx_del_q_cnt_w      = u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.del_q_cnt;

    wire        snap_writing_st     = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.writing_state;
    wire        snap_reading_st     = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.reading_state;
    wire        snap_ram_wr_en      = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.ram_wr_en;
    wire        snap_s_tlast        = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.s_axis_tlast;
    wire [3:0]  snap_wr_slot        = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.write_slot_ptr;
    wire [8:0]  snap_wr_wptr        = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.write_word_ptr;
    wire [3:0]  snap_rd_slot        = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.read_slot_ptr;
    wire [15:0] snap_tag_valid_map  = u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.slot_tag_valid;

    // GTH 64B/66B & Decoder / CRC-32 / Reorder / Reassembly Probes
    wire        rx_cdc3_busy_w      = u_dut.sda_decoder_inst.cdc3_busy_w;
    wire        rx_cdc4_busy_w      = u_dut.sda_decoder_inst.cdc4_busy_w;
    wire        rx_cdc3_fack_w      = u_dut.sda_decoder_inst.cdc3_flush_ack_w;
    wire        rx_cdc4_fack_w      = u_dut.sda_decoder_inst.cdc4_flush_ack_w;
    wire        rx_core_fbusy_w     = u_dut.sda_decoder_inst.core_flush_busy_w;
    wire [2:0]  rx_coord_state_w    = u_dut.sda_decoder_inst.gen_hw_rx_coord_fsm.rxc_state;
    wire        rx_abort_ing_w      = u_dut.sda_decoder_inst.abort_ingress_gth_w;

    wire        hdr_done_ev         = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.hdr_check_done;
    wire        hdr_crc_ok_w        = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.hdr_crc_ok;
    wire        pld_done_ev         = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.pld_check_done;
    wire        pld_crc_ok          = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.pld_crc_ok;
    wire        defr_commit_hdr_ok  = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.commit_hdr_ok_w;
    wire [15:0] defr_commit_txfn    = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.commit_txfn_w;
    wire [1:0]  defr_commit_ftype   = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.commit_ftype_w;
    wire [15:0] defr_drain_txfn     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.drain_txfn_w;
    wire [1:0]  defr_drain_ftype    = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.drain_ftype_w;
    wire        defr_ver_pld_tvalid = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.verified_pld_tvalid;
    wire [15:0] rx_txfn_w           = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.rx_txfn;
    wire [1:0]  rx_ftype_w          = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.rx_frame_type;
    wire [15:0] defr_ing_txfn       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.active_ing_txfn;
    wire [1:0]  defr_ing_ftype      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.active_ing_ftype;

    wire        crc_eff_abort       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.eff_abort_capture;
    wire        crc_raw_pld_dv      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.payload_dv;
    wire        crc_is_data         = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.is_data_word;
    wire        crc_res_fire        = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.crc_result_fire;
    wire        crc_ver_commit      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.verified_commit;
    wire        crc_drain_act       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.drain_active;
    wire [8:0]  crc_wr_idx          = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.wr_idx;
    wire [8:0]  crc_rd_idx          = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_deframer_payload.u_crc32_checker.rd_idx;

    wire        defr_out_tvalid     = u_dut.sda_decoder_inst.deframed_data_tvalid;
    wire        defr_out_tready     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.m_axis_fso_tready;
    wire        reord_in_tvalid     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.s_axis_data_tvalid;
    wire        reord_ram_wr_en     = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.ram_wr_en;
    wire [15:0] reord_exp_txfn      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.expected_txfn;
    wire [15:0] reord_ooo_cnt       = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.out_of_order_buffered_cnt;
    wire        reord_will_acc_w    = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.reorder_will_accept_w;
    wire        reord_is_dup_w      = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.reorder_is_dup_w;
    wire        reord_idle_realign  = u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.eff_commit_valid &&
                                      u_dut.sda_decoder_inst.u_fso_ethernet_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.c_pure_idle_realign;
    wire        reasm_pkt_active    = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.pkt_active;

    wire [2:0]  egr_ep_state        = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.ep_state;
    wire [5:0]  egr_uncom_cnt       = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.uncommitted_cnt;
    wire [12:0] egr_send_ptr        = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.send_rd_ptr_ext;
    wire [12:0] egr_commit_ptr      = u_dut.sda_decoder_inst.u_ethernet_frame_reassembly.gen_hw_ledger_and_epoch_replay.commit_rd_ptr_ext;
    wire        egr_br_s_rst_busy   = u_dut.back_end_inst.stream_cdc.bridge.s_rst_busy;
    wire        egr_br_m_rst_busy   = u_dut.back_end_inst.stream_cdc.bridge.m_rst_busy;
    wire        xgmii_active_w      = u_dut.back_end_inst.xgmii_is_active;
    wire        qpllreset_owner     = u_dut.front_end_inst.gen_hw_eth_phy_rx.physical_mac_rx_tx_inst.inst.qpllreset;

    function [31:0] tb_bit_rev32(input [31:0] d);
        integer bi;
        begin
            for (bi = 0; bi < 32; bi = bi + 1)
                tb_bit_rev32[bi] = d[31 - bi];
        end
    endfunction

    // Sticky Production Ingress/Egress Bridge Error Latches + Reorder-ACK Safety Guard
    reg prod_bridge_err_mon_en  = 1'b0;
    reg sticky_prod_egr_src     = 1'b0;
    reg sticky_prod_egr_dst     = 1'b0;
    reg sticky_prod_ing_src     = 1'b0;
    reg sticky_prod_ing_dst     = 1'b0;
    reg sticky_unbacked_ack_err = 1'b0;
    wire sticky_prod_bridge_err = sticky_prod_egr_src | sticky_prod_egr_dst |
                                  sticky_prod_ing_src | sticky_prod_ing_dst |
                                  sticky_unbacked_ack_err;

    always @(posedge pc_nic_clk) begin
        if (prod_bridge_err_mon_en &&
            ((u_dut.front_end_inst.ingress_admission.guard.dropped_packets != 32'd0) ||
             (u_dut.front_end_inst.ingress_admission.guard.overflow_words  != 32'd0)))
            sticky_prod_ing_src <= 1'b1;
    end


    // [Rev 1.5] Full-identity, append-only verification ledger. These are TB
    // observers; all production instances and parameters remain untouched.
    wire ledger_error;
    wire recovery_link_ready=(gth_link_up===1'b1) && (rx_block_locked===1'b1) &&
        (rx_preamble_locked===1'b1) && (u_dut.gth_tx_ready===1'b1) &&
        (u_dut.gth_rx_ready===1'b1) && (tx_link_ready_w===1'b1) &&
        (u_dut.tx_pipe_xfer_ready_w===1'b1) && (u_dut.rx_pipe_xfer_ready_w===1'b1);
    wire observed_sfp2_fault=(u_dut.tx_pipe_xfer_ready_w===1'b0) ||
        (u_dut.rx_pipe_xfer_ready_w===1'b0) || (u_dut.gth_tx_ready===1'b0) ||
        (u_dut.gth_rx_ready===1'b0) || (rx_block_locked===1'b0) ||
        (u_dut.shared_qpll0_lock===1'b0);
    wire snapshot_rd_valid=u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tvalid;
    wire snapshot_rd_ready=u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tready;
    wire snapshot_rd_last=u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tlast;
    wire [31:0] snapshot_rd_data=u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tdata;
    wire [15:0] snapshot_rd_tag=u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.slot_txfn_tag[snap_rd_slot];
    wire snapshot_delete=u_dut.sda_encoder_inst.u_eth_fso_framer.ddr4_delete_req;
    batch2_recovery_ledger_v15 u_ledger (
        .clk_tx(clk_tx),.clk_rx(clk_rx),.clk_fault(clk_100m),
        .tx_rst_n(u_dut.rst_n_tx0),.rx_rst_n(u_dut.rst_n_rx0),.monitor_enable(prod_bridge_err_mon_en),
        .alloc_any(tx_ddr4_wr_req),.alloc_valid(tx_ddr4_wr_req && tx_mux_sel_w==2'b01),
        .alloc_txfn(tx_txfn_w),.alloc_addr(tx_ddr4_addr_w),.alloc_tracker(arq_target_idx),
        .wr_valid(snap_ram_wr_en),.wr_last(snap_s_tlast),.wr_slot(snap_wr_slot),.wr_index(snap_wr_wptr),
        .wr_data(u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.s_axis_tdata),
        .replay_req(tx_ddr4_rd_req),.replay_txfn(tx_txfn_w),.replay_addr(tx_ddr4_addr_w),
        .rd_valid(snapshot_rd_valid && snapshot_rd_ready),.rd_last(snapshot_rd_last),
        .rd_slot(snap_rd_slot),.rd_tag(snapshot_rd_tag),.rd_data(snapshot_rd_data),
        .delete_req(snapshot_delete),.delete_addr(tx_ddr4_addr_w),
        .hdr_select(u_dut.sda_encoder_inst.u_eth_fso_framer.hdr_ack_valid_mux &&
                    u_dut.sda_encoder_inst.u_eth_fso_framer.hdr_ack_mux),
        .hdr_queue_pop(tx_ack_q_pop_w),
        .hdr_select_txfn(u_dut.sda_encoder_inst.u_eth_fso_framer.hdr_rxfn_mux),
        .hdr_valid(tx_hdr_tvalid_w && tx_hdr_tready_w),.hdr_byte(tx_hdr_tdata_w),.frame_trigger(tx_trig_gen),
        .ctrl_valid(arq_ctrl_rx_valid),.ctrl_ack(arq_ctrl_rx_ack),.ctrl_txfn(arq_ctrl_rx_rxfn),
        .commit_valid(pld_done_ev && defr_commit_hdr_ok && pld_crc_ok && defr_commit_ftype==2'b01),
        .commit_admit(reord_will_acc_w),.commit_dup(reord_is_dup_w),.commit_txfn(defr_commit_txfn),
        .local_valid(u_dut.arq_fb_ack_valid),.local_ack(u_dut.arq_fb_ack),.local_txfn(u_dut.arq_fb_rxfn),
        .peer_valid(u_dut.peer_fb_ack_valid),.peer_ack(u_dut.peer_fb_ack),.peer_txfn(u_dut.peer_fb_rxfn),
        .reord_write(reord_in_tvalid && reord_ram_wr_en),.drain_txfn(defr_drain_txfn),
        .fault_active(observed_sfp2_fault),.error_sticky(ledger_error)
    );
    reg mon_r5_iso_en=0,r5_mon_clr=0;
    reg r5_actual_reset_in_egress=0;
    integer r5_stable_100m_cycles=0;
    reg r5_actual_tx_reset_seen=0,r5_actual_rx_reset_seen=0;
    reg r5_capture_en=0,r5_capture_overflow=0;
    integer r5_commit_count=0;
    reg [15:0] r5_committed_txfn[0:1];
    always @(posedge clk_rx) begin
        if(r5_capture_en && pld_done_ev===1'b1 && defr_commit_hdr_ok===1'b1 &&
           pld_crc_ok===1'b1 && defr_commit_ftype===2'b01 && reord_will_acc_w===1'b1) begin
            if(r5_commit_count==0) begin r5_committed_txfn[0]<=defr_commit_txfn;r5_commit_count<=1;end
            else if(defr_commit_txfn!==r5_committed_txfn[0]) begin
                if(r5_commit_count==1) begin r5_committed_txfn[1]<=defr_commit_txfn;r5_commit_count<=2;end
                else if(defr_commit_txfn!==r5_committed_txfn[1]) r5_capture_overflow<=1;
            end
        end
    end
    always @(posedge clk_100m) begin
        if(r5_mon_clr) begin
            r5_actual_tx_reset_seen<=0;r5_actual_rx_reset_seen<=0;r5_stable_100m_cycles<=0;r5_actual_reset_in_egress<=0;
        end else if(mon_r5_iso_en) begin
            if(u_dut.u_fso_gth_core.gen_hw_shared_qpll.rec_tx_dp_rst===1'b1) r5_actual_tx_reset_seen<=1;
            if(u_dut.u_fso_gth_core.gen_hw_shared_qpll.rec_tx_dp_rst===1'b1 &&
               u_dut.u_fso_gth_core.gen_hw_shared_qpll.rec_rx_dp_rst===1'b1 && xgmii_active_w===1'b1)
                r5_actual_reset_in_egress<=1;
            if(u_dut.u_fso_gth_core.gen_hw_shared_qpll.rec_rx_dp_rst===1'b1) r5_actual_rx_reset_seen<=1;
            if(recovery_link_ready) begin
                if(r5_stable_100m_cycles<32) r5_stable_100m_cycles<=r5_stable_100m_cycles+1;
            end else r5_stable_100m_cycles<=0;
        end
    end

    // -------------------------------------------------------------------------
    // [Rev 1.3] R3 Calibrated Post-FEC Payload Error Injector (Parallel GTH RX)
    // -------------------------------------------------------------------------
    reg         r3_sig_arm_en           = 1'b0;
    reg  [15:0] r3_dat1a_txfn           = 16'd0;
    reg  [15:0] r3_dat2a_txfn           = 16'd0;
    reg         r3_target_idx_valid     = 1'b0;
    reg         r3_gb128_sig_ready      = 1'b0;
    reg         r3_sig_has_preamble     = 1'b0;
    reg [127:0] r3_target_gb128_sig     = 128'd0;

    reg         enc_hdr_dv_d1           = 1'b0;
    reg  [3:0]  enc_hdr_byte_idx        = 4'd0;
    reg  [7:0]  enc_hdr_b0              = 8'd0;
    reg         gb_in_frame             = 1'b0;
    reg  [7:0]  gb_frame_word_cnt       = 8'd0;
    integer     enc_in_frm_cnt          = 0;
    integer     enc_out_frm_cnt         = 0;
    integer     r3_target_enc_idx       = -1;

    always @(posedge clk_200m) begin
        if (!u_dut.rst_n || !u_dut.sda_encoder_inst.tx_fec_sub_rst_n) begin
            enc_hdr_dv_d1       <= 1'b0;
            enc_hdr_byte_idx    <= 4'd0;
            enc_hdr_b0          <= 8'd0;
            gb_in_frame         <= 1'b0;
            gb_frame_word_cnt   <= 8'd0;
            enc_in_frm_cnt      <= 0;
            enc_out_frm_cnt     <= 0;
            r3_target_enc_idx   <= -1;
            r3_target_idx_valid <= 1'b0;
            r3_gb128_sig_ready  <= 1'b0;
            r3_sig_has_preamble <= 1'b0;
        end else begin
            enc_hdr_dv_d1 <= u_dut.sda_encoder_inst.eff_cdc1_hdr_dv;

            if (!r3_sig_arm_en) begin
                r3_target_idx_valid <= 1'b0;
                r3_gb128_sig_ready  <= 1'b0;
                r3_sig_has_preamble <= 1'b0;
            end

            if (u_dut.sda_encoder_inst.eff_cdc1_hdr_dv) begin
                if (!enc_hdr_dv_d1) begin
                    enc_hdr_b0       <= u_dut.sda_encoder_inst.cdc1_hdr_data;
                    enc_hdr_byte_idx <= 4'd1;
                end else begin
                    if (enc_hdr_byte_idx == 4'd1) begin
                        if (r3_sig_arm_en && !r3_target_idx_valid &&
                            ({u_dut.sda_encoder_inst.cdc1_hdr_data, enc_hdr_b0} == r3_dat2a_txfn)) begin
                            r3_target_enc_idx   <= enc_in_frm_cnt;
                            r3_target_idx_valid <= 1'b1;
                        end
                        enc_in_frm_cnt <= enc_in_frm_cnt + 1;
                    end
                    enc_hdr_byte_idx <= enc_hdr_byte_idx + 4'd1;
                end
            end else begin
                enc_hdr_byte_idx <= 4'd0;
            end

            if (u_dut.sda_encoder_inst.eff_gb_valid) begin
                if (!gb_in_frame) begin
                    if (r3_sig_arm_en && r3_target_idx_valid && !r3_gb128_sig_ready &&
                        (enc_out_frm_cnt == r3_target_enc_idx)) begin
                        r3_target_gb128_sig <= u_dut.sda_encoder_inst.gb_data;
                        r3_sig_has_preamble <= (u_dut.sda_encoder_inst.gb_data[127:56] == STD_PREAMBLE_OISL) &&
                                               (u_dut.sda_encoder_inst.gb_keep == 16'hFFFF) &&
                                               (gb_frame_word_cnt == 8'd0);
                        r3_gb128_sig_ready  <= 1'b1;
                    end
                    gb_in_frame       <= 1'b1;
                    gb_frame_word_cnt <= 8'd1;
                end else if (u_dut.sda_encoder_inst.gb_keep == 16'h1FFF) begin
                    gb_in_frame       <= 1'b0;
                    gb_frame_word_cnt <= 8'd0;
                    enc_out_frm_cnt   <= enc_out_frm_cnt + 1;
                end else begin
                    gb_frame_word_cnt <= gb_frame_word_cnt + 8'd1;
                end
            end
        end
    end

    reg  [159:0] rx_gth_byte_sr           = 160'd0;
    reg   [1:0]  r3_inj_state             = 2'd0;
    reg   [7:0]  r3_inj_beat_cnt          = 8'd0;
    reg   [7:0]  r3_corrupted_valid_words = 8'd0;
    reg          r3_rx_sig_matched        = 1'b0;
    reg          r3_sync_hdr_mutated_err  = 1'b0;
    reg          r3_inj_fired_ok          = 1'b0;
    reg          r3_force_rxdata_act      = 1'b0;

    wire [31:0]  cur_rx_descr_w           = tb_bit_rev32(u_dut.gt_rxdata_int);
    wire [159:0] nxt_rx_gth_byte_sr       = {rx_gth_byte_sr[127:0], cur_rx_descr_w};
    wire         r3_rx_sig_hit_now        = r3_sig_arm_en && r3_gb128_sig_ready &&
                                            (u_dut.gt_rxdatavalid_int[0] === 1'b1) &&
                                            ((nxt_rx_gth_byte_sr[127:0]  == r3_target_gb128_sig) ||
                                             (nxt_rx_gth_byte_sr[135:8]  == r3_target_gb128_sig) ||
                                             (nxt_rx_gth_byte_sr[143:16] == r3_target_gb128_sig) ||
                                             (nxt_rx_gth_byte_sr[151:24] == r3_target_gb128_sig));

    always @(posedge clk_rx) begin
        if (!u_dut.rst_n_rx0 || !r3_sig_arm_en) begin
            rx_gth_byte_sr      <= 160'd0;
            r3_inj_state        <= 2'd0;
            r3_inj_beat_cnt     <= 8'd0;
            r3_force_rxdata_act <= 1'b0;
            if (!r3_sig_arm_en) begin
                r3_corrupted_valid_words <= 8'd0;
                r3_rx_sig_matched        <= 1'b0;
                r3_sync_hdr_mutated_err  <= 1'b0;
                r3_inj_fired_ok          <= 1'b0;
            end
        end else begin
            if (r3_force_rxdata_act && (u_dut.gt_rxheadervalid_int[0] === 1'b1) &&
                (u_dut.gt_rxheader_int[1:0] !== 2'b01))
                r3_sync_hdr_mutated_err <= 1'b1;

            if (u_dut.gt_rxdatavalid_int[0] === 1'b1) begin
                rx_gth_byte_sr <= nxt_rx_gth_byte_sr;
                case (r3_inj_state)
                    2'd0: begin
                        r3_force_rxdata_act <= 1'b0;
                        if (r3_rx_sig_hit_now && !r3_inj_fired_ok) begin
                            r3_rx_sig_matched        <= 1'b1;
                            r3_corrupted_valid_words <= 8'd0;
                            r3_inj_beat_cnt          <= 8'd0;
                            r3_inj_state             <= 2'd1;
                        end
                    end
                    2'd1: begin
                        if (r3_inj_beat_cnt >= 8'd19) begin
                            r3_inj_beat_cnt     <= 8'd0;
                            r3_force_rxdata_act <= 1'b1;
                            r3_inj_state        <= 2'd2;
                        end else begin
                            r3_inj_beat_cnt <= r3_inj_beat_cnt + 8'd1;
                        end
                    end
                    2'd2: begin
                        r3_corrupted_valid_words <= r3_corrupted_valid_words + 8'd1;
                        if (r3_inj_beat_cnt >= 8'd47) begin
                            r3_force_rxdata_act <= 1'b0;
                            r3_inj_fired_ok     <= 1'b1;
                            r3_inj_state        <= 2'd3;
                        end else begin
                            r3_force_rxdata_act <= 1'b1;
                            r3_inj_beat_cnt     <= r3_inj_beat_cnt + 8'd1;
                        end
                    end
                    default: r3_force_rxdata_act <= 1'b0;
                endcase
            end
        end
    end

    always @(r3_force_rxdata_act) begin
        if (r3_force_rxdata_act === 1'b1)
            force u_dut.u_gth64b66b_rx.gt_rxdata_in = 32'hA5A5_5A5A;
        else
            release u_dut.u_gth64b66b_rx.gt_rxdata_in;
    end

    // -------------------------------------------------------------------------
    // Monitor A (clk_rx): Stateful Admission-vs-ACK Checker, Causal RX ACK &
    //   Duplicate Re-ACK Tracker, Link-Loss Proof, C1-A/B, R3, R5, R6, C3 & R1
    // -------------------------------------------------------------------------
    integer    defr_total_words_rx         = 0;
    integer    reord_total_words_rx        = 0;
    integer    reord_pure_idle_realign_cnt = 0;

    reg        chk_pend_data_commit        = 1'b0;
    reg        chk_pend_admit_ok           = 1'b0;
    reg        chk_pend_was_dup            = 1'b0;
    reg [15:0] chk_pend_data_txfn          = 16'd0;
    reg        chk_pend_mgmt_commit        = 1'b0;
    reg [15:0] chk_pend_mgmt_txfn          = 16'd0;

    reg        ll_mon_en                   = 1'b0, ll_mon_clr = 1'b0;
    reg        ll_saw_bad_sync_hdr         = 1'b0;
    reg        ll_saw_blk_lock_drop        = 1'b0;
    reg        ll_saw_rx_coord_act         = 1'b0;

    reg        c1a_mon_en                  = 1'b0, c1a_mon_clr = 1'b0;
    reg [15:0] c1a_target_txfn             = 16'hFFFF;
    reg        c1a_target_locked           = 1'b0;
    reg [8:0]  prev_crc_wr_idx             = 9'd0;
    reg [15:0] prev_ing_txfn               = 16'd0;
    reg        c1a_attempt_aborted         = 1'b0;
    reg [8:0]  c1a_last_abort_wr_idx       = 9'd0;
    reg        c1a_attempt_committed_pre   = 1'b0;
    reg        c1a_near_hit                = 1'b0;
    reg [8:0]  c1a_near_wr_idx             = 9'd0;
    reg        c1a_exact478_hit            = 1'b0;
    reg        c1a_abort_priority_err      = 1'b0;

    reg        c1b_mon_en                  = 1'b0, c1b_mon_clr = 1'b0;
    reg [15:0] c1b_target_txfn             = 16'hFFFF;
    reg        c1b_commit_seen             = 1'b0;
    reg        c1b_abort_post_commit_hit   = 1'b0;
    reg [8:0]  c1b_rd_idx_at_abort         = 9'd511;
    reg [15:0] c1b_drained_target_words    = 16'd0;
    reg        c1b_meta_mismatch_err       = 1'b0;

    reg        r3_mon_en                   = 1'b0, r3_mon_clr = 1'b0;
    reg        r3_hdr_ok_seen              = 1'b0;
    reg        r3_crc_fail_seen            = 1'b0;
    reg        r3_blk_lock_drop_err        = 1'b0;
    reg        r3_ooo_and_dat1_held_seen   = 1'b0;

    integer    r5_iso_err_rx               = 0;

    reg        r6_mon_en                   = 1'b0, r6_mon_clr = 1'b0;
    reg [5:0]  r6_max_uncom_seen           = 6'd0;
    reg        r6_saw_bridge_rst_busy      = 1'b0;
    reg        r6_was_in_rebuild           = 1'b0;
    reg        r6_rewind_verified_post_nba = 1'b0;

    reg        c3_ep_mon_en                = 1'b0, c3_ep_mon_clr = 1'b0;
    reg        c3_sealed_term_captured     = 1'b0;
    reg [5:0]  c3_sealed_term_bin          = 6'd0;
    reg [5:0]  c3_peak_uncom_seen          = 6'd0;

    reg        mon_r1_abort_en             = 1'b0;
    reg [15:0] r1_target_txfn              = 16'd0;
    integer    r1_false_ack_err            = 0;
    integer    r1_partial_reord_words      = 0;

    always @(posedge clk_rx) begin
        if (prod_bridge_err_mon_en &&
            ((u_dut.back_end_inst.stream_cdc.bridge.dropped_packets != 32'd0) ||
             (u_dut.back_end_inst.stream_cdc.bridge.overflow_words  != 32'd0)))
            sticky_prod_egr_src <= 1'b1;

        // 1. Stateful Post-NBA Reorder-Admission vs. Actual ACK(1)
        if (!u_dut.rst_n_rx0) begin
            chk_pend_data_commit <= 1'b0;
            chk_pend_admit_ok    <= 1'b0;
            chk_pend_was_dup     <= 1'b0;
            chk_pend_data_txfn   <= 16'd0;
            chk_pend_mgmt_commit <= 1'b0;
            chk_pend_mgmt_txfn   <= 16'd0;
        end else begin
            if (prod_bridge_err_mon_en) begin
                if (chk_pend_data_commit) begin
                    if (!chk_pend_admit_ok &&
                        (u_dut.arq_fb_ack_valid === 1'b1) &&
                        (u_dut.arq_fb_ack       === 1'b1) &&
                        (u_dut.arq_fb_rxfn      === chk_pend_data_txfn)) begin
                        sticky_unbacked_ack_err <= 1'b1;
                    end
                    if (chk_pend_admit_ok &&
                        !((u_dut.arq_fb_ack_valid === 1'b1) &&
                          (u_dut.arq_fb_ack       === 1'b1) &&
                          (u_dut.arq_fb_rxfn      === chk_pend_data_txfn))) begin
                        sticky_unbacked_ack_err <= 1'b1;
                    end
                end else if (!chk_pend_mgmt_commit &&
                             (u_dut.arq_fb_ack_valid === 1'b1) &&
                             (u_dut.arq_fb_ack       === 1'b1)) begin
                    sticky_unbacked_ack_err <= 1'b1;
                end
            end

            chk_pend_data_commit <= pld_done_ev && defr_commit_hdr_ok &&
                                    (defr_commit_ftype == 2'b01) && pld_crc_ok;
            chk_pend_admit_ok    <= (reord_will_acc_w === 1'b1) || (reord_is_dup_w === 1'b1);
            chk_pend_was_dup     <= (reord_is_dup_w === 1'b1) && (reord_will_acc_w !== 1'b1);
            chk_pend_data_txfn   <= defr_commit_txfn;

            chk_pend_mgmt_commit <= pld_done_ev && defr_commit_hdr_ok &&
                                    (defr_commit_ftype == 2'b10) && pld_crc_ok;
            chk_pend_mgmt_txfn   <= defr_commit_txfn;
        end

        prev_crc_wr_idx <= crc_wr_idx;
        prev_ing_txfn   <= defr_ing_txfn;

        if (u_dut.rst_n_rx0) begin
            if (defr_out_tvalid && defr_out_tready) defr_total_words_rx         <= defr_total_words_rx + 1;
            if (reord_in_tvalid && reord_ram_wr_en) reord_total_words_rx        <= reord_total_words_rx + 1;
            if (reord_idle_realign)                 reord_pure_idle_realign_cnt <= reord_pure_idle_realign_cnt + 1;
        end

        // 2. Observed GTH Sync-Header, Block-Lock & RX Recovery Coordinator Monitor
        if (ll_mon_clr) begin
            ll_saw_bad_sync_hdr  <= 1'b0;
            ll_saw_blk_lock_drop <= 1'b0;
            ll_saw_rx_coord_act  <= 1'b0;
        end else if (ll_mon_en) begin
            if ((u_dut.gt_rxheadervalid_int[0] === 1'b1) && (u_dut.gt_rxheader_int[1:0] !== 2'b01))
                ll_saw_bad_sync_hdr <= 1'b1;
            if (rx_block_locked === 1'b0)
                ll_saw_blk_lock_drop <= 1'b1;
            if ((rx_coord_state_w !== 3'd5) && (rx_abort_ing_w === 1'b1) &&
                (u_dut.rx_pipe_xfer_ready_w === 1'b0))
                ll_saw_rx_coord_act <= 1'b1;
        end

        // 3. C1-A Separated Near-Boundary vs. Exact Word-478 Abort Priority Monitor
        if (c1a_mon_clr) begin
            c1a_attempt_aborted       <= 1'b0;
            c1a_last_abort_wr_idx     <= 9'd0;
            c1a_attempt_committed_pre <= 1'b0;
        end else if (c1a_mon_en && c1a_target_locked) begin
            if (!c1a_attempt_aborted && !crc_eff_abort &&
                crc_res_fire && (defr_ing_txfn == c1a_target_txfn)) begin
                c1a_attempt_committed_pre <= 1'b1;
            end

            if ((c1a_attempt_aborted || crc_eff_abort) && !c1a_attempt_committed_pre) begin
                if ((pld_done_ev && (defr_commit_txfn == c1a_target_txfn)) ||
                    ((crc_res_fire || crc_ver_commit) && (defr_ing_txfn == c1a_target_txfn)) ||
                    (defr_ver_pld_tvalid && (defr_drain_txfn == c1a_target_txfn))) begin
                    c1a_abort_priority_err <= 1'b1;
                end
            end

            if (!c1a_attempt_aborted && !c1a_attempt_committed_pre && crc_eff_abort &&
                ((defr_ing_txfn == c1a_target_txfn) || (prev_ing_txfn == c1a_target_txfn))) begin
                c1a_attempt_aborted   <= 1'b1;
                c1a_last_abort_wr_idx <= crc_wr_idx;

                if ((defr_ing_txfn == c1a_target_txfn) &&
                    (crc_wr_idx == 9'd477) && crc_raw_pld_dv &&
                    (!crc_res_fire) && (!crc_ver_commit)) begin
                    c1a_exact478_hit <= 1'b1;
                end else if ((crc_wr_idx >= 9'd464) && (crc_wr_idx <= 9'd476)) begin
                    c1a_near_hit    <= 1'b1;
                    c1a_near_wr_idx <= crc_wr_idx;
                end
            end
        end

        // 4. C1-B Target-DATA Bound Post-Commit Retention Monitor
        if (c1b_mon_clr) begin
            c1b_commit_seen           <= 1'b0;
            c1b_abort_post_commit_hit <= 1'b0;
            c1b_rd_idx_at_abort       <= 9'd511;
            c1b_drained_target_words  <= 16'd0;
            c1b_meta_mismatch_err     <= 1'b0;
        end else if (c1b_mon_en) begin
            if (crc_ver_commit && (defr_ing_txfn == c1b_target_txfn) && (defr_ing_ftype == 2'b01))
                c1b_commit_seen <= 1'b1;

            if (defr_ver_pld_tvalid && (defr_drain_txfn == c1b_target_txfn)) begin
                c1b_drained_target_words <= c1b_drained_target_words + 16'd1;
                if (defr_drain_ftype !== 2'b01)
                    c1b_meta_mismatch_err <= 1'b1;
            end

            if (c1b_commit_seen && !c1b_abort_post_commit_hit &&
                crc_eff_abort && crc_drain_act &&
                ((defr_drain_txfn == c1b_target_txfn) || (crc_rd_idx == 9'd0)) &&
                (crc_rd_idx <= 9'd24)) begin
                c1b_abort_post_commit_hit <= 1'b1;
                c1b_rd_idx_at_abort       <= crc_rd_idx;
            end
        end

        // 5. R3 Synchronous Pre-Armed CRC-Fail, Trusted-Header & Block-Lock Monitor
        if (r3_mon_clr) begin
            r3_hdr_ok_seen            <= 1'b0;
            r3_crc_fail_seen          <= 1'b0;
            r3_blk_lock_drop_err      <= 1'b0;
            r3_ooo_and_dat1_held_seen <= 1'b0;
        end else if (r3_mon_en) begin
            if (rx_block_locked !== 1'b1)
                r3_blk_lock_drop_err <= 1'b1;
            if (hdr_done_ev && hdr_crc_ok_w && (rx_txfn_w == r3_dat2a_txfn) && (rx_ftype_w == 2'b01))
                r3_hdr_ok_seen <= 1'b1;
            if (pld_done_ev && (!pld_crc_ok) && defr_commit_hdr_ok &&
                (defr_commit_txfn == r3_dat2a_txfn) && (defr_commit_ftype == 2'b01))
                r3_crc_fail_seen <= 1'b1;
            if (r3_crc_fail_seen && (reord_ooo_cnt >= 16'd1) && (reasm_pkt_active === 1'b1))
                r3_ooo_and_dat1_held_seen <= 1'b1;
        end

        // 6. R5 SFP2-to-Egress Isolation Check
        if (mon_r5_iso_en && u_dut.rst_n_rx0) begin
            if ((u_dut.eg_fault_event_w !== 1'b0) ||
                (u_dut.eg_epoch_freeze_req_w !== 1'b0) ||
                (u_dut.eg_transport_rst_req_w !== 1'b0))
                r5_iso_err_rx <= r5_iso_err_rx + 1;
        end

        // 7. R6 Post-NBA Rollback & Bridge rst_busy Monitor
        if (r6_mon_clr) begin
            r6_max_uncom_seen           <= 6'd0;
            r6_saw_bridge_rst_busy      <= 1'b0;
            r6_was_in_rebuild           <= 1'b0;
            r6_rewind_verified_post_nba <= 1'b0;
        end else if (r6_mon_en) begin
            if (egr_uncom_cnt > r6_max_uncom_seen)
                r6_max_uncom_seen <= egr_uncom_cnt;
            if (egr_br_s_rst_busy === 1'b1)
                r6_saw_bridge_rst_busy <= 1'b1;
            if (egr_ep_state == 3'd3) begin
                r6_was_in_rebuild <= 1'b1;
            end else if (r6_was_in_rebuild) begin
                if ((egr_uncom_cnt == 6'd0) && (egr_send_ptr == egr_commit_ptr))
                    r6_rewind_verified_post_nba <= 1'b1;
                r6_was_in_rebuild <= 1'b0;
            end
        end

        // 8. C3 Epoch-Seal Completion Counter Snapshot & Peak Outstanding Tracker
        if (c3_ep_mon_clr) begin
            c3_sealed_term_captured <= 1'b0;
            c3_sealed_term_bin      <= 6'd0;
            c3_peak_uncom_seen      <= 6'd0;
        end else if (c3_ep_mon_en) begin
            if (egr_uncom_cnt > c3_peak_uncom_seen)
                c3_peak_uncom_seen <= egr_uncom_cnt;
            if (!c3_sealed_term_captured && (egr_ep_state == 3'd3)) begin
                c3_sealed_term_captured <= 1'b1;
                c3_sealed_term_bin      <= u_dut.back_end_inst.stream_cdc.eg_clean_term_bin;
            end
        end

        // 9. R1 Pre-CRC DATA Abort Monitor
        if (mon_r1_abort_en && u_dut.rst_n_rx0) begin
            if (u_dut.arq_fb_ack_valid && (u_dut.arq_fb_rxfn == r1_target_txfn))
                r1_false_ack_err <= r1_false_ack_err + 1;
            if (reord_in_tvalid)
                r1_partial_reord_words <= r1_partial_reord_words + 1;
        end
    end

    // -------------------------------------------------------------------------
    // Monitor B (clk_200m): Post-Recovery First Preamble Proof & Direct 4-FIFO Busy
    // -------------------------------------------------------------------------
    integer r1_post_rec_preambles = 0;
    integer clk200_heartbeat_cnt  = 0;
    reg     r4_mon_en             = 1'b0, r4_mon_clr = 1'b0;
    reg     r4_rx_sof_arm         = 1'b0;
    reg     r4_rx_first_pre_ok    = 1'b0;
    reg     r4_saw_cdc1_rst_busy  = 1'b0;
    reg     r4_saw_cdc2_rst_busy  = 1'b0;
    reg     r4_saw_cdc3_rst_busy  = 1'b0;
    reg     r4_saw_cdc4_rst_busy  = 1'b0;

    always @(posedge clk_200m) begin
        clk200_heartbeat_cnt <= clk200_heartbeat_cnt + 1;
        if (u_dut.rst_n) begin
            if (mon_r1_abort_en && u_dut.sda_decoder_inst.u_core_rx.preamble_valid &&
                (u_dut.sda_decoder_inst.u_core_rx.preamble_extracted === STD_PREAMBLE_OISL))
                r1_post_rec_preambles <= r1_post_rec_preambles + 1;

            if (r4_rx_sof_arm && !r4_rx_first_pre_ok &&
                u_dut.sda_decoder_inst.u_core_rx.preamble_valid &&
                (u_dut.sda_decoder_inst.u_core_rx.preamble_extracted === STD_PREAMBLE_OISL)) begin
                r4_rx_first_pre_ok <= 1'b1;
            end
        end

        if (r4_mon_clr) begin
            r4_rx_first_pre_ok   <= 1'b0;
            r4_saw_cdc1_rst_busy <= 1'b0;
            r4_saw_cdc2_rst_busy <= 1'b0;
            r4_saw_cdc3_rst_busy <= 1'b0;
            r4_saw_cdc4_rst_busy <= 1'b0;
        end else if (r4_mon_en) begin
            if (tx_cdc1_busy_w === 1'b1) r4_saw_cdc1_rst_busy <= 1'b1;
            if (tx_cdc2_busy_w === 1'b1) r4_saw_cdc2_rst_busy <= 1'b1;
            if (rx_cdc3_busy_w === 1'b1) r4_saw_cdc3_rst_busy <= 1'b1;
            if (rx_cdc4_busy_w === 1'b1) r4_saw_cdc4_rst_busy <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // Monitor C (clk_100m): R4 Pipe Readiness / rx0_clk Pause & R5 Observed
    //   Datapath Reset + SFP2 Readiness Drop + SFP1 Uninterrupted Health Proof
    // -------------------------------------------------------------------------
    reg     rx0_clk_tog_flag = 1'b0;
    always @(posedge clk_rx) rx0_clk_tog_flag <= ~rx0_clk_tog_flag;

    reg     rx0_tog_sync_d1           = 1'b0;
    integer cur_rx0_pause_100m_cyc    = 0;
    integer r4_max_rx0_pause_100m_cyc = 0;
    integer r4_clk200_delta_in_pause  = 0;
    integer clk200_snap_at_pause      = 0;
    reg     r4_saw_tx_pipe_busy       = 1'b0;
    reg     r4_saw_rx_pipe_busy       = 1'b0;

    // [Rev 1.4] Genuine R5 Fault-Execution & Recovery Observation Latches
    reg     r5_saw_dp_rst_in_egress   = 1'b0;
    reg     r5_saw_gth_rdy_drop       = 1'b0;
    reg     r5_saw_pipe_rdy_drop      = 1'b0;
    reg     r5_saw_full_sfp2_relock   = 1'b0;
    integer r5_iso_err_100m           = 0;

    always @(posedge clk_100m) begin
        rx0_tog_sync_d1 <= rx0_clk_tog_flag;
        if (r4_mon_clr) begin
            cur_rx0_pause_100m_cyc    <= 0;
            r4_max_rx0_pause_100m_cyc <= 0;
            r4_clk200_delta_in_pause  <= 0;
            r4_saw_tx_pipe_busy       <= 1'b0;
            r4_saw_rx_pipe_busy       <= 1'b0;
        end else if (r4_mon_en) begin
            if (u_dut.tx_pipe_xfer_ready_w === 1'b0) r4_saw_tx_pipe_busy <= 1'b1;
            if (u_dut.rx_pipe_xfer_ready_w === 1'b0) r4_saw_rx_pipe_busy <= 1'b1;

            if (rx0_clk_tog_flag === rx0_tog_sync_d1) begin
                if (cur_rx0_pause_100m_cyc == 0)
                    clk200_snap_at_pause <= clk200_heartbeat_cnt;
                cur_rx0_pause_100m_cyc <= cur_rx0_pause_100m_cyc + 1;
                if ((cur_rx0_pause_100m_cyc + 1) > r4_max_rx0_pause_100m_cyc) begin
                    r4_max_rx0_pause_100m_cyc <= cur_rx0_pause_100m_cyc + 1;
                    r4_clk200_delta_in_pause  <= clk200_heartbeat_cnt - clk200_snap_at_pause;
                end
            end else begin
                cur_rx0_pause_100m_cyc <= 0;
            end
        end

        if (r5_mon_clr) begin
            r5_saw_dp_rst_in_egress <= 1'b0;
            r5_saw_gth_rdy_drop     <= 1'b0;
            r5_saw_pipe_rdy_drop    <= 1'b0;
            r5_saw_full_sfp2_relock <= 1'b0;
            r5_iso_err_100m         <= 0;
        end else if (mon_r5_iso_en) begin
            if ((u_dut.shared_qpll0_lock !== 1'b1) || (u_dut.eth_reset !== 1'b0) ||
                (u_dut.eth_datapath_rst_n !== 1'b1) || (u_dut.eth_core_status[0] !== 1'b1))
                r5_iso_err_100m <= r5_iso_err_100m + 1;

            if ((u_dut.fso_ext_tx_dp_rst === 1'b1) && (u_dut.fso_ext_rx_dp_rst === 1'b1) &&
                (xgmii_active_w === 1'b1))
                r5_saw_dp_rst_in_egress <= 1'b1;

            if ((u_dut.gth_tx_ready === 1'b0) && (u_dut.gth_rx_ready === 1'b0))
                r5_saw_gth_rdy_drop <= 1'b1;

            if ((u_dut.tx_pipe_xfer_ready_w === 1'b0) && (u_dut.rx_pipe_xfer_ready_w === 1'b0))
                r5_saw_pipe_rdy_drop <= 1'b1;

            if (r5_saw_gth_rdy_drop && r5_saw_pipe_rdy_drop &&
                (u_dut.gth_tx_ready === 1'b1) && (u_dut.gth_rx_ready === 1'b1) &&
                (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) &&
                (rx_preamble_locked === 1'b1) &&
                (u_dut.tx_pipe_xfer_ready_w === 1'b1) && (u_dut.rx_pipe_xfer_ready_w === 1'b1))
                r5_saw_full_sfp2_relock <= 1'b1;
        end
    end

// -------------------------------------------------------------------------
    // Monitor D (clk_tx): Causal Outbound Header ACK & Flush Tracker, R3 DAT2
    //   Check, R4 478W Snapshot + Margin, Cleanup Replay Monitor, C2 Race, and
    //   T2 / T1 Persistent Normative Timeout Monitors
    // -------------------------------------------------------------------------
    reg [8:0]  tx_data_beat_idx            = 9'd0;
    // R3 Structural DAT2 Identity Monitors (Packet ID 2 Continuation)
    reg        r3_tx_chk_en                = 1'b0;
    reg        r3_dat2_w0_ab_len100_ok     = 1'b0;
    reg        r3_dat2_w1_no_cdef_ok       = 1'b0;
    reg        r3_dat2_w24_pkt2_marker_ok  = 1'b0;

    // R4 Complete 478-Word Snapshot, Observed Drain Margin & Replay Monitors
    reg        r4_track_arm                = 1'b0;
    reg        r4_req_active               = 1'b0;
    reg        r4_alloc_captured           = 1'b0;
    reg [15:0] r4_init_txfn                = 16'd0;
    reg [15:0] r4_init_ddr4_addr           = 16'd0;
    reg [3:0]  r4_phys_slot                = 4'd0;
    reg [1:0]  r4_trk_idx                  = 2'd0;
    reg [15:0] r4_sink_before              = 16'd0;
    reg [8:0]  r4_fault_req_beat           = 9'd0;
    reg [8:0]  r4_sink_drop_beat           = 9'd0;
    reg        r4_sink_drop_mid_seen       = 1'b0;
    reg        r4_snap_started_seen        = 1'b0;
    reg [9:0]  r4_snap_wr_beats            = 10'd0;
    reg        r4_snap_tlast_at_477        = 1'b0;
    reg        r4_hit_active_data_frame    = 1'b0;
    reg        r4_snapshot_finished_ok     = 1'b0;
    reg        r4_tag_lost_during_rst_err  = 1'b0;
    reg        r4_await_post_rec_sof       = 1'b0;
    reg        r4_tx_first_word_is_sof     = 1'b0;
    reg        r4_ctrl_nak_rx_by_tx        = 1'b0;
    reg        r4_retx_used_same_slot      = 1'b0;
    reg [9:0]  r4_retx_rd_beats            = 10'd0;
    reg        r4_retx_tlast_at_477        = 1'b0;

    // C2 Same-Edge ACK Priority Monitors
    reg        c2_mon_en                   = 1'b0, c2_mon_clr = 1'b0;
    reg [15:0] c2_target_txfn              = 16'd0;
    reg        c2_edge_armed               = 1'b0;
    reg        c2_edge_hit_latched         = 1'b0;
    reg        c2_verified_post_nba        = 1'b0;
    reg        c2_spurious_retx_err        = 1'b0;
    reg [1:0]  c2_lat_idx                  = 2'd0;
    reg [2:0]  c2_lat_retx                 = 3'd0;

    // T2 Normative Automatic Lost-ACK Timeout Monitors (Zero Artificial NAK!)
    reg        t2_mon_clr                  = 1'b0;
    reg        t2_mon_en                   = 1'b0;
    reg [15:0] t2_target_txfn              = 16'd0;
    reg [3:0]  t2_target_slot              = 4'd0;
    integer t2_record=-1;

    reg mon_t1_clr=0,mon_t1_en=0;
    wire t1_ref_locked,t1_exp_seen,t1_sched_seen,t1_accept_seen;
    wire t1_timer_error,t1_counter_observed_ok,t1_time_observed_ok;
    wire t2_ref_locked,t2_exp_seen,t2_sched_seen,t2_accept_seen;
    wire t2_timer_error,t2_counter_observed_ok,t2_time_observed_ok;
    wire [15:0] t1_timer_txfn,t2_timer_txfn;
    wire [1:0] t1_timer_tracker,t2_timer_tracker;
    wire [3:0] t1_timer_slot,t2_timer_slot;
    wire t1_allocation_observed_ok,t2_allocation_observed_ok;
    wire [31:0] t1_tx_trig_dec_cnt,t1_dec_pulses_at_expiry,t1_dec_pulses_at_sched,t1_dec_pulses_at_accept;
    wire [31:0] t1_timeout_retx_cnt,t2_tx_trig_dec_cnt,t2_dec_pulses_at_expiry,t2_dec_pulses_at_sched,t2_dec_pulses_at_accept,t2_timeout_retx_cnt;
    real t1_ref_launch_ns,t1_expiry_span_ns,t1_sched_span_ns,t1_accept_span_ns;
    real t2_ref_launch_ns,t2_expiry_span_ns,t2_sched_span_ns,t2_accept_span_ns;
    real t1_exp_to_sched_ns;
    assign t1_exp_to_sched_ns=t1_sched_span_ns-t1_expiry_span_ns;
    real t1_exp_to_accept_ns;
    assign t1_exp_to_accept_ns=t1_accept_span_ns-t1_expiry_span_ns;
    wire t1_prereq_healthy_and_clear=(tx_link_ready_w===1'b1);
    wire [31:0] t1_early_retx_err=u_timer_t1.early_error_count;
    wire [31:0] t1_unexpected_nak_err=u_timer_t1.nak_error_count;
    wire [3:0] timer_tracker_valid;
    wire [63:0] timer_tracker_txfn,timer_tracker_value;
    wire [15:0] timer_tracker_slot;
    genvar tv;
    generate for(tv=0;tv<4;tv=tv+1) begin : gen_timer_observer_probes
        assign timer_tracker_valid[tv]=u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[tv];
        assign timer_tracker_txfn[tv*16 +: 16]=u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[tv];
        assign timer_tracker_value[tv*16 +: 16]=u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_timer[tv];
        assign timer_tracker_slot[tv*4 +: 4]=u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_slot[tv];
    end endgenerate

    batch2_recovery_timer_v15 u_timer_t1 (
        .clk(clk_tx),.clear(mon_t1_clr),.enable(mon_t1_en),.rst_n(u_dut.rst_n_tx0),
        .new_data_accept(arq_launch_acc_w && arq_ctrl_state==3'd4),
        .new_txfn(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.global_txfn),
        .new_tracker(arq_target_idx),
        .new_slot(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.alloc_phys_slot),
        .allocation_pulse(tx_ddr4_wr_req),.allocation_txfn(tx_txfn_w),.allocation_addr(tx_ddr4_addr_w),
        .tracker_slot(timer_tracker_slot),.frame_tick(tx_trig_gen),.state(arq_ctrl_state),
        .launch_accepted(arq_launch_acc_w),.selected_txfn(arq_target_txfn),
        .replay_pulse(tx_trig_gen && tx_mux_sel_w==2'b11),.replay_txfn(tx_txfn_w),
        .feedback_valid(arq_ctrl_rx_valid),.feedback_ack(arq_ctrl_rx_ack),.feedback_txfn(arq_ctrl_rx_rxfn),
        .tracker_valid(timer_tracker_valid),.tracker_txfn(timer_tracker_txfn),.tracker_timer(timer_tracker_value),
        .link_ready(tx_link_ready_w),.mgmt_busy(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.mgmt_in_flight),
        .ref_locked(t1_ref_locked),.target_txfn(t1_timer_txfn),.target_tracker(t1_timer_tracker),
        .target_slot(t1_timer_slot),.allocation_ok(t1_allocation_observed_ok),
        .expiry_seen(t1_exp_seen),.schedule_seen(t1_sched_seen),.accept_seen(t1_accept_seen),
        .error_sticky(t1_timer_error),.counter_ok(t1_counter_observed_ok),.time_ok(t1_time_observed_ok),
        .tick_count(t1_tx_trig_dec_cnt),.ticks_at_expiry(t1_dec_pulses_at_expiry),
        .ticks_at_schedule(t1_dec_pulses_at_sched),.ticks_at_accept(t1_dec_pulses_at_accept),
        .retry_count(t1_timeout_retx_cnt),.origin_ns(t1_ref_launch_ns),
        .expiry_span_ns(t1_expiry_span_ns),.schedule_span_ns(t1_sched_span_ns),.accept_span_ns(t1_accept_span_ns)
    );
    batch2_recovery_timer_v15 u_timer_t2 (
        .clk(clk_tx),.clear(t2_mon_clr),.enable(t2_mon_en),.rst_n(u_dut.rst_n_tx0),
        .new_data_accept(arq_launch_acc_w && arq_ctrl_state==3'd4),
        .new_txfn(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.global_txfn),
        .new_tracker(arq_target_idx),
        .new_slot(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.alloc_phys_slot),
        .allocation_pulse(tx_ddr4_wr_req),.allocation_txfn(tx_txfn_w),.allocation_addr(tx_ddr4_addr_w),
        .tracker_slot(timer_tracker_slot),.frame_tick(tx_trig_gen),.state(arq_ctrl_state),
        .launch_accepted(arq_launch_acc_w),.selected_txfn(arq_target_txfn),
        .replay_pulse(tx_trig_gen && tx_mux_sel_w==2'b11),.replay_txfn(tx_txfn_w),
        .feedback_valid(arq_ctrl_rx_valid),.feedback_ack(arq_ctrl_rx_ack),.feedback_txfn(arq_ctrl_rx_rxfn),
        .tracker_valid(timer_tracker_valid),.tracker_txfn(timer_tracker_txfn),.tracker_timer(timer_tracker_value),
        .link_ready(tx_link_ready_w),.mgmt_busy(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.mgmt_in_flight),
        .ref_locked(t2_ref_locked),.target_txfn(t2_timer_txfn),.target_tracker(t2_timer_tracker),
        .target_slot(t2_timer_slot),.allocation_ok(t2_allocation_observed_ok),
        .expiry_seen(t2_exp_seen),.schedule_seen(t2_sched_seen),.accept_seen(t2_accept_seen),
        .error_sticky(t2_timer_error),.counter_ok(t2_counter_observed_ok),.time_ok(t2_time_observed_ok),
        .tick_count(t2_tx_trig_dec_cnt),.ticks_at_expiry(t2_dec_pulses_at_expiry),
        .ticks_at_schedule(t2_dec_pulses_at_sched),.ticks_at_accept(t2_dec_pulses_at_accept),
        .retry_count(t2_timeout_retx_cnt),.origin_ns(t2_ref_launch_ns),
        .expiry_span_ns(t2_expiry_span_ns),.schedule_span_ns(t2_sched_span_ns),.accept_span_ns(t2_accept_span_ns)
    );

    always @(posedge clk_tx) begin
        if (prod_bridge_err_mon_en &&
            (u_dut.front_end_inst.ingress_admission.guard.underflow_count != 32'd0))
            sticky_prod_ing_dst <= 1'b1;

        if (!u_dut.rst_n_tx0) begin
            tx_data_beat_idx <= 9'd0;
        end else begin
            if (tx_trig_gen) begin
                tx_data_beat_idx <= 9'd0;
                end else begin
                if (tx_pld_tvalid && tx_pld_tready && (tx_mux_sel_w == 2'b01)) begin
                    if (tx_pld_tlast) tx_data_beat_idx <= 9'd0;
                    else              tx_data_beat_idx <= tx_data_beat_idx + 9'd1;
                end

            end

        end

        // R3 Structural DAT2 Verification on Outbound Framer Payload Stream
        if (!r3_tx_chk_en) begin
            r3_dat2_w0_ab_len100_ok    <= 1'b0;
            r3_dat2_w1_no_cdef_ok      <= 1'b0;
            r3_dat2_w24_pkt2_marker_ok <= 1'b0;
        end else if (tx_pld_tvalid && tx_pld_tready &&
                     (tx_mux_sel_w == 2'b01) && (tx_txfn_w == r3_dat2a_txfn)) begin
            if (tx_data_beat_idx == 9'd0)
                r3_dat2_w0_ab_len100_ok <= (tx_pld_tdata[31:24] == 8'hAB) &&
                                           (tx_pld_tdata[13:0]  == 14'd100);
            if (tx_data_beat_idx == 9'd1)
                r3_dat2_w1_no_cdef_ok <= (tx_pld_tdata[31:16] != 16'hCDEF);
            if (tx_data_beat_idx == 9'd24)
                r3_dat2_w24_pkt2_marker_ok <= (tx_pld_tdata == {16'hFA11, 16'd2});
        end

        // R4 Complete 478-Word Snapshot, Observed Drain Margin, Retention & Replay
        if (r4_mon_clr) begin
            r4_alloc_captured          <= 1'b0;
            r4_init_txfn               <= 16'd0;
            r4_init_ddr4_addr          <= 16'd0;
            r4_phys_slot               <= 4'd0;
            r4_trk_idx                 <= 2'd0;
            r4_sink_before             <= tx_sink_drained_w;
            r4_fault_req_beat          <= 9'd0;
            r4_sink_drop_beat          <= 9'd0;
            r4_sink_drop_mid_seen      <= 1'b0;
            r4_snap_started_seen       <= 1'b0;
            r4_snap_wr_beats           <= 10'd0;
            r4_snap_tlast_at_477       <= 1'b0;
            r4_hit_active_data_frame   <= 1'b0;
            r4_snapshot_finished_ok    <= 1'b0;
            r4_tag_lost_during_rst_err <= 1'b0;
            r4_await_post_rec_sof      <= 1'b0;
            r4_tx_first_word_is_sof    <= 1'b0;
            r4_ctrl_nak_rx_by_tx       <= 1'b0;
            r4_retx_used_same_slot     <= 1'b0;
            r4_retx_rd_beats           <= 10'd0;
            r4_retx_tlast_at_477       <= 1'b0;
        end else if (r4_track_arm) begin
            if (!r4_alloc_captured && tx_ddr4_wr_req && (tx_mux_sel_w == 2'b01)) begin
                r4_alloc_captured <= 1'b1;
                r4_init_txfn      <= tx_txfn_w;
                r4_init_ddr4_addr <= tx_ddr4_addr_w;
                r4_phys_slot      <= tx_ddr4_addr_w[3:0];
                r4_trk_idx        <= arq_target_idx;
                r4_sink_before    <= tx_sink_drained_w;
            end

            if (r4_alloc_captured && !r4_snapshot_finished_ok) begin
                if (snap_writing_st && (snap_wr_slot == r4_phys_slot))
                    r4_snap_started_seen <= 1'b1;

                if (snap_ram_wr_en && (snap_wr_slot == r4_phys_slot)) begin
                    r4_snap_wr_beats <= r4_snap_wr_beats + 10'd1;
                    if (snap_s_tlast && (snap_wr_wptr == 9'd477) && (r4_snap_wr_beats == 10'd477))
                        r4_snap_tlast_at_477 <= 1'b1;
                    else if (snap_s_tlast && (snap_wr_wptr != 9'd477))
                        r4_snap_tlast_at_477 <= 1'b0;
                end

                if (r4_snap_started_seen && !snap_writing_st && !tx_snap_busy_w &&
                    (r4_snap_wr_beats == 10'd478) && r4_snap_tlast_at_477 &&
                    (tx_sink_drained_w > r4_sink_before)) begin
                    r4_snapshot_finished_ok <= 1'b1;
                end
            end

            if (r4_req_active && !r4_hit_active_data_frame &&
                (tx_mux_sel_w == 2'b01) && tx_pld_tvalid && !tx_pld_tlast &&
                (tx_data_beat_idx >= 9'd16) && (tx_data_beat_idx <= 9'd450)) begin
                r4_hit_active_data_frame <= 1'b1;
                r4_fault_req_beat        <= tx_data_beat_idx;
            end

            if (r4_alloc_captured && !r4_sink_drop_mid_seen &&
                (tx_link_ready_w === 1'b0) && (tx_mux_sel_w == 2'b01) &&
                tx_pld_tvalid && !tx_pld_tlast) begin
                r4_sink_drop_mid_seen <= 1'b1;
                r4_sink_drop_beat     <= tx_data_beat_idx;
            end

            if (r4_snapshot_finished_ok && !r4_retx_used_same_slot &&
                ((u_dut.tx_pipe_xfer_ready_w === 1'b0) || r4_req_active)) begin
                if (!snap_tag_valid_map[r4_phys_slot] ||
                    (u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.slot_txfn_tag[r4_phys_slot] !== r4_init_ddr4_addr) ||
                    !u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[r4_trk_idx] ||
                    (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[r4_trk_idx] !== r4_init_txfn)) begin
                    r4_tag_lost_during_rst_err <= 1'b1;
                end
            end

            if (u_dut.tx_pipe_xfer_ready_w === 1'b0) begin
                if (r4_snapshot_finished_ok)
                    r4_await_post_rec_sof <= 1'b1;
            end else if (r4_await_post_rec_sof && u_dut.u_gth64b66b_tx.elast_we) begin
                r4_await_post_rec_sof   <= 1'b0;
                r4_tx_first_word_is_sof <= (u_dut.u_gth64b66b_tx.wr_ptr == 12'd0) &&
                                           (u_dut.u_gth64b66b_tx.up_data_in == 32'h77AD_5B58);
            end

            if (r4_snapshot_finished_ok && arq_ctrl_rx_valid &&
                (!arq_ctrl_rx_ack) && (arq_ctrl_rx_rxfn == r4_init_txfn)) begin
                r4_ctrl_nak_rx_by_tx <= 1'b1;
            end

            if (r4_snapshot_finished_ok && tx_ddr4_rd_req &&
                (tx_ddr4_addr_w == r4_init_ddr4_addr) && (tx_txfn_w == r4_init_txfn)) begin
                r4_retx_used_same_slot <= 1'b1;
            end

            if (r4_retx_used_same_slot && snap_reading_st && (snap_rd_slot == r4_phys_slot) &&
                u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tvalid &&
                u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tready) begin
                r4_retx_rd_beats <= r4_retx_rd_beats + 10'd1;
                if (u_dut.sda_encoder_inst.u_eth_fso_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.m_axis_tlast &&
                    (r4_retx_rd_beats == 10'd477))
                    r4_retx_tlast_at_477 <= 1'b1;
            end
        end

        // C2 Post-NBA Synchronous Verification (Controller-Interface Race Scope)
        if (c2_mon_clr) begin
            c2_edge_armed        <= 1'b0;
            c2_edge_hit_latched  <= 1'b0;
            c2_verified_post_nba <= 1'b0;
            c2_spurious_retx_err <= 1'b0;
        end else if (c2_mon_en) begin
            if ((tx_ddr4_rd_req === 1'b1) || (tx_trig_gen && (tx_mux_sel_w == 2'b11)))
                c2_spurious_retx_err <= 1'b1;

            if (c2_edge_armed) begin
                c2_edge_armed <= 1'b0;
                if ((tx_ddr4_rd_req === 1'b0) &&
                    !(tx_trig_gen && (tx_mux_sel_w == 2'b11)) &&
                    !u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[c2_lat_idx] &&
                    (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_retx[c2_lat_idx] === c2_lat_retx)) begin
                    c2_verified_post_nba <= 1'b1;
                end
            end else if (!c2_edge_hit_latched &&
                         (arq_ctrl_state === 3'd2) &&
                         (arq_target_txfn === c2_target_txfn) &&
                         (tx_link_ready_w === 1'b1) &&
                         (arq_ctrl_rx_valid === 1'b1) &&
                         (arq_ctrl_rx_ack === 1'b1) &&
                         (arq_ctrl_rx_rxfn === c2_target_txfn)) begin
                c2_edge_armed       <= 1'b1;
                c2_edge_hit_latched <= 1'b1;
                c2_lat_idx          <= arq_target_idx;
                c2_lat_retx         <= arq_target_retx;
            end
        end

    end

    // -------------------------------------------------------------------------
    // Monitor E (clk_egr): Sticky Underflow, Continuous Packet-Beat Counter &
    //   Cutoff Calibration
    // -------------------------------------------------------------------------
    reg [15:0] cur_eg_pkt_beat            = 16'd0;
    reg        c3_pkt_beat_lock_first     = 1'b0;
    reg        c3_first_pkt_locked        = 1'b0;
    reg        meas_cutoff_lat_arm        = 1'b0;
    reg        prev_egr_gate_open_m       = 1'b0;
    integer    cur_cutoff_lat_cnt         = 0;
    integer    measured_cutoff_egr_cycles = 18;

    wire egr_commit_gate_open_m = (u_dut.eth_datapath_rst_n === 1'b1) &&
                                  (u_dut.back_end_inst.fmt_sub_rst_n === 1'b1) &&
                                  (u_dut.eth_core_status[0] === 1'b1) &&
                                  (u_dut.back_end_inst.stream_cdc.eff_epoch_healthy_m === 1'b1);

    always @(posedge clk_egr) begin
        prev_egr_gate_open_m <= egr_commit_gate_open_m;

        if (prod_bridge_err_mon_en &&
            (u_dut.back_end_inst.stream_cdc.bridge.underflow_count != 32'd0))
            sticky_prod_egr_dst <= 1'b1;

        if (!u_dut.eth_datapath_rst_n) begin
            cur_eg_pkt_beat     <= 16'd0;
            c3_first_pkt_locked <= 1'b0;
        end else if (!c3_pkt_beat_lock_first) begin
            c3_first_pkt_locked <= 1'b0;
            if ((pc2_xgmii_txc === 4'b0001) && (pc2_xgmii_txd === 32'h5555_55FB))
                cur_eg_pkt_beat <= 16'd1;
            else if ((cur_eg_pkt_beat > 16'd0) && (cur_eg_pkt_beat < 16'd490))
                cur_eg_pkt_beat <= cur_eg_pkt_beat + 16'd1;
            else
                cur_eg_pkt_beat <= 16'd0;
        end else begin
            if (!c3_first_pkt_locked) begin
                if ((pc2_xgmii_txc === 4'b0001) && (pc2_xgmii_txd === 32'h5555_55FB)) begin
                    c3_first_pkt_locked <= 1'b1;
                    cur_eg_pkt_beat     <= 16'd1;
                end else begin
                    cur_eg_pkt_beat     <= 16'd0;
                end
            end else if (cur_eg_pkt_beat < 16'd495) begin
                cur_eg_pkt_beat <= cur_eg_pkt_beat + 16'd1;
            end
        end

        if (!meas_cutoff_lat_arm) begin
            cur_cutoff_lat_cnt <= 0;
        end else if (prev_egr_gate_open_m && !egr_commit_gate_open_m) begin
            measured_cutoff_egr_cycles <= cur_cutoff_lat_cnt + 1;
            meas_cutoff_lat_arm        <= 1'b0;
        end else begin
            cur_cutoff_lat_cnt <= cur_cutoff_lat_cnt + 1;
        end
    end

    // =========================================================================
    // 5. ZERO-X VERDICT REGISTERS, DIAGNOSTIC DUMP & 5-INVARIANT CLEANUP TASK
    // =========================================================================
    reg hit_r2                  = 1'b0, pass_r2           = 1'b0;
    reg pass_c1a_near           = 1'b0, pass_c1a_exact478 = 1'b0;
    reg hit_c1a                 = 1'b0, pass_c1a          = 1'b0;
    reg hit_c1b                 = 1'b0, pass_c1b          = 1'b0;
    reg hit_c1                  = 1'b0, pass_c1           = 1'b0;
    reg hit_r3                  = 1'b0, pass_r3           = 1'b0;
    reg hit_r4                  = 1'b0, pass_r4           = 1'b0;
    reg hit_c2                  = 1'b0, pass_c2           = 1'b0;
    reg hit_r5                  = 1'b0;
    reg pass_r5_iso             = 1'b0, pass_r5_rec       = 1'b0, pass_r5_arq = 1'b0;
    reg pass_r5                 = 1'b0;
    reg hit_r6                  = 1'b0, pass_r6           = 1'b0;
    reg hit_c3a                 = 1'b0, pass_c3a          = 1'b0;
    reg hit_c3b                 = 1'b0, pass_c3b          = 1'b0;
    reg hit_c3                  = 1'b0, pass_c3           = 1'b0;
    reg hit_t2                  = 1'b0, pass_t2           = 1'b0;
    reg hit_r1                  = 1'b0, pass_r1           = 1'b0;
    reg hit_t1                  = 1'b0, pass_t1           = 1'b0;

    reg pass_t1_counter           = 1'b0;
    reg pass_t1_expiry_4080_exact = 1'b0;
    reg pass_t1_expiry_4079_rtl   = 1'b0;
    reg pass_t1_launch_4080_span  = 1'b0;
    reg pass_t1_relaunch_win      = 1'b0;
    reg pass_t1_post_fresh_pkt    = 1'b0;

    reg manifest_locked_ok        = 1'b0;
    reg directed_recovery_pass    = 1'b0;
    reg arq_nak_race_pass         = 1'b0;

    // Fail promptly after target establishment; do not spend the long wait
    // on a timer that already violated its independent count/identity contract.
    always @(negedge clk_tx) begin
        if(RUN_10MS_TIMEOUT==1 && hit_t2 && t2_mon_en && t2_timer_error)
            tb_abort("T2_TIMER_OBSERVER_ERROR_BEFORE_COMPLETION");
        if(RUN_10MS_TIMEOUT==1 && hit_r1 && mon_t1_en && t1_timer_error)
            tb_abort("T1_TIMER_OBSERVER_ERROR_BEFORE_COMPLETION");
    end

    function [8*14-1:0] st_label(input [2:0] st_code);
        begin
            case (st_code)
                ST_NOT_RUN:        st_label = "NOT RUN       ";
                ST_RUNNING:        st_label = "RUNNING       ";
                ST_PASS:           st_label = "PASS          ";
                ST_FAIL:           st_label = "FAIL          ";
                ST_TIMEOUT:        st_label = "TIMEOUT       ";
                ST_TARGET_NOT_HIT: st_label = "TARGET NOT HIT";
                default:           st_label = "UNKNOWN       ";
            endcase
        end
    endfunction

    task print_diagnostic_status_table(input [8*80-1:0] banner_tag);
        begin
            $display("\n--------------------------------------------------------------------------------");
            $display(" DIAGNOSTIC SNAPSHOT [%s] @ t=%0.1f ns (manifest_locked_ok=%0b)",
                     banner_tag, $realtime, manifest_locked_ok);
            $display(" -> U0=%s | U1=%s | R2=%s | C1-A=%s | C1-B=%s",
                     st_label(st_u0), st_label(st_u1), st_label(st_r2), st_label(st_c1a), st_label(st_c1b));
            $display(" -> R3=%s | R4=%s | C2=%s | R5_ISO=%s | R5_REC=%s",
                     st_label(st_r3), st_label(st_r4), st_label(st_c2), st_label(st_r5_iso), st_label(st_r5_rec));
            $display(" -> R5_ARQ=%s | R6=%s | C3-A=%s | C3-B=%s | R1=%s",
                     st_label(st_r5_arq), st_label(st_r6), st_label(st_c3a), st_label(st_c3b), st_label(st_r1));
            $display(" -> T2_LOST_ACK=%s | T1_LOST_DATA=%s",
                     st_label(st_t2), st_label(st_t1));
            $display(" -> LinkState : GTH=%0b BlkLock=%0b PreLock=%0b TXLinkRdy=%0b PipeTX/RX=%0b/%0b",
                     gth_link_up, rx_block_locked, rx_preamble_locked, tx_link_ready_w,
                     u_dut.tx_pipe_xfer_ready_w, u_dut.rx_pipe_xfer_ready_w);
            $display(" -> ARQ/SCB   : BusyMap=0x%04h DelPend=0x%04h DelQCnt=%0d | Pkts=%0d LastID=%0d Err[D/O/W/X]=%0d/%0d/%0d/%0d",
                     tx_busy_bitmap, tx_slot_del_pend_w, tx_del_q_cnt_w, scb_clean_pkts, scb_last_pkt_id,
                     scb_dup_err, scb_order_err, scb_word_err, scb_healthy_xgmii_err);
            $display(" -> Timer observers: T1 err=%b [early/nak/value/id]=%0d/%0d/%0d/%0d | T2 err=%b [early/nak/value/id]=%0d/%0d/%0d/%0d",
                t1_timer_error,u_timer_t1.early_error_count,u_timer_t1.nak_error_count,u_timer_t1.timer_error_count,u_timer_t1.identity_error_count,
                t2_timer_error,u_timer_t2.early_error_count,u_timer_t2.nak_error_count,u_timer_t2.timer_error_count,u_timer_t2.identity_error_count);
            $display(" -> R5 actual reset TX/RX/egress=%b/%b/%b stable=%0d | Ledger records=%0d error=%b",
                r5_actual_tx_reset_seen,r5_actual_rx_reset_seen,r5_actual_reset_in_egress,r5_stable_100m_cycles,u_ledger.count,ledger_error);
            $display("--------------------------------------------------------------------------------\n");
        end
    endtask

`define WAIT_SCEN(BLK_NAME, COND_EXPR, TIMEOUT_NS, SCEN_STR, ST_VAR) \
    fork : BLK_NAME \
        begin \
            wait((COND_EXPR) === 1'b1); \
            disable BLK_NAME; \
        end \
        begin \
            #(TIMEOUT_NS); \
            ST_VAR = ST_TIMEOUT; tb_failed = 1; \
            print_diagnostic_status_table(SCEN_STR); \
            $fatal(1, "[LOCAL TIMEOUT - %s] Condition failed within %0.1f ns at t=%0.1f ns!", SCEN_STR, TIMEOUT_NS, $realtime); \
        end \
    join

    // [Rev 1.5] Protected reconciliation shared by R5/R6/C3-A/C3-B.
    // The scope is an explicit half-open range of DATA allocation generations.
    // Genuine late ACK completion is legal; it never earns replay coverage.
    // For a pending transaction, no NAK is injected until all identity,
    // snapshot, application and emitted-header/fault prerequisites hold.
    integer last_closure_pending=0, last_closure_late=0, last_closure_replays=0;
    integer r5_replayed_count=0, r5_late_ack_count=0;
    integer r6_replayed_count=0, c3a_replayed_count=0, c3b_replayed_count=0;
    integer cleanup_scope_begin=0, cleanup_scope_end=0;
    reg [15:0] cleanup_nak_txfn=0;
    reg cleanup_in_progress=0;
    reg cleanup_link_error=0;

    always @(posedge clk_100m)
        if(cleanup_in_progress && recovery_link_ready!==1'b1)
            cleanup_link_error<=1'b1;

    task tb_abort(input [8*80-1:0] reason);
        begin
            tb_failed=1;
            if(st_r5_arq==ST_RUNNING) st_r5_arq=ST_FAIL;
            if(st_r6==ST_RUNNING) st_r6=ST_FAIL;
            if(st_c3a==ST_RUNNING) st_c3a=ST_FAIL;
            if(st_c3b==ST_RUNNING) st_c3b=ST_FAIL;
            if(st_t2==ST_RUNNING) st_t2=ST_FAIL;
            if(st_t1==ST_RUNNING) st_t1=ST_FAIL;
            print_diagnostic_status_table(reason);
            $fatal(1,"[REV1.5.1 CHECK FAILED] %s",reason);
        end
    endtask

    task cleanup_flushed_return_acks_checked(
        input [31:0] exp_app_pkts,
        input integer scope_begin, scope_end,
        input integer natural_mode,
        output reg used_directed_nak,
        output reg all_5_invariants_ok,
        output integer cleaned_slots_out
    );
        integer r, s, wait_c, peer_wait;
        integer initial_replays;
        reg [15:0] pend_txfn;
        reg [3:0] pend_slot;
        reg [1:0] pend_tracker;
        reg live,injected_this_record;
        real deadline_ns;
        begin
          fork : cleanup_progress_guard
           begin
            #((natural_mode!=0)?12_800_000.0:800_000.0);
            tb_abort("CLEANUP_CLOCK_OR_PROGRESS_WATCHDOG");
           end
           begin
            used_directed_nak=0;all_5_invariants_ok=0;cleaned_slots_out=0;
            last_closure_pending=0;last_closure_late=0;last_closure_replays=0;
            @(negedge clk_rx);#0.2;
            if(scb_clean_pkts!==exp_app_pkts || scb_all_err_zero!==1'b1 ||
               ledger_error!==1'b0 || recovery_link_ready!==1'b1)
                tb_abort("CLEANUP_APPLICATION_OR_LINK_PRECONDITION");
            if(scope_begin<0 || scope_end<=scope_begin || scope_end>u_ledger.count)
                tb_abort("CLEANUP_ALLOCATION_SCOPE_INVALID");
            // Reject X/Z and unrelated or MGMT trackers before any feedback force.
            for(s=0;s<TRK_DEPTH_TB;s=s+1) begin
                if(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[s]!==1'b0 &&
                   u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[s]!==1'b1)
                    tb_abort("CLEANUP_UNKNOWN_TRACK_VALID");
                if(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[s]===1'b1) begin
                    if(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_is_mgmt[s]!==1'b0)
                        tb_abort("CLEANUP_PENDING_MGMT_NOT_DATA_SCOPE");
                    r=u_ledger.find_record(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[s]);
                    if(r<scope_begin || r>=scope_end) tb_abort("CLEANUP_UNBOUND_FULL_TXFN");
                    if(u_ledger.rec_tracker[r]!==s[1:0] ||
                       u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_slot[s]!==u_ledger.rec_addr[r][3:0])
                        tb_abort("CLEANUP_TRACKER_SLOT_GENERATION_MISMATCH");
                    last_closure_pending=last_closure_pending+1;
                end
            end
            cleanup_in_progress=1;
            // Grace permits a genuine return ACK already in flight to complete.
            wait_c=0;
            while((tx_busy_bitmap!==16'd0 || tx_slot_del_pend_w!==16'd0 || tx_del_q_cnt_w!==5'd0) && wait_c<8000) begin
                @(negedge clk_tx);wait_c=wait_c+1;
            end
            for(r=scope_begin;r<scope_end;r=r+1) begin
                pend_txfn=u_ledger.rec_txfn[r];pend_slot=u_ledger.rec_addr[r][3:0];
                pend_tracker=u_ledger.rec_tracker[r];initial_replays=u_ledger.replays[r];
                injected_this_record=0;
                if(u_ledger.rx_accepted[r]!==1'b1 || u_ledger.writes[r]!=478 ||
                   u_ledger.write_last_ok[r]!==1'b1 || u_ledger.replay_error[r]!==1'b0)
                    tb_abort("CLEANUP_REQUIRES_VERIFIED_DATA_AND_COMPLETE_SNAPSHOT");

                live=(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[pend_tracker]===1'b1) &&
                     (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[pend_tracker]===pend_txfn);
                if(live && u_ledger.peer_acks[r]==0 && u_ledger.ctrl_acks[r]==0) begin
                    if(u_ledger.candidate_ok(r)!==1'b1) begin
                        u_ledger.dump_record(r);
                        if(st_r5_arq==ST_RUNNING) st_r5_arq=ST_TARGET_NOT_HIT;
                        if(st_r6==ST_RUNNING) st_r6=ST_TARGET_NOT_HIT;
                        if(st_c3a==ST_RUNNING) st_c3a=ST_TARGET_NOT_HIT;
                        if(st_c3b==ST_RUNNING) st_c3b=ST_TARGET_NOT_HIT;
                        tb_abort("CLEANUP_TARGET_NOT_HIT_NO_ORDERED_ACK_FAULT_EVIDENCE");
                    end
                    if(natural_mode==0) begin
                        // Never overwrite a real peer feedback beat. Recheck ACK
                        // and tracker state after waiting, closing the late-ACK race.
                        peer_wait=0;
                        @(negedge clk_rx);#0.2;
                        while(u_dut.peer_fb_ack_valid!==1'b0 && peer_wait<256) begin
                            @(negedge clk_rx);#0.2;peer_wait=peer_wait+1;
                        end
                        if(u_ledger.peer_acks[r]==0 && u_ledger.ctrl_acks[r]==0 &&
                           u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[pend_tracker]===1'b1) begin
                            if(u_dut.peer_fb_ack_valid!==1'b0) tb_abort("CLEANUP_PEER_INTERFACE_NOT_IDLE");
                            if(u_ledger.candidate_ok(r)!==1'b1 || scb_all_err_zero!==1'b1 ||
                               scb_clean_pkts!==exp_app_pkts ||
                               u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[pend_tracker]!==pend_txfn)
                                tb_abort("CLEANUP_PRE_INJECTION_RECHECK_FAILED");
                            cleanup_nak_txfn=pend_txfn;used_directed_nak=1;injected_this_record=1;
                            $display(" [%0.1f ns] [DIRECTED CLEANUP] Gen=%0d TXFN=%0d Slot=%0d [peer-interface NAK; NOT natural timeout]",
                                $realtime,u_ledger.rec_generation[r],pend_txfn,pend_slot);
                            force u_dut.peer_fb_rxfn=cleanup_nak_txfn;
                            force u_dut.peer_fb_ack=1'b0;
                            force u_dut.peer_fb_ack_valid=1'b1;
                            @(negedge clk_rx);#0.2;
                            release u_dut.peer_fb_rxfn;
                            release u_dut.peer_fb_ack;
                            release u_dut.peer_fb_ack_valid;
                        end
                    end
                end

                deadline_ns=$realtime+((natural_mode!=0)?12_000_000.0:120_000.0);
                while(u_ledger.closure_ok(r)!==1'b1 && $realtime<deadline_ns) begin
                    @(negedge clk_tx);
                    if(u_ledger.replay_error[r]!==1'b0 || u_ledger.duplicate_write_error[r]!==1'b0 ||
                       scb_all_err_zero!==1'b1 || scb_clean_pkts!==exp_app_pkts || cleanup_link_error!==1'b0)
                        tb_abort("CLEANUP_REPLAY_PAYLOAD_DUPLICATE_OR_LINK_ERROR");
                    if(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[pend_tracker]!==1'b0 &&
                       u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[pend_tracker]!==1'b1)
                        tb_abort("CLEANUP_UNKNOWN_TRACKER_DURING_COMPLETION");
                    if(u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[pend_tracker]===1'b0 &&
                       (u_ledger.peer_acks[r]==0 || u_ledger.ctrl_acks[r]==0))
                        tb_abort("CLEANUP_TRACKER_CLEARED_WITHOUT_REAL_ACK");
                end
                if(u_ledger.closure_ok(r)!==1'b1) begin
                    u_ledger.dump_record(r);tb_abort("CLEANUP_ACK_DELETE_OR_REPLAY_TIMEOUT");
                end
                if(u_ledger.replays[r]>0 && injected_this_record && u_ledger.ctrl_naks[r]==0)
                    tb_abort("CLEANUP_DIRECTED_REPLAY_WITHOUT_OBSERVED_NAK");
                if(natural_mode!=0 && u_ledger.ctrl_naks[r]!=0)
                    tb_abort("CLEANUP_NATURAL_MODE_RECEIVED_UNEXPECTED_NAK");
                if(u_ledger.replays[r]>0) last_closure_replays=last_closure_replays+1;
                else if(u_ledger.fault_candidate[r]) last_closure_late=last_closure_late+1;
                cleaned_slots_out=cleaned_slots_out+1;
                u_ledger.dump_record(r);
            end
            deadline_ns=$realtime+40_000.0;
            while((tx_busy_bitmap!==16'd0 || tx_slot_del_pend_w!==16'd0 || tx_del_q_cnt_w!==5'd0) && $realtime<deadline_ns)
                @(negedge clk_tx);
            if(tx_busy_bitmap!==16'd0 || tx_slot_del_pend_w!==16'd0 || tx_del_q_cnt_w!==5'd0)
                tb_abort("CLEANUP_DELETE_QUEUE_NOT_EMPTY");
            #10_000.0; // Observe late application duplicates for four frame intervals.
            if(scb_clean_pkts!==exp_app_pkts || scb_all_err_zero!==1'b1 ||
               cleanup_link_error!==1'b0 || ledger_error!==1'b0)
                tb_abort("CLEANUP_POST_COMPLETION_INTEGRITY");
            cleanup_in_progress=0;all_5_invariants_ok=1;
            $display(" [CLEANUP COVERAGE] DATA=%0d InitiallyPending=%0d Replay=%0d LateACK=%0d NaturalMode=%0d",
                cleaned_slots_out,last_closure_pending,last_closure_replays,last_closure_late,natural_mode);
            if(last_closure_replays==0)
                $display(" [LOST-ACK REPLAY COVERAGE] NOT EXERCISED in this cleanup; legal ACK completion is not replay proof.");
            disable cleanup_progress_guard;
           end
          join
        end
    endtask

    initial begin
        if (RUN_10MS_TIMEOUT != 0) begin
            #(19_000_000 + ((R5_NATURAL_ACK_TIMEOUT!=0)?12_000_000:0));
            tb_failed=1;
            print_diagnostic_status_table("GLOBAL_WATCHDOG_19MS");
            $fatal(1, "[GLOBAL WATCHDOG] Full Recovery + Normative Timeout exceeded 19.0 ms! (clean_pkts=%0d)", scb_clean_pkts);
        end else begin
            #(4_500_000 + ((R5_NATURAL_ACK_TIMEOUT!=0)?12_000_000:0));
            tb_failed=1;
            print_diagnostic_status_table("GLOBAL_WATCHDOG_4.5MS");
            $fatal(1, "[GLOBAL WATCHDOG] Fast Recovery + Race profile exceeded 4.5 ms! (clean_pkts=%0d)", scb_clean_pkts);
        end
    end

    // =========================================================================
    // 6. MAIN DIRECTED RECOVERY, RACE & NORMATIVE TIMEOUT SEQUENCER
    // =========================================================================
    integer    base_defr_w, base_reord_w, r2_slip_lat_cyc;
    integer    c1a_trig_idx, c1a_iter, c1a_step_delta, c1b_trig_idx, r1_trig_idx;
    integer    c3a_trig_beat, c3b_trig_beat;
    integer    r5_cleaned_cnt, r6_cleaned_cnt, c3a_cleaned_cnt, c3b_cleaned_cnt;
    reg        r2_drain_still_active;
    reg        c1a_ll_ok_accum;
    reg        r5_used_cln, r5_cln_ok;
    reg        r6_used_cln, r6_cln_ok;
    reg        c3a_used_cln, c3a_cln_ok;
    reg        c3b_used_cln, c3b_cln_ok;
    reg [5:0]  r6_term_before, c3a_term_before, c3a_sealed_delta;
    reg [5:0]  c3b_term_before, c3b_sealed_delta;
    reg [1:0]  t2_trk_idx;
    reg [15:0] r1_pkt_id, t1_fresh_pkt_id, t1_fresh_pkt_txfn;
    reg [31:0] r1_exp_pre_pkts;
    real       t1_exp_dev_vs_4080_ns, t1_acc_dev_vs_4080_ns;

    initial begin
        if((RUN_10MS_TIMEOUT!=0 && RUN_10MS_TIMEOUT!=1) ||
           (R5_NATURAL_ACK_TIMEOUT!=0 && R5_NATURAL_ACK_TIMEOUT!=1))
            tb_abort("INVALID_TB_PROFILE_PARAMETER");
        // Check production manifest lock IMMEDIATELY at t=0 (never left 'X'!)
        manifest_locked_ok = (u_dut.SIM_MODE == 0) && (u_dut.LOOPBACK_ARQ_DIRECT == 0) &&
                             (u_dut.ARQ_SIM_SCALE_ENABLE == 0) && (u_dut.ARQ_HOLDOFF_CFG == 8'd255) &&
                             (u_dut.ARQ_HOLDOFF_MULT == 16) && (u_dut.ARQ_MAX_RETX == 3'd5);

        $display("\n================================================================================");
        if(manifest_locked_ok!==1'b1) tb_abort("PRODUCTION_MANIFEST_MISMATCH");
        $display(" STARTING tb_SDAOISL_batch2_recovery (REV 1.5.1 | RUN_10MS_TIMEOUT=%0d R5_NATURAL_ACK_TIMEOUT=%0d)",RUN_10MS_TIMEOUT,R5_NATURAL_ACK_TIMEOUT);
        $display(" -> Early Manifest Lock Check : PASS=%0b (SIM_MODE=0 | DIRECT=0 | SCALE=0 | 255x16 | MaxRetx=5)",
                 manifest_locked_ok);
        $display("================================================================================\n");

        // ---------------------------------------------------------------------
        // SCENARIOS U0 & U1: Bridge Boundary, 4,000W Admission & 31-Pkt Queue
        // ---------------------------------------------------------------------
        st_u0    = ST_RUNNING;
        st_u1    = ST_RUNNING;
        u0_start = 1'b1;
        u1_start = 1'b1;
        `WAIT_SCEN(wt_u0_done, (u0_done_ok === 1'b1), 80_000.0,  "U0_ETH_CDC_BOUNDARY", st_u0)
        `WAIT_SCEN(wt_u1_done, (u1_done_ok === 1'b1), 120_000.0, "U1_ETH_CDC_PRESSURE", st_u1)
        st_u0 = (!u0_target_hit_ok) ? ST_TARGET_NOT_HIT : (u0_pass_ok ? ST_PASS : ST_FAIL);
        st_u1 = (!u1_target_hit_ok) ? ST_TARGET_NOT_HIT : (u1_pass_ok ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [U0 BRIDGE BOUNDARY]  TargetHit=%0b PASS=%0b (Good=%0d/36 Drop=%0d Ovfl=%0d Udfl=%0d StickyErr=%0b)",
                 $realtime, u0_target_hit_ok, u0_pass_ok, u0_good_pkts, u0_dropped, u0_overflow, u0_underflow, u0_sticky_err);
        $display(" [%0.1f ns] [U1 BRIDGE ADMISSION] TargetHit=%0b PASS=%0b (4096W_AdmPeak=%0dW OutPktsAtPause=%0d DescCnt=%0d TBReplay=%0d StickyErr=%0b)",
                 $realtime, u1_target_hit_ok, u1_pass_ok, u1_peak_occ, u1_out_pkts, u1_desc_cnt, u1_replayed_pkts, u1_sticky_err);

        // Cold bring-up of Shared QPLL0 + SFP1 10GBASE-R + SFP2 SDA OISL
        st_r2 = ST_RUNNING;
        `WAIT_SCEN(wt_cold_boot, (dut_eth_steady_locked && pc_eth_steady_locked &&
                   (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1)),
                   150_000.0, "INITIAL_LINK_BRINGUP", st_r2)
        prod_bridge_err_mon_en = 1'b1;
        repeat (100) @(posedge pc_nic_clk);
        $display(" [%0.1f ns] [LINK UP] SFP1 10GBASE-R Steady & SFP2 SDA OISL Locked (RX_ExpTXFN=%0d)!",
                 $realtime, reord_exp_txfn);

        // ---------------------------------------------------------------------
        // SCENARIO R2 (Packet ID 0): Post-Commit Drain Retention
        // ---------------------------------------------------------------------
        base_defr_w  = defr_total_words_rx;
        base_reord_w = reord_total_words_rx;
        @(posedge clk_rx); ll_mon_clr <= 1'b1; @(posedge clk_rx); ll_mon_clr <= 1'b0; ll_mon_en <= 1'b1;

        u_nic_scb.send_unique_pkt(16'd0, 16'd475);

        `WAIT_SCEN(wt_r2_drain, ((defr_drain_ftype == 2'b01) && (crc_drain_act === 1'b1) && (crc_rd_idx == 9'd30)),
                   60_000.0, "R2_WAIT_DRAIN_ACTIVE", st_r2)
        r2_slip_lat_cyc   = 0;
        opt_invert_serial = 1'b1;
        while ((rx_block_locked === 1'b1) && (r2_slip_lat_cyc < 400)) begin
            @(posedge clk_rx);
            r2_slip_lat_cyc = r2_slip_lat_cyc + 1;
        end
        #0.2;
        r2_drain_still_active = (rx_block_locked === 1'b0) && (crc_drain_act === 1'b1);
        repeat (12) @(posedge clk_rx);
        opt_invert_serial = 1'b0;

        `WAIT_SCEN(wt_r2_done, ((scb_clean_pkts == 32'd1) && (rx_block_locked === 1'b1) &&
                   (rx_preamble_locked === 1'b1) && (tx_busy_bitmap == 16'd0)), 100_000.0, "R2_RECOVERY_COMPLETE", st_r2)
        ll_mon_en <= 1'b0;

        hit_r2  = r2_drain_still_active && ll_saw_bad_sync_hdr && ll_saw_blk_lock_drop && ll_saw_rx_coord_act;
        pass_r2 = hit_r2 && ((defr_total_words_rx - base_defr_w) == 477) &&
                  ((reord_total_words_rx - base_reord_w) == 477) &&
                  (scb_last_pkt_id == 16'd0) && scb_all_err_zero;
        st_r2   = (!hit_r2) ? ST_TARGET_NOT_HIT : (pass_r2 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [R2 POST-COMMIT DRAIN] TargetHit=%0b PASS=%0b (Drained=%0d/477W, Reord=%0d/477W, BadHdr=%0b, CoordAct=%0b, SlipLat=%0d cyc)",
                 $realtime, hit_r2, pass_r2, (defr_total_words_rx - base_defr_w), (reord_total_words_rx - base_reord_w),
                 ll_saw_bad_sync_hdr, ll_saw_rx_coord_act, r2_slip_lat_cyc);

        // ---------------------------------------------------------------------
        // SCENARIO C1: C1-A (Near + Mandatory Exact Word-478) & C1-B (ID 1)
        // ---------------------------------------------------------------------
        st_c1a          = ST_RUNNING;
        c1a_trig_idx    = ((r2_slip_lat_cyc >= 6) && (r2_slip_lat_cyc < 455)) ? (474 - r2_slip_lat_cyc) : 461;
        c1b_trig_idx    = ((r2_slip_lat_cyc >= 6) && (r2_slip_lat_cyc < 460)) ? (484 - r2_slip_lat_cyc) : 471;
        c1a_ll_ok_accum = 1'b1;

        for (c1a_iter = 0; (c1a_iter < 14) && !(c1a_near_hit && c1a_exact478_hit); c1a_iter = c1a_iter + 1) begin
            c1a_target_locked = 1'b0;
            c1a_target_txfn   = 16'hFFFF;
            @(posedge clk_rx);
            c1a_mon_clr <= 1'b1; ll_mon_clr <= 1'b1;
            @(posedge clk_rx);
            c1a_mon_clr <= 1'b0; ll_mon_clr <= 1'b0;
            c1a_mon_en  <= 1'b1; ll_mon_en  <= 1'b1;

            `WAIT_SCEN(wt_c1a_hdr, (hdr_done_ev && hdr_crc_ok_w && (rx_ftype_w == 2'b00) && (crc_wr_idx < 9'd32)),
                       30_000.0, "C1A_BIND_TARGET_IDLE_HDR", st_c1a)
            c1a_target_txfn   = rx_txfn_w;
            c1a_target_locked = 1'b1;

            `WAIT_SCEN(wt_c1a_trig, ((defr_ing_txfn == c1a_target_txfn) && crc_is_data && (crc_wr_idx == c1a_trig_idx[8:0])),
                       20_000.0, "C1A_PRE_COMMIT_TRIG", st_c1a)
            opt_invert_serial = 1'b1;
            `WAIT_SCEN(wt_c1a_drop, (rx_block_locked === 1'b0), 10_000.0, "C1A_BLOCK_LOCK_DROP", st_c1a)
            repeat (12) @(posedge clk_rx);
            c1a_mon_en        <= 1'b0;
            ll_mon_en         <= 1'b0;
            c1a_target_locked = 1'b0;
            opt_invert_serial = 1'b0;

            `WAIT_SCEN(wt_c1a_relock, ((rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1) &&
                       (u_dut.rx_pipe_xfer_ready_w === 1'b1)), 80_000.0, "C1A_OPTICAL_RELOCK", st_c1a)
            repeat (10) @(posedge clk_rx);

            c1a_ll_ok_accum = c1a_ll_ok_accum && ll_saw_bad_sync_hdr && ll_saw_blk_lock_drop && ll_saw_rx_coord_act;

            if (!c1a_exact478_hit) begin
                if (c1a_attempt_committed_pre) begin
                    if (c1a_trig_idx > 12) c1a_trig_idx = c1a_trig_idx - 1;
                end else if (c1a_attempt_aborted && (c1a_last_abort_wr_idx < 9'd477)) begin
                    c1a_step_delta = 477 - c1a_last_abort_wr_idx;
                    if (c1a_step_delta > 2)
                        c1a_trig_idx = c1a_trig_idx + (c1a_step_delta - 1);
                    else
                        c1a_trig_idx = c1a_trig_idx + 1;
                    if (c1a_trig_idx > 476) c1a_trig_idx = 476;
                end
            end else if (!c1a_near_hit) begin
                if (c1a_trig_idx > 16) c1a_trig_idx = c1a_trig_idx - 4;
            end
        end
        repeat (60) @(posedge pc_nic_clk);

        pass_c1a_near     = c1a_near_hit     && c1a_ll_ok_accum && (!c1a_abort_priority_err);
        pass_c1a_exact478 = c1a_exact478_hit && c1a_ll_ok_accum && (!c1a_abort_priority_err);
        hit_c1a           = c1a_exact478_hit && c1a_ll_ok_accum;
        pass_c1a          = pass_c1a_exact478 && (!c1a_abort_priority_err) && scb_all_err_zero;
        st_c1a            = (!hit_c1a) ? ST_TARGET_NOT_HIT : (pass_c1a ? ST_PASS : ST_FAIL);

        st_c1b          = ST_RUNNING;
        base_defr_w     = defr_total_words_rx;
        c1b_target_txfn = 16'hFFFF;
        @(posedge clk_rx);
        c1b_mon_clr <= 1'b1; ll_mon_clr <= 1'b1;
        @(posedge clk_rx);
        c1b_mon_clr <= 1'b0; ll_mon_clr <= 1'b0;
        c1b_mon_en  <= 1'b1; ll_mon_en  <= 1'b1;

        fork
            u_nic_scb.send_unique_pkt(16'd1, 16'd475);
            begin
                `WAIT_SCEN(wt_c1b_tx_bind, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "C1B_BIND_DATA_TXFN", st_c1b)
                c1b_target_txfn = tx_txfn_w;
            end
        join

        `WAIT_SCEN(wt_c1b_trig, ((defr_ing_ftype == 2'b01) && (defr_ing_txfn == c1b_target_txfn) &&
                   crc_is_data && (crc_wr_idx == c1b_trig_idx[8:0])), 60_000.0, "C1B_POST_COMMIT_TRIG", st_c1b)
        opt_invert_serial = 1'b1;
        `WAIT_SCEN(wt_c1b_drop, (rx_block_locked === 1'b0), 10_000.0, "C1B_BLOCK_LOCK_DROP", st_c1b)
        repeat (12) @(posedge clk_rx);
        opt_invert_serial = 1'b0;

        `WAIT_SCEN(wt_c1b_done, ((scb_clean_pkts == 32'd2) && (rx_block_locked === 1'b1) &&
                   (rx_preamble_locked === 1'b1) && (tx_busy_bitmap == 16'd0)), 100_000.0, "C1B_RECOVERY_COMPLETE", st_c1b)
        c1b_mon_en <= 1'b0;
        ll_mon_en  <= 1'b0;

        hit_c1b  = c1b_commit_seen && c1b_abort_post_commit_hit &&
                   ll_saw_bad_sync_hdr && ll_saw_blk_lock_drop && ll_saw_rx_coord_act;
        pass_c1b = hit_c1b && (c1b_drained_target_words == 16'd477) && (!c1b_meta_mismatch_err) &&
                   ((defr_total_words_rx - base_defr_w) == 477) &&
                   (scb_last_pkt_id == 16'd1) && scb_all_err_zero;
        st_c1b   = (!hit_c1b) ? ST_TARGET_NOT_HIT : (pass_c1b ? ST_PASS : ST_FAIL);

        hit_c1   = hit_c1a && hit_c1b;
        pass_c1  = pass_c1a && pass_c1b;
        $display(" [%0.1f ns] [C1 COMMIT-EDGE RACE]  TargetHit=%0b PASS=%0b (C1A_Near=%0b[WrIdx=%0d] C1A_Exact478=%0b[Sweeps=%0d] | C1B_DATA_TXFN=%0d RdIdx=%0d Drained=%0d/477W | RealignCnt=%0d)",
                 $realtime, hit_c1, pass_c1, pass_c1a_near, c1a_near_wr_idx, pass_c1a_exact478, c1a_iter,
                 c1b_target_txfn, c1b_rd_idx_at_abort, c1b_drained_target_words, reord_pure_idle_realign_cnt);

        // ---------------------------------------------------------------------
        // SCENARIO R3 (Packet IDs 2 & 3, 2,000B = 1,900B + 100B)
        // ---------------------------------------------------------------------
        st_r3         = ST_RUNNING;
        r3_dat1a_txfn = 16'hFFFF;
        r3_dat2a_txfn = 16'hFFFF;
        r3_sig_arm_en = 1'b0;
        r3_tx_chk_en  = 1'b1;
        @(posedge clk_rx); r3_mon_clr <= 1'b1; @(posedge clk_rx); r3_mon_clr <= 1'b0; r3_mon_en <= 1'b1;

        fork
            begin
                u_nic_scb.send_unique_pkt(16'd2, 16'd500);
                u_nic_scb.send_unique_pkt(16'd3, 16'd500);
            end
            begin
                `WAIT_SCEN(wt_r3_seg1_hi, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "R3_SEG1_LAUNCH_HI", st_r3)
                r3_dat1a_txfn = tx_txfn_w;
                `WAIT_SCEN(wt_r3_seg1_lo, (tx_trig_gen === 1'b0), 5_000.0, "R3_SEG1_TRIG_RETURN_LOW", st_r3)
                `WAIT_SCEN(wt_r3_seg2_hi, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "R3_SEG2_LAUNCH_HI", st_r3)
                r3_dat2a_txfn = tx_txfn_w;
                r3_sig_arm_en = 1'b1;
            end
        join

        `WAIT_SCEN(wt_r3_inj_done, (r3_inj_fired_ok === 1'b1), 80_000.0, "R3_CALIBRATED_PLD_INJECT", st_r3)
        `WAIT_SCEN(wt_r3_crc_fail, (r3_crc_fail_seen === 1'b1), 60_000.0, "R3_DAT2_POST_FEC_CRC_FAIL", st_r3)
        `WAIT_SCEN(wt_r3_ooo_held, (r3_ooo_and_dat1_held_seen === 1'b1), 60_000.0, "R3_OOO_AND_DAT1_HELD", st_r3)
        `WAIT_SCEN(wt_r3_done, ((scb_clean_pkts == 32'd4) && (tx_busy_bitmap == 16'd0)),
                   150_000.0, "R3_PEER_NAK_REPLAY_COMPLETE", st_r3)
        r3_mon_en     <= 1'b0;
        r3_tx_chk_en  = 1'b0;
        r3_sig_arm_en = 1'b0;

        hit_r3  = (r3_dat2a_txfn != r3_dat1a_txfn) &&
                  r3_dat2_w0_ab_len100_ok && r3_dat2_w1_no_cdef_ok && r3_dat2_w24_pkt2_marker_ok &&
                  r3_target_idx_valid && r3_sig_has_preamble && r3_rx_sig_matched &&
                  r3_inj_fired_ok && (r3_corrupted_valid_words == 8'd48) &&
                  (!r3_sync_hdr_mutated_err) && r3_hdr_ok_seen && r3_crc_fail_seen &&
                  (!r3_blk_lock_drop_err) && r3_ooo_and_dat1_held_seen;
        pass_r3 = hit_r3 && (scb_last_pkt_id == 16'd3) && scb_all_err_zero;
        st_r3   = (!hit_r3) ? ST_TARGET_NOT_HIT : (pass_r3 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [R3 DAT1+DAT2 REPLAY]  TargetHit=%0b PASS=%0b (DAT1=%0d != DAT2=%0d, SigPre=%0b, RXSigHit=%0b, InjW=%0d/48, SyncHdrOK=%0b, HdrOK=%0b, LockHeld=%0b, CRCFail=%0b)",
                 $realtime, hit_r3, pass_r3, r3_dat1a_txfn, r3_dat2a_txfn,
                 r3_sig_has_preamble, r3_rx_sig_matched, r3_corrupted_valid_words,
                 (!r3_sync_hdr_mutated_err), r3_hdr_ok_seen, (!r3_blk_lock_drop_err), r3_crc_fail_seen);

        // ---------------------------------------------------------------------
        // SCENARIO R4 (Packet ID 4 Sent STRICTLY ONCE)
        // ---------------------------------------------------------------------
        st_r4         = ST_RUNNING;
        r4_track_arm  = 1'b0;
        r4_req_active = 1'b0;
        r4_rx_sof_arm = 1'b0;
        @(posedge clk_100m); r4_mon_clr <= 1'b1;
        repeat (3) @(posedge clk_tx);
        @(posedge clk_100m); r4_mon_clr <= 1'b0;
        r4_mon_en     <= 1'b1;
        r4_track_arm  = 1'b1;

        fork
            u_nic_scb.send_unique_pkt(16'd4, 16'd475);
            begin
                `WAIT_SCEN(wt_r4_data_mid, (r4_alloc_captured && (tx_mux_sel_w == 2'b01) &&
                           tx_pld_tvalid && (tx_data_beat_idx == 9'd20)),
                           60_000.0, "R4_ACTIVE_DATA_BEAT20", st_r4)
                r4_req_active = 1'b1;
                force u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw = 1'b1;
                force u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw = 1'b1;
                repeat (6) @(posedge clk_100m);
                release u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw;
                release u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw;
            end
        join

        `WAIT_SCEN(wt_r4_pipes_busy, ((r4_saw_tx_pipe_busy === 1'b1) && (r4_saw_rx_pipe_busy === 1'b1)),
                   30_000.0, "R4_PIPE_BUSY_ASSERT", st_r4)

        force u_dut.rx0_clk = 1'b0;
        #80.0;
        release u_dut.rx0_clk;

        r4_rx_sof_arm = 1'b1;
        `WAIT_SCEN(wt_r4_snap_done, (r4_snapshot_finished_ok === 1'b1), 40_000.0, "R4_478W_SNAPSHOT_COMPLETE", st_r4)
        r4_req_active = 1'b0;

        `WAIT_SCEN(wt_r4_relock, ((gth_link_up === 1'b1) && (rx_block_locked === 1'b1) &&
                   (rx_preamble_locked === 1'b1) && (u_dut.tx_pipe_xfer_ready_w === 1'b1) &&
                   (u_dut.rx_pipe_xfer_ready_w === 1'b1) && (tx_link_ready_w === 1'b1)),
                   120_000.0, "R4_BYTE0_SOF_RELOCK", st_r4)
        r4_rx_sof_arm = 1'b0;
        r4_mon_en     <= 1'b0;
        repeat (20) @(posedge clk_rx);

        @(posedge clk_rx);
        #0.2;
        force u_dut.peer_fb_rxfn      = r4_init_txfn;
        force u_dut.peer_fb_ack       = 1'b0;
        force u_dut.peer_fb_ack_valid = 1'b1;
        @(posedge clk_rx);
        #0.2;
        release u_dut.peer_fb_rxfn;
        release u_dut.peer_fb_ack;
        release u_dut.peer_fb_ack_valid;

        `WAIT_SCEN(wt_r4_pkt_done, ((scb_clean_pkts == 32'd5) && (tx_busy_bitmap == 16'd0)),
                   100_000.0, "R4_RETAINED_ARQ_REPLAY_DONE", st_r4)
        r4_track_arm = 1'b0;

        hit_r4  = r4_alloc_captured && r4_hit_active_data_frame && r4_sink_drop_mid_seen &&
                  r4_snapshot_finished_ok && (r4_snap_wr_beats == 10'd478) && r4_snap_tlast_at_477 &&
                  (!r4_tag_lost_during_rst_err) &&
                  r4_saw_cdc1_rst_busy && r4_saw_cdc2_rst_busy &&
                  r4_saw_cdc3_rst_busy && r4_saw_cdc4_rst_busy &&
                  (r4_max_rx0_pause_100m_cyc >= 6) && (r4_clk200_delta_in_pause >= 12) &&
                  r4_tx_first_word_is_sof && r4_rx_first_pre_ok &&
                  r4_ctrl_nak_rx_by_tx && r4_retx_used_same_slot &&
                  (r4_retx_rd_beats == 10'd478) && r4_retx_tlast_at_477;
        pass_r4 = hit_r4 && (scb_last_pkt_id == 16'd4) && scb_all_err_zero;
        st_r4   = (!hit_r4) ? ST_TARGET_NOT_HIT : (pass_r4 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [R4 SNAP & ARQ REPLAY] TargetHit=%0b PASS=%0b (InitTXFN=%0d Slot=%0d, ReqBeat=%0d SinkDropBeat=%0d, Snap=%0d/478W, CDC1..4=%0b%0b%0b%0b, SOF=%0b/%0b, Replay=%0d/478W)",
                 $realtime, hit_r4, pass_r4, r4_init_txfn, r4_phys_slot, r4_fault_req_beat,
                 r4_sink_drop_beat, r4_snap_wr_beats, r4_saw_cdc1_rst_busy, r4_saw_cdc2_rst_busy,
                 r4_saw_cdc3_rst_busy, r4_saw_cdc4_rst_busy, r4_tx_first_word_is_sof,
                 r4_rx_first_pre_ok, r4_retx_rd_beats);

        // ---------------------------------------------------------------------
        // SCENARIO C2 (Packet ID 5): Same-Edge ACK(1) vs S_EXEC_RETX Priority
        // ---------------------------------------------------------------------
        st_c2 = ST_RUNNING;
        @(posedge clk_tx); c2_mon_clr <= 1'b1; @(posedge clk_tx); c2_mon_clr <= 1'b0; c2_mon_en <= 1'b1;

        fork
            u_nic_scb.send_unique_pkt(16'd5, 16'd475);
            begin
                `WAIT_SCEN(wt_c2_data_tx, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "C2_DATA_LAUNCH", st_c2)
                c2_target_txfn = tx_txfn_w;
            end
        join

        `WAIT_SCEN(wt_c2_data_end, (tx_pld_tvalid && tx_pld_tready && tx_pld_tlast), 20_000.0, "C2_DATA_END", st_c2)
        `WAIT_SCEN(wt_c2_next_idle, (tx_trig_gen && (tx_mux_sel_w == 2'b00)), 20_000.0, "C2_IDLE_START", st_c2)

        @(posedge clk_rx);
        #0.2;
        force u_dut.peer_fb_rxfn      = c2_target_txfn;
        force u_dut.peer_fb_ack       = 1'b0;
        force u_dut.peer_fb_ack_valid = 1'b1;
        @(posedge clk_rx);
        #0.2;
        release u_dut.peer_fb_rxfn;
        release u_dut.peer_fb_ack;
        release u_dut.peer_fb_ack_valid;

        `WAIT_SCEN(wt_c2_retx_edge, ((arq_ctrl_state === 3'd2) && (arq_target_txfn === c2_target_txfn) &&
                   (tx_link_ready_w === 1'b1)), 30_000.0, "C2_EXEC_RETX_READY_EDGE", st_c2)
        #0.2;
        force u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_rxfn_in      = c2_target_txfn;
        force u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_in       = 1'b1;
        force u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_valid_in = 1'b1;
        @(posedge clk_tx);
        #0.2;
        release u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_rxfn_in;
        release u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_in;
        release u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.rx_ack_valid_in;

        `WAIT_SCEN(wt_c2_done, ((scb_clean_pkts == 32'd6) && (tx_busy_bitmap == 16'd0)),
                   100_000.0, "C2_CLEAN_COMPLETION", st_c2)
        repeat (4) @(posedge clk_tx);
        c2_mon_en <= 1'b0;

        hit_c2  = c2_edge_hit_latched;
        pass_c2 = hit_c2 && c2_verified_post_nba && (!c2_spurious_retx_err) &&
                  (scb_last_pkt_id == 16'd5) && scb_all_err_zero;
        st_c2   = (!hit_c2) ? ST_TARGET_NOT_HIT : (pass_c2 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [C2 CTRL-IF ACK RACE]  TargetHit=%0b PASS=%0b (PostNBA_Cancel=%0b, SpuriousRetx=%0b, LinkReady=1 [Controller-IF Scope])",
                 $realtime, hit_c2, pass_c2, c2_verified_post_nba, c2_spurious_retx_err);

        // ---------------------------------------------------------------------
        // SCENARIO R5 (Packet IDs 6 & 7): Explicitly Separated into 3 Gates:
        //   1. R5_EGRESS_ISOLATION : Packets 6 & 7 exit cleanly, 0 SCB/iso err
        //   2. R5_LINK_RECOVERY    : Observed reset drop -> full SFP2 recovery
        //   3. R5_ARQ_COMPLETION   : 5-condition causal lost-ACK cleanup & empty
        // ---------------------------------------------------------------------
        st_r5_iso     = ST_RUNNING;
        r5_iso_err_rx = 0;
        @(posedge clk_100m); r5_mon_clr <= 1'b1; @(posedge clk_100m); r5_mon_clr <= 1'b0;

        cleanup_scope_begin=u_ledger.count;
        r5_capture_en=1;
        u_nic_scb.send_unique_pkt(16'd6, 16'd475);
        u_nic_scb.send_unique_pkt(16'd7, 16'd475);

        `WAIT_SCEN(wt_r5_eg_act, ((xgmii_active_w === 1'b1) && (egr_uncom_cnt >= 6'd2)),
                   60_000.0, "R5_ACTIVE_SFP1_EGRESS", st_r5_iso)
        mon_r5_iso_en = 1'b1;
        force u_dut.sfp_loss_in = 2'b10;
        @(posedge clk_100m);
        force u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw = 1'b1;
        force u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw = 1'b1;
        repeat (6) @(posedge clk_100m); // Request duration only; actual overlap is monitored.
        release u_dut.gen_hw_supervisor_and_vio.vio_fso_tx_dp_rst_raw;
        release u_dut.gen_hw_supervisor_and_vio.vio_fso_rx_dp_rst_raw;

        // Gate 1: R5_EGRESS_ISOLATION
        `WAIT_SCEN(wt_r5_eg_iso, (scb_clean_pkts == 32'd8), 40_000.0, "R5_EGRESS_ISOLATION", st_r5_iso)
        pass_r5_iso = r5_actual_reset_in_egress && r5_saw_dp_rst_in_egress && (scb_clean_pkts == 32'd8) &&
                      (scb_last_pkt_id == 16'd7) && scb_all_err_zero &&
                      (r5_iso_err_rx == 0) && (r5_iso_err_100m == 0);
        st_r5_iso   = (!(r5_saw_dp_rst_in_egress && r5_actual_reset_in_egress)) ? ST_TARGET_NOT_HIT : (pass_r5_iso ? ST_PASS : ST_FAIL);

        // Gate 2: R5_LINK_RECOVERY (Pure SFP2 link & pipeline readiness recovery!)
        st_r5_rec = ST_RUNNING;
        release u_dut.sfp_loss_in;
        `WAIT_SCEN(wt_r5_link_rec,
                   ((u_dut.gth_tx_ready === 1'b1) && (u_dut.gth_rx_ready === 1'b1) &&
                    (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) &&
                    (rx_preamble_locked === 1'b1) && (u_dut.tx_pipe_xfer_ready_w === 1'b1) &&
                    (u_dut.rx_pipe_xfer_ready_w === 1'b1) && (tx_link_ready_w === 1'b1) &&
                    r5_stable_100m_cycles>=16 && r5_actual_tx_reset_seen && r5_actual_rx_reset_seen),
                   120_000.0, "R5_LINK_RECOVERY", st_r5_rec)
        repeat (4) @(posedge clk_100m);
        // Keep SFP1 isolation monitoring active through R5 ARQ completion.

        hit_r5      = r5_saw_dp_rst_in_egress && r5_saw_gth_rdy_drop &&
                      r5_saw_pipe_rdy_drop && r5_saw_full_sfp2_relock &&
                      r5_actual_tx_reset_seen && r5_actual_rx_reset_seen;
        pass_r5_rec = hit_r5 && (r5_iso_err_rx == 0) && (r5_iso_err_100m == 0) && scb_all_err_zero;
        st_r5_rec   = (!hit_r5) ? ST_TARGET_NOT_HIT : (pass_r5_rec ? ST_PASS : ST_FAIL);

        // Gate 3: R5_ARQ_COMPLETION (guarded reconciliation and explicit replay coverage)
        st_r5_arq = ST_RUNNING;
        r5_capture_en=0;
        if(r5_commit_count!=2 || (u_ledger.count-cleanup_scope_begin)!=2 || r5_capture_overflow!==1'b0 ||
           u_ledger.find_record(r5_committed_txfn[0])<cleanup_scope_begin ||
           u_ledger.find_record(r5_committed_txfn[1])<cleanup_scope_begin)
            tb_abort("R5_TWO_COMMITTED_DATA_IDENTITIES_NOT_PROVEN");
        cleanup_scope_end=u_ledger.count;
        cleanup_flushed_return_acks_checked(32'd8,cleanup_scope_begin,cleanup_scope_end,
            R5_NATURAL_ACK_TIMEOUT,r5_used_cln,r5_cln_ok,r5_cleaned_cnt);
        r5_replayed_count=last_closure_replays;
        r5_late_ack_count=last_closure_late;
        pass_r5_arq = r5_cln_ok && (tx_busy_bitmap == 16'd0) &&
                      (tx_slot_del_pend_w == 16'd0) && (tx_del_q_cnt_w == 5'd0) &&
                      (scb_clean_pkts == 32'd8) && (scb_last_pkt_id == 16'd7) && scb_all_err_zero;
        st_r5_arq   = pass_r5_arq ? ST_PASS : ST_FAIL;
        pass_r5     = pass_r5_iso && pass_r5_rec && pass_r5_arq &&
                      (r5_iso_err_rx==0) && (r5_iso_err_100m==0);
        mon_r5_iso_en=0;r5_done=1;

        $display(" [%0.1f ns] [R5 SFP2 ISOLATION]    TargetHit=%0b PASS=%0b | EgrIso=%0b | LinkRec=%0b(GthDrop=%0b PipeDrop=%0b) | ARQComp=%0b(DirectedClnSlots=%0d, DelPend=0x%04h)",
                 $realtime, hit_r5, pass_r5, pass_r5_iso, pass_r5_rec, r5_saw_gth_rdy_drop,
                 r5_saw_pipe_rdy_drop, pass_r5_arq, r5_cleaned_cnt, tx_slot_del_pend_w);

        // ---------------------------------------------------------------------
        // SCENARIO R6 (Packet IDs 8, 9, 10): Natural Burst + QPLL0 Auto Replay
        // ---------------------------------------------------------------------
        st_r6 = ST_RUNNING;
        repeat (80) @(posedge pc_nic_clk);
        r6_term_before = u_dut.back_end_inst.stream_cdc.eg_clean_term_bin;
        @(posedge clk_rx); r6_mon_clr <= 1'b1; @(posedge clk_rx); r6_mon_clr <= 1'b0; r6_mon_en <= 1'b1;

        cleanup_scope_begin=u_ledger.count;
        u_nic_scb.send_unique_pkt(16'd8,  16'd475);
        u_nic_scb.send_unique_pkt(16'd9,  16'd475);
        u_nic_scb.send_unique_pkt(16'd10, 16'd475);

        `WAIT_SCEN(wt_r6_mid_burst, ((scb_clean_pkts == 32'd9) && (xgmii_active_w === 1'b1) &&
                   (egr_uncom_cnt >= 6'd2)), 80_000.0, "R6_NATURAL_UNCOMMITTED_BURST", st_r6)
        @(posedge clk_egr);
        meas_cutoff_lat_arm  = 1'b1;
        allow_sfp1_abort_win = 1'b1;
        force u_dut.shared_qpll0_lock = 1'b0;
        #20.0 release u_dut.shared_qpll0_lock;

        `WAIT_SCEN(wt_r6_qpll_rst, (qpllreset_owner === 1'b1), 20_000.0, "R6_QPLL_RESET_OWNER", st_r6)
        `WAIT_SCEN(wt_r6_rewind, (r6_rewind_verified_post_nba === 1'b1), 80_000.0, "R6_POST_NBA_ROLLBACK", st_r6)
        `WAIT_SCEN(wt_r6_links, ((egr_ep_state == 3'd0) && dut_eth_steady_locked && pc_eth_steady_locked &&
                   (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1)),
                   150_000.0, "R6_FULL_QPLL_RECOVERY", st_r6)
        `WAIT_SCEN(wt_r6_pkts, ((scb_clean_pkts == 32'd11) && (egr_uncom_cnt == 6'd0)),
                   100_000.0, "R6_AUTOMATIC_DUT_REPLAY", st_r6)
        allow_sfp1_abort_win = 1'b0;
        meas_cutoff_lat_arm  = 1'b0;
        r6_mon_en            <= 1'b0;

        cleanup_scope_end=u_ledger.count;
        cleanup_flushed_return_acks_checked(32'd11,cleanup_scope_begin,cleanup_scope_end,
            0,r6_used_cln,r6_cln_ok,r6_cleaned_cnt);
        r6_replayed_count=last_closure_replays;
        hit_r6  = r6_rewind_verified_post_nba && r6_saw_bridge_rst_busy && (r6_max_uncom_seen >= 6'd2);
        pass_r6 = hit_r6 && r6_cln_ok && (scb_last_pkt_id == 16'd10) && scb_all_err_zero &&
                  ((u_dut.back_end_inst.stream_cdc.eg_clean_term_bin - r6_term_before) == 6'd3);
        st_r6   = (!hit_r6) ? ST_TARGET_NOT_HIT : (pass_r6 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [R6 QPLL AUTO REPLAY]  TargetHit=%0b PASS=%0b (PeakLedger=%0d/32, PostNBARewind=%0b, BrRstBusy=%0b, CalibCutoffLat=%0d cyc, 3/3 Reconciled)",
                 $realtime, hit_r6, pass_r6, r6_max_uncom_seen, r6_rewind_verified_post_nba,
                 r6_saw_bridge_rst_busy, measured_cutoff_egr_cycles);

        // ---------------------------------------------------------------------
        // SCENARIO C3-A (Packet IDs 11 & 12): Near-Tail Pre-'/T/' Epoch Cutoff
        // ---------------------------------------------------------------------
        st_c3a = ST_RUNNING;
        repeat (100) @(posedge pc_nic_clk);
        c3a_trig_beat = ((measured_cutoff_egr_cycles >= 2) && (measured_cutoff_egr_cycles <= 105)) ?
                        (465 - measured_cutoff_egr_cycles) : 360;

        c3_pkt_beat_lock_first = 1'b0;
        @(posedge clk_egr); c3_race_mon_clr <= 1'b1; c3_ep_mon_clr <= 1'b1;
        repeat (2) @(posedge clk_rx);
        @(posedge clk_egr); c3_race_mon_clr <= 1'b0; c3_ep_mon_clr <= 1'b0;
        c3_pkt_beat_lock_first = 1'b1;
        c3_race_mon_en <= 1'b1;
        c3_ep_mon_en   <= 1'b1;

        c3a_term_before = u_dut.back_end_inst.stream_cdc.eg_clean_term_bin;
        cleanup_scope_begin=u_ledger.count;
        u_nic_scb.send_unique_pkt(16'd11, 16'd475);
        u_nic_scb.send_unique_pkt(16'd12, 16'd475);

        `WAIT_SCEN(wt_c3a_tail, ((egr_uncom_cnt == 6'd2) && (cur_eg_pkt_beat == c3a_trig_beat[15:0])),
                   60_000.0, "C3A_NEAR_TAIL_PRE_TERM_TRIG", st_c3a)
        allow_sfp1_abort_win = 1'b1;
        force u_dut.shared_qpll0_lock = 1'b0;
        #20.0 release u_dut.shared_qpll0_lock;

        `WAIT_SCEN(wt_c3a_qpll, (qpllreset_owner === 1'b1), 20_000.0, "C3A_QPLL_RESET_OWNER", st_c3a)
        `WAIT_SCEN(wt_c3a_seal, (c3_sealed_term_captured === 1'b1), 80_000.0, "C3A_SEALED_COUNTER_CAPTURE", st_c3a)
        c3_race_mon_en         <= 1'b0;
        c3_ep_mon_en           <= 1'b0;
        c3_pkt_beat_lock_first = 1'b0;

        `WAIT_SCEN(wt_c3a_links, ((egr_ep_state == 3'd0) && dut_eth_steady_locked && pc_eth_steady_locked &&
                   (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1)),
                   150_000.0, "C3A_LINK_RECOVERY", st_c3a)
        `WAIT_SCEN(wt_c3a_done, ((scb_clean_pkts == 32'd13) && (egr_uncom_cnt == 6'd0)),
                   100_000.0, "C3A_REPLAY_COMPLETION", st_c3a)
        allow_sfp1_abort_win = 1'b0;

        cleanup_scope_end=u_ledger.count;
        cleanup_flushed_return_acks_checked(32'd13,cleanup_scope_begin,cleanup_scope_end,
            0,c3a_used_cln,c3a_cln_ok,c3a_cleaned_cnt);
        c3a_replayed_count=last_closure_replays;
        c3a_sealed_delta = c3_sealed_term_bin - c3a_term_before;
        hit_c3a  = c3_sealed_term_captured && (c3_peak_uncom_seen >= 6'd2) && c3_cutoff_near_tail_pre_term;
        pass_c3a = hit_c3a && c3a_cln_ok && (c3a_sealed_delta == 6'd0) &&
                   (scb_last_pkt_id == 16'd12) && scb_all_err_zero &&
                   ((u_dut.back_end_inst.stream_cdc.eg_clean_term_bin - c3a_term_before) == 6'd2);
        st_c3a   = (!hit_c3a) ? ST_TARGET_NOT_HIT : (pass_c3a ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [C3-A NEAR-TAIL CUT]   TargetHit=%0b PASS=%0b (RemWordsAtCut=%0d, SealedDelta=%0d, Reconciled=2/2)",
                 $realtime, hit_c3a, pass_c3a, c3_rem_words_at_cutoff, c3a_sealed_delta);

        // ---------------------------------------------------------------------
        // SCENARIO C3-B (Packet IDs 13 & 14): Observed Physical '/T/' vs. Epoch
        // ---------------------------------------------------------------------
        st_c3b = ST_RUNNING;
        repeat (100) @(posedge pc_nic_clk);
        c3b_trig_beat = ((measured_cutoff_egr_cycles >= 2) && (measured_cutoff_egr_cycles <= 105)) ?
                        (485 - measured_cutoff_egr_cycles) : 380;

        c3_pkt_beat_lock_first = 1'b0;
        @(posedge clk_egr); c3_race_mon_clr <= 1'b1; c3_ep_mon_clr <= 1'b1;
        repeat (2) @(posedge clk_rx);
        @(posedge clk_egr); c3_race_mon_clr <= 1'b0; c3_ep_mon_clr <= 1'b0;
        c3_pkt_beat_lock_first = 1'b1;
        c3_race_mon_en <= 1'b1;
        c3_ep_mon_en   <= 1'b1;

        c3b_term_before = u_dut.back_end_inst.stream_cdc.eg_clean_term_bin;
        cleanup_scope_begin=u_ledger.count;
        u_nic_scb.send_unique_pkt(16'd13, 16'd475);
        u_nic_scb.send_unique_pkt(16'd14, 16'd475);

        `WAIT_SCEN(wt_c3b_race, ((c3_peak_uncom_seen >= 6'd2) && (egr_uncom_cnt >= 6'd1) &&
                   (cur_eg_pkt_beat == c3b_trig_beat[15:0])),
                   60_000.0, "C3B_OBS_TERM_EPOCH_RACE_TRIG", st_c3b)
        allow_sfp1_abort_win = 1'b1;
        force u_dut.shared_qpll0_lock = 1'b0;
        #20.0 release u_dut.shared_qpll0_lock;

        `WAIT_SCEN(wt_c3b_qpll, (qpllreset_owner === 1'b1), 20_000.0, "C3B_QPLL_RESET_OWNER", st_c3b)
        `WAIT_SCEN(wt_c3b_seal, (c3_sealed_term_captured === 1'b1), 80_000.0, "C3B_SEALED_COUNTER_CAPTURE", st_c3b)
        c3_race_mon_en         <= 1'b0;
        c3_ep_mon_en           <= 1'b0;
        c3_pkt_beat_lock_first = 1'b0;

        `WAIT_SCEN(wt_c3b_links, ((egr_ep_state == 3'd0) && dut_eth_steady_locked && pc_eth_steady_locked &&
                   (gth_link_up === 1'b1) && (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1)),
                   150_000.0, "C3B_LINK_RECOVERY", st_c3b)
        `WAIT_SCEN(wt_c3b_done, ((scb_clean_pkts == 32'd15) && (egr_uncom_cnt == 6'd0)),
                   100_000.0, "C3B_REPLAY_COMPLETION", st_c3b)
        allow_sfp1_abort_win = 1'b0;

        cleanup_scope_end=u_ledger.count;
        cleanup_flushed_return_acks_checked(32'd15,cleanup_scope_begin,cleanup_scope_end,
            0,c3b_used_cln,c3b_cln_ok,c3b_cleaned_cnt);
        c3b_replayed_count=last_closure_replays;
        c3b_sealed_delta = c3_sealed_term_bin - c3b_term_before;
        hit_c3b  = c3_sealed_term_captured && (c3_peak_uncom_seen >= 6'd2) &&
                   c3_term_obs_valid && c3_epoch_close_valid &&
                   (c3_obs_term_before_close || c3_obs_term_at_or_after_close);
        pass_c3b = hit_c3b && c3b_cln_ok &&
                   ((c3_obs_term_before_close && (c3b_sealed_delta == 6'd1)) ||
                    (c3_obs_term_at_or_after_close && (c3b_sealed_delta == 6'd0))) &&
                   (scb_last_pkt_id == 16'd14) && scb_all_err_zero &&
                   ((u_dut.back_end_inst.stream_cdc.eg_clean_term_bin - c3b_term_before) == 6'd2);
        st_c3b   = (!hit_c3b) ? ST_TARGET_NOT_HIT : (pass_c3b ? ST_PASS : ST_FAIL);

        hit_c3   = hit_c3a && hit_c3b;
        pass_c3  = pass_c3a && pass_c3b;
        if (!hit_c3b) begin
            $display(" [%0.1f ns] [C3-B /T/-EPOCH RACE]  STATUS=TARGET NOT HIT (TermObsValid=%0b, EpochCloseValid=%0b, TrigBeat=%0d)",
                     $realtime, c3_term_obs_valid, c3_epoch_close_valid, c3b_trig_beat);
        end else begin
            $display(" [%0.1f ns] [C3-B /T/-EPOCH RACE]  TargetHit=%0b PASS=%0b (TermCyc=%0d, CloseCyc=%0d, Order=%s, SealedDelta=%0d, Reconciled=2/2)",
                     $realtime, hit_c3b, pass_c3b, c3_term_obs_cyc, c3_epoch_close_cyc,
                     c3_obs_term_before_close ? "TERM_BEFORE_CLOSE" :
                     (c3_obs_term_same_cycle  ? "SAME_CYCLE_EDGE"   : "TERM_AFTER_CLOSE"),
                     c3b_sealed_delta);
        end

        // ---------------------------------------------------------------------
        // SCENARIO T2 SETUP (RUN_10MS_TIMEOUT != 0 ONLY, Packet ID 15):
        //   Tests automatic natural-timeout recovery when DATA is already
        //   Delivered to XGMII & Return ACK Is Lost Optically (ZERO Force / NAK!)
        // ---------------------------------------------------------------------
        if (RUN_10MS_TIMEOUT != 0) begin
            st_t2 = ST_RUNNING;
            repeat (100) @(posedge pc_nic_clk);
            @(posedge clk_tx); t2_mon_clr <= 1'b1; @(posedge clk_tx); t2_mon_clr <= 1'b0; t2_mon_en <= 1'b1;

            fork
                u_nic_scb.send_unique_pkt(16'd15, 16'd475);
                begin
                    `WAIT_SCEN(wt_t2_tx_launch, (tx_ddr4_wr_req && (tx_mux_sel_w == 2'b01)), 60_000.0, "T2_DATA_LAUNCH", st_t2)
                    t2_target_txfn = tx_txfn_w;
                    t2_target_slot = tx_ddr4_addr_w[3:0];
                    t2_trk_idx     = arq_target_idx;
                end
            join

            repeat(2) @(negedge clk_tx);
            t2_record=u_ledger.find_record(t2_target_txfn);
            if(t2_record<0 || t2_ref_locked!==1'b1 || t2_allocation_observed_ok!==1'b1 ||
               t2_timer_txfn!==t2_target_txfn || t2_timer_tracker!==t2_trk_idx ||
               t2_timer_slot!==t2_target_slot ||
               u_ledger.rec_addr[t2_record]!=={t2_target_txfn[15:4],t2_target_slot} ||
               u_ledger.rec_tracker[t2_record]!==t2_trk_idx)
                tb_abort("T2_ALLOCATION_AND_N0_IDENTITY_MISMATCH");
            $display(" [%0.1f ns] [T2 N0 IDENTITY] PASS=1 TXFN=%0d Slot=%0d Tracker=%0d Generation=%0d N0=%0.3f ns",
                $realtime,t2_target_txfn,t2_target_slot,t2_trk_idx,
                u_ledger.rec_generation[t2_record],t2_ref_launch_ns);
            // Wait until outbound SFP2 Header emits ACK(t2_target_txfn), then invert optical serial
            // for 12 us after observed lock loss (developer Rev 1.5 stimulus).
            // This budget is not a measured upper bound on PHY transit latency.
            // TargetHit must independently
            // prove application delivery and absence of the target peer ACK.
            `WAIT_SCEN(wt_t2_hdr_emit, (u_ledger.header_emissions[t2_record]>0), 60_000.0, "T2_RETURN_ACK_EMIT", st_t2)
            opt_invert_serial = 1'b1;
            `WAIT_SCEN(wt_t2_lock_drop, (rx_block_locked === 1'b0), 10_000.0, "T2_OPT_LOCK_DROP", st_t2)
            #12_000.0;
            opt_invert_serial = 1'b0;

            `WAIT_SCEN(wt_t2_app_rx, ((scb_clean_pkts == 32'd16) && (scb_last_pkt_id == 16'd15) &&
                       (rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1) &&
                       (u_dut.rx_pipe_xfer_ready_w === 1'b1)), 100_000.0, "T2_APP_DELIVERED_RELOCK", st_t2)

            hit_t2=(u_ledger.candidate_ok(t2_record)===1'b1) &&
                (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_valid[t2_trk_idx]===1'b1) &&
                (u_dut.sda_encoder_inst.u_eth_fso_framer.u_arq_tx_controller.track_txfn[t2_trk_idx]===t2_target_txfn) &&
                (scb_all_err_zero===1'b1) && !t2_timer_error;
            if(hit_t2!==1'b1) begin
                st_t2=ST_TARGET_NOT_HIT;u_ledger.dump_record(t2_record);
                tb_abort("T2_LOST_ACK_TARGET_NOT_HIT_BEFORE_LONG_WAIT");
            end
            $display(" [%0.1f ns] [T2 LOST-ACK ARMED] TargetHit=%b TXFN=%0d Generation=%0d N0=%0.3f ns; no NAK injection",
                $realtime,hit_t2,t2_target_txfn,u_ledger.rec_generation[t2_record],t2_ref_launch_ns);

            r1_pkt_id       = 16'd16;
            r1_exp_pre_pkts = 32'd16;
            t1_fresh_pkt_id = 16'd17;
        end else begin
            r1_pkt_id       = 16'd15;
            r1_exp_pre_pkts = 32'd15;
            t1_fresh_pkt_id = 16'd16;
        end

        // ---------------------------------------------------------------------
        // SCENARIO R1 (+ T1 GATEWAY): Pre-CRC DATA Abort Without Resetting Reorder
        // ---------------------------------------------------------------------
        st_r1 = ST_RUNNING;
        repeat (100) @(posedge pc_nic_clk);
        r1_trig_idx           = (r2_slip_lat_cyc < 200) ? (220 - r2_slip_lat_cyc) : 20;
        r1_post_rec_preambles = 0;
        @(posedge clk_rx); ll_mon_clr <= 1'b1;
        @(posedge clk_tx); mon_t1_clr <= 1'b1;
        @(posedge clk_rx); ll_mon_clr <= 1'b0; ll_mon_en <= 1'b1;
        @(posedge clk_tx); mon_t1_clr <= 1'b0; mon_t1_en <= 1'b1;

        fork
            u_nic_scb.send_unique_pkt(r1_pkt_id, 16'd475);
            begin
                `WAIT_SCEN(wt_r1_tx, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "R1_DATA_LAUNCH", st_r1)
                r1_target_txfn = tx_txfn_w;
            end
        join

        `WAIT_SCEN(wt_r1_mid_pld, ((defr_ing_ftype == 2'b01) && (defr_ing_txfn == r1_target_txfn) &&
                   crc_is_data && (crc_wr_idx == r1_trig_idx[8:0])), 60_000.0, "R1_MID_PAYLOAD_CAPTURE", st_r1)
        mon_r1_abort_en   = 1'b1;
        opt_invert_serial = 1'b1;
        `WAIT_SCEN(wt_r1_drop, (rx_block_locked === 1'b0), 10_000.0, "R1_PRE_CRC_BLOCK_DROP", st_r1)
        #0.2;
        hit_r1 = (!pld_done_ev) && (!crc_drain_act);
        repeat (12) @(posedge clk_rx);
        opt_invert_serial = 1'b0;

        `WAIT_SCEN(wt_r1_relock, ((rx_block_locked === 1'b1) && (rx_preamble_locked === 1'b1) &&
                   (r1_post_rec_preambles >= 20)), 100_000.0, "R1_POST_ABORT_RELOCK", st_r1)
        mon_r1_abort_en = 1'b0;
        ll_mon_en       <= 1'b0;

        hit_r1  = hit_r1 && t1_ref_locked && t1_allocation_observed_ok && ll_saw_bad_sync_hdr && ll_saw_blk_lock_drop && ll_saw_rx_coord_act;
        pass_r1 = hit_r1 && (r1_false_ack_err == 0) && (r1_partial_reord_words == 0) &&
                  (scb_clean_pkts == r1_exp_pre_pkts) && scb_all_err_zero;
        st_r1   = (!hit_r1) ? ST_TARGET_NOT_HIT : (pass_r1 ? ST_PASS : ST_FAIL);
        $display(" [%0.1f ns] [R1 PRE-CRC DATA ABORT] TargetHit=%0b PASS=%0b (PktID=%0d TXFN=%0d, FalseACK=%0d, PartialReord=%0d, BadHdr=%0b, PostRecPreambles=%0d)",
                 $realtime, hit_r1, pass_r1, r1_pkt_id, r1_target_txfn, r1_false_ack_err,
                 r1_partial_reord_words, ll_saw_bad_sync_hdr, r1_post_rec_preambles);

        // ---------------------------------------------------------------------
        // SCENARIOS T2 & T1 COMPLETION (RUN_10MS_TIMEOUT != 0):
        //   1. T2_LOST_ACK_AUTO starts before T1 with ZERO NAK; both observers
        //      remain independent. T1 may finish before T2 is read back.
        //   2. T1_LOST_DATA_AUTO expires at 4,080 decrements & delivers ID 16
        //   3. Fresh Packet ID 17 proves post-timeout sequence progress
        // ---------------------------------------------------------------------
        if((manifest_locked_ok && u0_pass_ok && u1_pass_ok && pass_r1 && pass_r2 &&
            pass_r3 && pass_r4 && pass_r5 && pass_r6 && pass_c1a_near && pass_c1a_exact478 &&
            pass_c1b && pass_c2 && pass_c3a && pass_c3b && scb_all_err_zero &&
            !sticky_prod_bridge_err && !ledger_error)!==1'b1)
            tb_abort("FAST_CHECKS_FAILED_BEFORE_NORMATIVE_WAIT");
        if (RUN_10MS_TIMEOUT != 0) begin
            $display(" [%0.1f ns] [T2 & T1 NORMATIVE WAIT] Waiting for natural 255x16 expiry of T2 (Lost-ACK TXFN=%0d) and T1 (Lost-DATA TXFN=%0d, N0=%0.1f ns)...",
                     $realtime, t2_target_txfn, r1_target_txfn, t1_ref_launch_ns);

            // T2: independent count/time + full snapshot + optical ACK/delete proof.
            `WAIT_SCEN(wt_t2_done,
                (t2_accept_seen && u_ledger.duplicate_reacks[t2_record]>0 &&
                 u_ledger.peer_acks[t2_record]>0 && u_ledger.ctrl_acks[t2_record]>0 &&
                 u_ledger.deletes[t2_record]>0),11_500_000.0,"T2_AUTO_LOST_ACK_RECOVERY",st_t2)
            repeat(4) @(negedge clk_tx);
            t2_mon_en=0;
            pass_t2=hit_t2 && t2_counter_observed_ok && t2_time_observed_ok &&
                (u_ledger.closure_ok(t2_record)===1'b1) && u_ledger.replays[t2_record]==1 &&
                u_ledger.ctrl_naks[t2_record]==0 &&
                ((scb_clean_pkts===32'd16 && scb_last_pkt_id===16'd15) ||
                 (scb_clean_pkts===32'd17 && scb_last_pkt_id===16'd16)) && scb_all_err_zero;
            st_t2=pass_t2?ST_PASS:ST_FAIL;
            u_ledger.dump_record(t2_record);
            $display(" [T2 TIMEOUT] PASS=%b Counter=%b Time=%b Tick[Exp/Sched/Replay]=%0d/%0d/%0d Span_ns=%0.3f/%0.3f/%0.3f",
                pass_t2,t2_counter_observed_ok,t2_time_observed_ok,t2_dec_pulses_at_expiry,
                t2_dec_pulses_at_sched,t2_dec_pulses_at_accept,t2_expiry_span_ns,t2_sched_span_ns,t2_accept_span_ns);
            if(pass_t2!==1'b1) tb_abort("T2_NATURAL_TIMER_OR_REPLAY_PROOF_FAILED");

            // 2. Wait for T1 4,080-decrement expiry, launch & Packet ID 16 delivery!
            st_t1 = ST_RUNNING;
            `WAIT_SCEN(wt_t1_accept, (t1_accept_seen === 1'b1), 1_500_000.0, "T1_4080_DEC_EXPIRY_LAUNCH", st_t1)
            hit_t1 = t1_ref_locked && t1_exp_seen && t1_sched_seen && t1_accept_seen &&
                     (t1_timer_txfn===r1_target_txfn);

            `WAIT_SCEN(wt_t1_deliver, ((scb_clean_pkts == 32'd17) && (tx_busy_bitmap == 16'd0) &&
                       (tx_slot_del_pend_w == 16'd0) && (egr_uncom_cnt == 6'd0)),
                       500_000.0, "T1_TIMEOUT_REPLAY_DELIVERY", st_t1)
            mon_t1_en <= 1'b0; // Freeze T1 results intact prior to sending fresh Packet ID 17!

            // 3. Send fresh post-timeout Packet ID 17
            fork
                u_nic_scb.send_unique_pkt(t1_fresh_pkt_id, 16'd475);
                begin
                    `WAIT_SCEN(wt_t1_fresh_tx, (tx_trig_gen && (tx_mux_sel_w == 2'b01)), 60_000.0, "T1_FRESH_PKT17_LAUNCH", st_t1)
                    t1_fresh_pkt_txfn = tx_txfn_w;
                end
            join
            `WAIT_SCEN(wt_t1_fresh_rx, ((scb_clean_pkts == 32'd18) && (tx_busy_bitmap == 16'd0) &&
                       (tx_slot_del_pend_w == 16'd0) && (egr_uncom_cnt == 6'd0)),
                       200_000.0, "T1_FRESH_PKT17_DELIVERY", st_t1)

            t1_exp_dev_vs_4080_ns     = t1_expiry_span_ns - 10_173_888.0;
            t1_acc_dev_vs_4080_ns     = t1_accept_span_ns - 10_173_888.0;

            pass_t1_counter=t1_counter_observed_ok;

            pass_t1_expiry_4080_exact = (t1_expiry_span_ns >= 10_173_785.0) &&
                                        (t1_expiry_span_ns <= 10_173_990.0);

            pass_t1_expiry_4079_rtl   = (t1_expiry_span_ns >= 10_171_295.0) &&
                                        (t1_expiry_span_ns <= 10_171_485.0);

            pass_t1_launch_4080_span  = (t1_accept_span_ns >= 10_173_785.0) &&
                                        (t1_accept_span_ns <= 10_173_990.0);

            pass_t1_relaunch_win      = (!t1_prereq_healthy_and_clear) ||
                                        ((t1_exp_to_sched_ns >= 0.0) &&
                                         (t1_exp_to_accept_ns >= t1_exp_to_sched_ns) &&
                                         (t1_exp_to_accept_ns <= 2_520.0));

            pass_t1_post_fresh_pkt    = (scb_clean_pkts == 32'd18) && (scb_last_pkt_id == 16'd17) &&
                                        scb_all_err_zero;

            pass_t1 = hit_t1 && pass_t1_counter && t1_time_observed_ok && pass_t1_expiry_4079_rtl &&
                      pass_t1_launch_4080_span && pass_t1_relaunch_win && pass_t1_post_fresh_pkt;
            st_t1   = (!hit_t1) ? ST_TARGET_NOT_HIT : (pass_t1 ? ST_PASS : ST_FAIL);

            $display(" [%0.1f ns] [T1 COUNTER CHECK]     PASS=%0b | DecPulses[Exp=%0d Sched=%0d Accept=%0d] | EarlyErr=%0d | UnexpNAK=%0d",
                     $realtime, pass_t1_counter, t1_dec_pulses_at_expiry, t1_dec_pulses_at_sched,
                     t1_dec_pulses_at_accept, t1_early_retx_err, t1_unexpected_nak_err);
            $display(" [%0.1f ns] [T1 HOLDOFF TIMESTAMPS] Span_us[Exp=%0.3f (devvs4080=%0.3f us) | Sched=%0.3f | Launch=%0.3f (devvs4080=%0.3f us)] | ExpToLaunch=%0.3f us (PrereqOK=%0b)",
                     $realtime, (t1_expiry_span_ns / 1000.0), (t1_exp_dev_vs_4080_ns / 1000.0),
                     (t1_sched_span_ns / 1000.0), (t1_accept_span_ns / 1000.0),
                     (t1_acc_dev_vs_4080_ns / 1000.0), (t1_exp_to_accept_ns / 1000.0), t1_prereq_healthy_and_clear);
            if (!pass_t1_expiry_4080_exact) begin
                $display(" [T1 SEPARATE FINDING] Expiry4080Exact=0: track_timer==0 occurs at 4,079 post-launch intervals (%0.3f us) due to N0+1 initial pulse decrement; optical S_EXEC_RETX launch occurs at 4,080 intervals (%0.3f us).",
                         (t1_expiry_span_ns / 1000.0), (t1_accept_span_ns / 1000.0));
            end
            $display(" [%0.1f ns] [T1 POST-TIMEOUT PKT17] PASS=%0b | FreshTXFN=%0d | RX_ExpTXFN=%0d | CleanPkts=%0d/18 | RealignCnt=%0d",
                     $realtime, pass_t1_post_fresh_pkt, t1_fresh_pkt_txfn, reord_exp_txfn,
                     scb_clean_pkts, reord_pure_idle_realign_cnt);
        end

        // ---------------------------------------------------------------------
        // 7. FINAL VERIFICATION EVALUATION & AUDITOR-REQUIRED STATUS SUMMARY
        // ---------------------------------------------------------------------
        directed_recovery_pass = manifest_locked_ok && u0_pass_ok && u1_pass_ok &&
                                 (!u0_sticky_err) && (!u1_sticky_err) && (!sticky_prod_bridge_err) &&
                                 pass_r1 && pass_r2 && pass_r3 && pass_r4 && pass_r5 && pass_r6 &&
                                 scb_all_err_zero && (scb_matched_words === ((RUN_10MS_TIMEOUT!=0)?32'd8600:32'd7175));

        arq_nak_race_pass      = manifest_locked_ok && pass_c1a_exact478 && pass_c1b &&
                                 pass_c1a_near && pass_c2 && pass_c3a && pass_c3b && scb_all_err_zero;

        $display("\n================================================================================");
        $display(" BATCH 2 TAHAP 5B RECOVERY, RACE & NORMATIVE TIMEOUT REPORT (REV 1.5.1)");
        $display("================================================================================");
        $display(" -> Parameter Lock Check    : PASS=%0b (SIM_MODE=%0d, DIRECT=%0d, SCALE=%0d, Holdoff=%0dx%0d, MaxRetx=%0d)",
                 manifest_locked_ok, u_dut.SIM_MODE, u_dut.LOOPBACK_ARQ_DIRECT,
                 u_dut.ARQ_SIM_SCALE_ENABLE, u_dut.ARQ_HOLDOFF_CFG, u_dut.ARQ_HOLDOFF_MULT, u_dut.ARQ_MAX_RETX);
        $display(" -> Recovery Breakdown      : U0=%0b U1=%0b | R1=%0b R2=%0b R3=%0b R4=%0b R5=%0b[Iso=%0b,Rec=%0b,ARQ=%0b] R6=%0b",
                 u0_pass_ok, u1_pass_ok, pass_r1, pass_r2, pass_r3, pass_r4,
                 pass_r5, pass_r5_iso, pass_r5_rec, pass_r5_arq, pass_r6);
        $display(" -> Race Breakdown          : C1A_Near=%0b C1A_Exact478=%0b C1B=%0b | C2=%0b | C3-A=%0b C3-B=%0b",
                 pass_c1a_near, pass_c1a_exact478, pass_c1b, pass_c2, pass_c3a, pass_c3b);
        $display(" -> Sticky Guard & ReordACK : U0_Sticky=%0b | U1_Sticky=%0b | ProdIngEgr_Sticky=%0b | UnbackedACK_Err=%0b | RealignTraceCnt=%0d",
                 u0_sticky_err, u1_sticky_err, sticky_prod_bridge_err, sticky_unbacked_ack_err, reord_pure_idle_realign_cnt);
        $display(" -> XGMII Boundary Check    : CleanPkts=%0d | Words=%0d | Dup=%0d | OrderErr=%0d | WordErr=%0d | HealthyCtrlErr=%0d",
                 scb_clean_pkts, scb_matched_words, scb_dup_err, scb_order_err, scb_word_err, scb_healthy_xgmii_err);
        $display(" -> Stimulus Scope Notes    : R3=Parallel GTH RX 48W post-FEC payload error; R4=Directed NAK; R5_ARQ=selected TB policy; R6/C3=Directed cleanup in both profiles; C2=Controller-IF race; T2=Auto lost-ACK timeout; T1=Auto lost-DATA timeout + fresh Pkt 17.");
        $display("--------------------------------------------------------------------------------");
        $display(" Directed recovery scenarios : %s", directed_recovery_pass ? "PASS" : "FAIL");
        $display(" ARQ NAK/race scenarios      : %s", arq_nak_race_pass      ? "PASS" : "FAIL");
        if (RUN_10MS_TIMEOUT != 0) begin
            $display(" Normative timeout scenarios : %s (T2_LostACK_Auto=%0b | T1_Counter4080=%0b | T1_Exp4079=%0b | T1_Exp4080Exact=%0b | T1_Launch4080=%0b | FreshPkt17=%0b)",
                     (pass_t1 && pass_t2) ? "PASS" : "FAIL", pass_t2, pass_t1_counter, pass_t1_expiry_4079_rtl,
                     pass_t1_expiry_4080_exact, pass_t1_launch_4080_span, pass_t1_post_fresh_pkt);
            $display(" Batch 2 full verification   : %s", (directed_recovery_pass && arq_nak_race_pass && pass_t1 && pass_t2 && !ledger_error) ? "PASS" : "FAIL");
        end else begin
            $display(" Normative timeout scenarios : NOT RUN (Fast-profile R5/R6/C3 used directed lost-ACK cleanup; automatic lost-ACK & lost-DATA timeouts run in RUN_10MS_TIMEOUT=1)");
            $display(" Batch 2 full verification   : INCOMPLETE");
        end
        $display("================================================================================\n");

        full_verification_pass=(RUN_10MS_TIMEOUT==1) &&
            (directed_recovery_pass===1'b1) && (arq_nak_race_pass===1'b1) &&
            (pass_t1===1'b1) && (pass_t2===1'b1) && (ledger_error===1'b0);
        $display(" -> Rev1.5.1 coverage: R5 replay=%0d lateACK=%0d | R6/C3A/C3B replay=%0d/%0d/%0d | LedgerErr=%b FullVerification=%b",
            r5_replayed_count,r5_late_ack_count,r6_replayed_count,c3a_replayed_count,c3b_replayed_count,ledger_error,full_verification_pass);
        if (directed_recovery_pass!==1'b1 || arq_nak_race_pass!==1'b1 || ledger_error!==1'b0 ||
            ((RUN_10MS_TIMEOUT != 0) && (pass_t1!==1'b1 || pass_t2!==1'b1))) begin
            tb_failed=1;
            print_diagnostic_status_table("FINAL_VERDICT_FAIL");
            $fatal(1, "FINAL VERDICT: [FAIL] One or more Batch 2 recovery/race/timeout checks failed!");
        end
        tb_completed=1;
        $finish;
    end

`undef WAIT_SCEN
endmodule
// Simulation-only evidence ledger. No DUT state is modified by this module.
// Records are append-only: full TXFN + full snapshot address + allocation
// generation are retained. Capacity exhaustion fails explicitly, never aliases.
module batch2_recovery_ledger_v15 #(
    parameter integer RECORDS = 64
)(
    input wire clk_tx, clk_rx, clk_fault,
    input wire tx_rst_n, rx_rst_n, monitor_enable,
    input wire alloc_any, alloc_valid,
    input wire [15:0] alloc_txfn, alloc_addr,
    input wire [1:0] alloc_tracker,
    input wire wr_valid, wr_last,
    input wire [3:0] wr_slot,
    input wire [8:0] wr_index,
    input wire [31:0] wr_data,
    input wire replay_req,
    input wire [15:0] replay_txfn, replay_addr,
    input wire rd_valid, rd_last,
    input wire [3:0] rd_slot,
    input wire [15:0] rd_tag,
    input wire [31:0] rd_data,
    input wire delete_req,
    input wire [15:0] delete_addr,
    input wire hdr_select,
    input wire hdr_queue_pop,
    input wire [15:0] hdr_select_txfn,
    input wire hdr_valid,
    input wire [7:0] hdr_byte,
    input wire frame_trigger,
    input wire ctrl_valid, ctrl_ack,
    input wire [15:0] ctrl_txfn,
    input wire commit_valid, commit_admit, commit_dup,
    input wire [15:0] commit_txfn,
    input wire local_valid, local_ack,
    input wire [15:0] local_txfn,
    input wire peer_valid, peer_ack,
    input wire [15:0] peer_txfn,
    input wire reord_write,
    input wire [15:0] drain_txfn,
    input wire fault_active,
    output wire error_sticky
);
    integer count = 0;
    reg rec_valid [0:RECORDS-1];
    reg [15:0] rec_txfn [0:RECORDS-1], rec_addr [0:RECORDS-1];
    reg [1:0] rec_tracker [0:RECORDS-1];
    integer rec_generation [0:RECORDS-1];
    reg rx_accepted [0:RECORDS-1];
    integer local_acks [0:RECORDS-1], peer_acks [0:RECORDS-1];
    integer ctrl_acks [0:RECORDS-1], ctrl_naks [0:RECORDS-1];
    integer duplicate_commits [0:RECORDS-1], duplicate_reacks [0:RECORDS-1];
    integer header_selections [0:RECORDS-1], header_emissions [0:RECORDS-1];
    integer queue_pops [0:RECORDS-1], deletes [0:RECORDS-1];
    integer writes [0:RECORDS-1], reads [0:RECORDS-1], replays [0:RECORDS-1];
    reg write_last_ok [0:RECORDS-1], read_last_ok [0:RECORDS-1];
    reg replay_error [0:RECORDS-1], duplicate_write_error [0:RECORDS-1];
    reg fault_candidate [0:RECORDS-1];
    real alloc_ns [0:RECORDS-1], accepted_ns [0:RECORDS-1];
    real local_ns [0:RECORDS-1], header_ns [0:RECORDS-1];
    real selected_ns [0:RECORDS-1], fault_ns [0:RECORDS-1];
    real replay_ns [0:RECORDS-1], dup_ns [0:RECORDS-1];
    real dup_ack_ns [0:RECORDS-1], peer_ns [0:RECORDS-1];
    real ctrl_ns [0:RECORDS-1], delete_ns [0:RECORDS-1];
    reg [31:0] snapshot [0:RECORDS*478-1];
    integer wr_record = -1, rd_record = -1;
    integer tx_i, rx_i, fault_i, init_i;
    reg tx_error = 0, rx_error = 0;
    reg [3:0] header_index = 0;
    reg [15:0] header_rxfn = 0;
    reg header_ack = 0;
    integer header_record = -1;
    reg fault_previous = 0;
    reg prev_commit_dup = 0;
    reg [15:0] prev_commit_txfn = 0;
    assign error_sticky = tx_error | rx_error;

    // Most recent allocation wins only after the earlier allocation was deleted.
    // A simultaneous live full-TXFN reuse is rejected in the allocation monitor.
    function integer find_record(input [15:0] txfn);
        integer f;
        begin
            find_record = -1;
            if ((^txfn) !== 1'bx)
                for (f=0; f<RECORDS; f=f+1)
                    if (rec_valid[f] && rec_txfn[f] === txfn) find_record=f;
        end
    endfunction

    function integer find_address(input [15:0] addr);
        integer f;
        begin
            find_address=-1;
            if ((^addr) !== 1'bx)
                for (f=0; f<RECORDS; f=f+1)
                    if (rec_valid[f] && rec_addr[f] === addr && deletes[f]==0)
                        find_address=f;
        end
    endfunction

    function bit candidate_ok(input integer r);
        begin
            candidate_ok=0;
            if (r>=0 && r<RECORDS)
                candidate_ok=(rec_valid[r]===1'b1) && (rx_accepted[r]===1'b1) &&
                    local_acks[r]>0 && header_selections[r]>0 && header_emissions[r]>0 &&
                    (fault_candidate[r]===1'b1) && peer_acks[r]==0 && ctrl_acks[r]==0 &&
                    deletes[r]==0 && writes[r]==478 && write_last_ok[r] && !replay_error[r] &&
                    accepted_ns[r]<=local_ns[r] && local_ns[r]<=selected_ns[r] &&
                    selected_ns[r]<=header_ns[r] && header_ns[r]<=fault_ns[r];
        end
    endfunction

    function bit closure_ok(input integer r);
        begin
            closure_ok=0;
            if (r>=0 && r<RECORDS) begin
                closure_ok=rec_valid[r] && rx_accepted[r] &&
                    peer_acks[r]>0 && ctrl_acks[r]>0 && deletes[r]>0 &&
                    peer_ns[r]<=ctrl_ns[r] && ctrl_ns[r]<=delete_ns[r] &&
                    !replay_error[r] && !duplicate_write_error[r];
                if (replays[r]>0)
                    closure_ok=closure_ok && replays[r]==1 && reads[r]==478 && read_last_ok[r] &&
                        duplicate_commits[r]>0 && duplicate_reacks[r]>0 &&
                        replay_ns[r]<=dup_ns[r] && dup_ns[r]<=dup_ack_ns[r] &&
                        dup_ack_ns[r]<=peer_ns[r];
            end
        end
    endfunction

    task dump_record(input integer r);
        begin
            if (r>=0 && r<RECORDS)
                $display(" [LEDGER] Rec=%0d Gen=%0d TXFN=%0d Addr=%04h Trk=%0d RX=%b Local=%0d Select=%0d Pop=%0d Header=%0d FaultCandidate=%b Peer=%0d Ctrl=%0d Del=%0d WR=%0d RD=%0d Replay=%0d Dup=%0d ReACK=%0d Err[Replay/DupWr]=%b/%b",
                    r,rec_generation[r],rec_txfn[r],rec_addr[r],rec_tracker[r],rx_accepted[r],
                    local_acks[r],header_selections[r],queue_pops[r],header_emissions[r],
                    fault_candidate[r],peer_acks[r],ctrl_acks[r],deletes[r],writes[r],reads[r],
                    replays[r],duplicate_commits[r],duplicate_reacks[r],replay_error[r],duplicate_write_error[r]);
            else $display(" [LEDGER] No matching allocation record (%0d)",r);
        end
    endtask

    initial begin
        for(init_i=0;init_i<RECORDS;init_i=init_i+1) begin
            rec_valid[init_i]=0;rec_txfn[init_i]=0;rec_addr[init_i]=0;
            rec_tracker[init_i]=0;rec_generation[init_i]=0;
            rx_accepted[init_i]=0;local_acks[init_i]=0;peer_acks[init_i]=0;
            ctrl_acks[init_i]=0;ctrl_naks[init_i]=0;
            duplicate_commits[init_i]=0;duplicate_reacks[init_i]=0;
            header_selections[init_i]=0;header_emissions[init_i]=0;
            queue_pops[init_i]=0;deletes[init_i]=0;writes[init_i]=0;
            reads[init_i]=0;replays[init_i]=0;write_last_ok[init_i]=0;read_last_ok[init_i]=0;
            replay_error[init_i]=0;duplicate_write_error[init_i]=0;fault_candidate[init_i]=0;
            alloc_ns[init_i]=0;accepted_ns[init_i]=0;local_ns[init_i]=0;
            header_ns[init_i]=0;selected_ns[init_i]=0;fault_ns[init_i]=0;
            replay_ns[init_i]=0;dup_ns[init_i]=0;dup_ack_ns[init_i]=0;
            peer_ns[init_i]=0;ctrl_ns[init_i]=0;delete_ns[init_i]=0;
        end
    end

    // Pre-NBA sampling records handshakes actually consumed by the DUT.
    // Each evidence field has one clock-domain writer after initialization.
    always @(posedge clk_tx) begin
        if (tx_rst_n !== 1'b1) begin
            header_index=0; header_record=-1; header_ack=0;
        end else begin
            if (alloc_any === 1'b1) wr_record=-1;
            if (alloc_valid === 1'b1) begin
                if ((^{alloc_txfn,alloc_addr,alloc_tracker})===1'bx || count>=RECORDS) begin
                    tx_error=1;
                    $fatal(1,"[LEDGER] Unknown allocation identity or record capacity exceeded");
                end
                tx_i=find_record(alloc_txfn);
                if (tx_i>=0 && deletes[tx_i]==0) begin
                    tx_error=1;
                    $fatal(1,"[LEDGER] Full TXFN reused while previous generation is live");
                end
                rec_txfn[count]=alloc_txfn;rec_addr[count]=alloc_addr;
                rec_tracker[count]=alloc_tracker;rec_generation[count]=count+1;
                alloc_ns[count]=$realtime;rec_valid[count]=1;
                wr_record=count;count=count+1;
            end
            if (wr_valid===1'b1 && wr_record>=0) begin
                if (wr_slot !== rec_addr[wr_record][3:0] ||
                    wr_index !== writes[wr_record] || writes[wr_record]>=478)
                    replay_error[wr_record]=1;
                else snapshot[wr_record*478+writes[wr_record]]=wr_data;
                if (wr_last !== (writes[wr_record]==477)) replay_error[wr_record]=1;
                if (wr_last===1'b1 && writes[wr_record]==477) write_last_ok[wr_record]=1;
                writes[wr_record]=writes[wr_record]+1;
            end
            if (replay_req===1'b1) begin
                rd_record=find_record(replay_txfn);
                if (rd_record>=0) begin
                    replays[rd_record]=replays[rd_record]+1;replay_ns[rd_record]=$realtime;
                    if (replay_addr !== rec_addr[rd_record] || writes[rd_record]!=478 ||
                        !write_last_ok[rd_record] || replays[rd_record]!=1)
                        replay_error[rd_record]=1;
                end
            end
            if (rd_valid===1'b1 && rd_record>=0) begin
                if (rd_slot !== rec_addr[rd_record][3:0] || rd_tag !== rec_addr[rd_record] ||
                    reads[rd_record]>=478) replay_error[rd_record]=1;
                else if (rd_data !== snapshot[rd_record*478+reads[rd_record]])
                    replay_error[rd_record]=1;
                if (rd_last !== (reads[rd_record]==477)) replay_error[rd_record]=1;
                if (rd_last===1'b1 && reads[rd_record]==477) read_last_ok[rd_record]=1;
                reads[rd_record]=reads[rd_record]+1;
            end
            if (delete_req===1'b1) begin
                tx_i=find_address(delete_addr);
                if (tx_i>=0) begin deletes[tx_i]=deletes[tx_i]+1;delete_ns[tx_i]=$realtime;end
            end
            if (ctrl_valid===1'b1) begin
                tx_i=find_record(ctrl_txfn);
                if (tx_i>=0) begin
                    if (ctrl_ack===1'b1) begin ctrl_acks[tx_i]=ctrl_acks[tx_i]+1;ctrl_ns[tx_i]=$realtime;end
                    else if(ctrl_ack===1'b0) ctrl_naks[tx_i]=ctrl_naks[tx_i]+1;
                    else tx_error=1;
                end
            end
            if (frame_trigger===1'b1) begin
                header_index=0;header_ack=0;header_record=-1;
                if(hdr_select===1'b1) begin
                    tx_i=find_record(hdr_select_txfn);
                    if(tx_i>=0) begin
                        header_selections[tx_i]=header_selections[tx_i]+1;
                        selected_ns[tx_i]=$realtime;
                        if(hdr_queue_pop===1'b1) queue_pops[tx_i]=queue_pops[tx_i]+1;
                    end
                end
            end else if(hdr_valid===1'b1) begin
                if(header_index==2) header_rxfn[7:0]=hdr_byte;
                if(header_index==3) header_rxfn[15:8]=hdr_byte;
                if(header_index==4) begin
                    header_ack=(hdr_byte[3:2]===2'b11);
                    header_record=find_record(header_rxfn);
                end
                if(header_index==15 && header_ack && header_record>=0) begin
                    header_emissions[header_record]=header_emissions[header_record]+1;
                    header_ns[header_record]=$realtime;
                end
                header_index=header_index+1'b1;
            end
        end
    end

    always @(posedge clk_rx) begin
        if(rx_rst_n===1'b1) begin
            if(commit_valid===1'b1) begin
                rx_i=find_record(commit_txfn);
                if(rx_i>=0) begin
                    if(commit_admit===1'b1 && !rx_accepted[rx_i]) begin
                        rx_accepted[rx_i]=1;accepted_ns[rx_i]=$realtime;
                    end
                    if(commit_dup===1'b1 && commit_admit!==1'b1) begin
                        duplicate_commits[rx_i]=duplicate_commits[rx_i]+1;dup_ns[rx_i]=$realtime;
                    end
                end
            end
            if(local_valid===1'b1 && local_ack===1'b1) begin
                rx_i=find_record(local_txfn);
                if(rx_i>=0) begin
                    local_acks[rx_i]=local_acks[rx_i]+1;
                    if(local_acks[rx_i]==1) local_ns[rx_i]=$realtime;
                    if(prev_commit_dup && prev_commit_txfn===local_txfn) begin
                        duplicate_reacks[rx_i]=duplicate_reacks[rx_i]+1;dup_ack_ns[rx_i]=$realtime;
                    end
                end
            end
            if(peer_valid===1'b1 && peer_ack===1'b1) begin
                rx_i=find_record(peer_txfn);
                if(rx_i>=0) begin peer_acks[rx_i]=peer_acks[rx_i]+1;peer_ns[rx_i]=$realtime;end
            end
            if(reord_write===1'b1) begin
                rx_i=find_record(drain_txfn);
                if(rx_i>=0 && duplicate_commits[rx_i]>0) duplicate_write_error[rx_i]=1;
            end
            prev_commit_dup=(commit_valid===1'b1 && commit_dup===1'b1 && commit_admit!==1'b1);
            prev_commit_txfn=commit_txfn;
        end else prev_commit_dup=0;
    end

    // Always-running clock observes fault entry even when recovered RX pauses.
    // This proves exposure of an emitted ACK to a fault BEFORE its reception.
    // It is deliberately called a candidate: absence alone is not proof that
    // every internal pipeline discarded that exact header. T2 supplies the
    // independent, unforced timeout/replay proof.
    always @(posedge clk_fault) begin
        if(monitor_enable===1'b1 && fault_active===1'b1 && !fault_previous) begin
            for(fault_i=0;fault_i<RECORDS;fault_i=fault_i+1)
                if(rec_valid[fault_i] && rx_accepted[fault_i] && local_acks[fault_i]>0 &&
                    header_emissions[fault_i]>0 && peer_acks[fault_i]==0 && deletes[fault_i]==0 &&
                    header_ns[fault_i]<=$realtime) begin
                    fault_candidate[fault_i]=1;fault_ns[fault_i]=$realtime;
                end
        end
        fault_previous=(fault_active===1'b1);
    end
endmodule

// Independent observer of the production 255*16 frame-tick timer.
// N0 is the accepted DATA launch edge. The initial registered frame pulse at
// N0+1 already decrements the newly allocated timer. Therefore 4080 decrements
// span 4079 frame intervals; the registered replay pulse is pulse 4081.
// No expected count is read/copied from track_timer. Actual timer is compared
// AFTER NBA with the independently accumulated count at every clock edge.
module batch2_recovery_timer_v15 #(
    parameter integer HOLD_TICKS=4080,
    parameter real EXPIRY_MIN_NS=10_171_295.0,
    parameter real EXPIRY_MAX_NS=10_171_485.0,
    parameter real LAUNCH_MIN_NS=10_173_785.0,
    parameter real LAUNCH_MAX_NS=10_173_990.0
)(
    input wire clk, clear, enable, rst_n,
    input wire new_data_accept,
    input wire [15:0] new_txfn,
    input wire [1:0] new_tracker,
    input wire [3:0] new_slot,
    input wire allocation_pulse,
    input wire [15:0] allocation_txfn, allocation_addr,
    input wire [15:0] tracker_slot,
    input wire frame_tick,
    input wire [2:0] state,
    input wire launch_accepted,
    input wire [15:0] selected_txfn,
    input wire replay_pulse,
    input wire [15:0] replay_txfn,
    input wire feedback_valid, feedback_ack,
    input wire [15:0] feedback_txfn,
    input wire [3:0] tracker_valid,
    input wire [63:0] tracker_txfn, tracker_timer,
    input wire link_ready, mgmt_busy,
    output reg ref_locked=0,
    output reg [15:0] target_txfn=0,
    output reg [1:0] target_tracker=0,
    output reg [3:0] target_slot=0,
    output reg allocation_ok=0,
    output reg expiry_seen=0, schedule_seen=0, accept_seen=0,
    output reg error_sticky=0,
    output reg counter_ok=0, time_ok=0,
    output integer tick_count=0,
    output integer ticks_at_expiry=0, ticks_at_schedule=0, ticks_at_accept=0,
    output integer retry_count=0,
    output real origin_ns, expiry_span_ns, schedule_span_ns, accept_span_ns
);
    real expiry_abs_ns=0.0, actual_accept_edge_ns=0.0;
    reg launch_edge_seen=0, pre_tick, pre_retry_accept;
    reg pre_schedule, pre_replay, pre_new;
    reg [15:0] sampled_new_txfn;
    reg [1:0] sampled_new_tracker;
    reg [3:0] sampled_new_slot;
    reg [15:0] observed_timer;
    integer expected_timer;
    integer early_error_count=0,nak_error_count=0,timer_error_count=0,identity_error_count=0;
    initial begin origin_ns=0;expiry_span_ns=0;schedule_span_ns=0;accept_span_ns=0;end

    always @(posedge clk) begin
        // Capture event values BEFORE the DUT executes its nonblocking updates.
        pre_tick=(frame_tick===1'b1);
        pre_new=(new_data_accept===1'b1);
        sampled_new_txfn=new_txfn;sampled_new_tracker=new_tracker;sampled_new_slot=new_slot;
        pre_schedule=(state===3'd2 && selected_txfn===target_txfn);
        pre_retry_accept=pre_schedule && (launch_accepted===1'b1);
        pre_replay=(replay_pulse===1'b1 && replay_txfn===target_txfn);
        if(clear===1'b1) begin
            ref_locked=0;target_txfn=0;target_tracker=0;target_slot=0;allocation_ok=0;expiry_seen=0;
            schedule_seen=0;accept_seen=0;error_sticky=0;counter_ok=0;time_ok=0;
            tick_count=0;ticks_at_expiry=0;ticks_at_schedule=0;ticks_at_accept=0;
            retry_count=0;origin_ns=0;expiry_span_ns=0;schedule_span_ns=0;accept_span_ns=0;
            expiry_abs_ns=0;launch_edge_seen=0;actual_accept_edge_ns=0;
            early_error_count=0;nak_error_count=0;timer_error_count=0;identity_error_count=0;
        end else if(enable===1'b1) begin
            if(rst_n!==1'b1) error_sticky=1;
            if(!ref_locked && pre_new) begin
                ref_locked=1;origin_ns=$realtime;
                target_txfn=sampled_new_txfn;target_tracker=sampled_new_tracker;
                target_slot=sampled_new_slot;
                // [Rev 1.5.1] Capture allocation inputs before NBA, then verify
                // the actual allocation outputs and tracker after NBA. N0 stays
                // at the accepted DATA edge; the observation skew is not a tick.
                #0.001;
                allocation_ok=((^{sampled_new_txfn,sampled_new_tracker,sampled_new_slot})!==1'bx) &&
                    (rst_n===1'b1) && (allocation_pulse===1'b1) &&
                    (allocation_txfn===target_txfn) &&
                    (allocation_addr==={target_txfn[15:4],target_slot}) &&
                    (tracker_valid[target_tracker]===1'b1) &&
                    (tracker_txfn[target_tracker*16 +: 16]===target_txfn) &&
                    (tracker_slot[target_tracker*4 +: 4]===target_slot) &&
                    (tracker_timer[target_tracker*16 +: 16]===HOLD_TICKS);
                if(allocation_ok!==1'b1) begin
                    error_sticky=1;identity_error_count=identity_error_count+1;
                    $display("[TIMER N0 IDENTITY FAIL] target=%0d slot=%0d tracker=%0d pulse=%b emitted_txfn=%0d addr=%h N0=%0.3f ns",
                        target_txfn,target_slot,target_tracker,allocation_pulse,allocation_txfn,allocation_addr,origin_ns);
                end
            end else if(ref_locked) begin
                if(feedback_valid===1'b1 && feedback_txfn===target_txfn && feedback_ack!==1'b1) begin
                    error_sticky=1;nak_error_count=nak_error_count+1;
                end // Natural timeout cases must receive NO NAK.
                if(pre_tick && !accept_seen) tick_count=tick_count+1;
                if(pre_schedule && !schedule_seen) begin
                    schedule_seen=1;ticks_at_schedule=tick_count;
                    schedule_span_ns=$realtime-origin_ns;
                    if(!expiry_seen || tick_count!=HOLD_TICKS) begin error_sticky=1;early_error_count=early_error_count+1;end
                end
                if(pre_retry_accept && !launch_edge_seen) begin
                    launch_edge_seen=1;actual_accept_edge_ns=$realtime;
                    if(!expiry_seen || tick_count!=HOLD_TICKS) begin error_sticky=1;early_error_count=early_error_count+1;end
                end
                if(pre_replay) begin
                    retry_count=retry_count+1;
                    if(!accept_seen) begin
                        accept_seen=1;ticks_at_accept=tick_count;
                        accept_span_ns=$realtime-origin_ns;
                    end
                    if(!expiry_seen || !launch_edge_seen || tick_count!=HOLD_TICKS+1) begin
                        error_sticky=1;early_error_count=early_error_count+1;
                    end
                end
                // A one-picosecond observation skew sees the updated timer without
                // treating the registered replay pulse as a second decrement.
                #0.001;
                if(!launch_edge_seen) begin
                    if(tracker_valid[target_tracker]!==1'b1 ||
                        tracker_txfn[target_tracker*16 +: 16]!==target_txfn ||
                        tracker_slot[target_tracker*4 +: 4]!==target_slot) begin
                        error_sticky=1;identity_error_count=identity_error_count+1;
                    end
                    observed_timer=tracker_timer[target_tracker*16 +: 16];
                    expected_timer=(tick_count<HOLD_TICKS)? HOLD_TICKS-tick_count:0;
                    if(observed_timer!==expected_timer) begin error_sticky=1;timer_error_count=timer_error_count+1;end
                    if(observed_timer===16'd0 && !expiry_seen) begin
                        expiry_seen=1;ticks_at_expiry=tick_count;
                        expiry_abs_ns=$realtime-0.001;
                        expiry_span_ns=expiry_abs_ns-origin_ns;
                        if(tick_count!=HOLD_TICKS) error_sticky=1;
                    end
                end
                counter_ok=allocation_ok && expiry_seen && schedule_seen && accept_seen && !error_sticky &&
                    ticks_at_expiry==HOLD_TICKS && ticks_at_schedule==HOLD_TICKS &&
                    ticks_at_accept==HOLD_TICKS+1 && retry_count==1;
                // Numeric windows are inherited from the supplied Rev 1.4
                // acceptance envelope, applied separately to each N0. They are
                // explicit bounds, NOT a newly proven CDC-latency derivation.
                time_ok=expiry_seen && accept_seen &&
                    expiry_span_ns>=EXPIRY_MIN_NS && expiry_span_ns<=EXPIRY_MAX_NS &&
                    accept_span_ns>=LAUNCH_MIN_NS && accept_span_ns<=LAUNCH_MAX_NS &&
                    schedule_span_ns>=expiry_span_ns &&
                    accept_span_ns>=schedule_span_ns &&
                    accept_span_ns-expiry_span_ns<=2520.0;
            end
        end
    end
endmodule