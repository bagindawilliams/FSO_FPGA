`timescale 1ns / 100ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Integrate exact Ethernet egress length and measurement telemetry.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : SDAOISL10Gto10G_top
Description  : Complete End-to-End SDA OISL 10G-to-10G Grand Top Module.
               Integrates:
               1. Ingress Packet Generator / Ethernet RX Front-End (PC 1)
               2. SDA Encoder (Framer, ARQ TX, CDC 1, FEC Core TX, CDC 2, Error Inject)
               3. Modular GTH 64B/66B Optical Transceiver (TX, Core Wrapper, RX)
               4. SDA Decoder (CDC 3, FEC Core RX, CDC 4, Deframer, ARQ RX, Reassembly)
               5. Egress Ethernet TX Back-End to PC 2 (eth_tx_back_end_top)

               Module Function & Parameter Basis:
               - Single Elaboration Switch ('SIM_MODE'):
                 * SIM_MODE == 1 (Standalone Simulation Mode): Enables internal
                   2,000-byte Jumbo Ethernet packet stimulus, bypasses the 10G
                   Ethernet PCS/PMA transceiver IP, instantiates the local FSO
                   GTHE3_COMMON simulation block, sets LOOPBACK_ARQ_DIRECT = 1,
                   bypasses all Batch 2 recovery/ledger gates across all child
                   modules, and preserves exact cycle/hierarchy compatibility
                   with the frozen Rev 2.8 regression testbench.
                 * SIM_MODE == 0 (Hardware / Shared-QPLL0 Duplex Mode): Enables
                   the unified SFP1 10GBASE-R PCS/PMA PHY (GTHE3_CHANNEL_X1Y10,
                   GTHE3_COMMON_X1Y2 QPLL0 owner, 156.25 MHz MGTREFCLK1 at T6/T5),
                   routes formatted XGMII TX egress from 'back_end_inst' into
                   'front_end_inst', shares QPLL0 clock/refclk/lock with the SFP2
                   SDA OISL transceiver (GTHE3_CHANNEL_X1Y9), sets normative
                   two-terminal ARQ routing (LOOPBACK_ARQ_DIRECT = 0) and timers,
                   wires Batch 2 TX/RX/Egress recovery & 7-step epoch-closure
                   handshakes structurally across all subsystems, and activates
                   the 100 MHz QPLL0 recovery supervisor and VIO hub.
               - QPLL0 Recovery Supervisor Timing Basis (@ 100.0 MHz clk_100M):
                 * QPLL_STARTUP_TIMEOUT_CYC = 24'd200_000 (2.00 ms lock/relock wait)
                 * QPLL_RETRY_COOLDOWN_CYC  = 24'd100_000 (1.00 ms inter-retry gap)
                 * QPLL_LOCK_QUAL_CYC       = 8'd64       (640 ns continuous lock)
                 * ETH_PHY_RST_PULSE_CYC    = 6'd32       (320 ns active-high reset)

               Revision Notes:
               1. Preserved all original architecture connections and port names.
               2. Moved all ILA telemetry registers inside their respective 
                  hierarchical sub-modules (u_gth64b66b_tx, u_gth64b66b_rx, 
                  and back_end_inst) so SDAOISL10Gto10G_top is 100% purely 
                  structural with ZERO loose yellow flip-flop boxes in the 
                  Vivado RTL Schematic (identical layout to image_1335e3.png).
               3. [Rev 2.2 - 2026-10-28 14:55 KST]: Connected 'seg_valid_bytes'
                  [10:0] wire between front_end_inst and sda_encoder_inst.
               4. [Rev 2.4 - 2026-10-29 13:07 KST - Deep Audit Fix F06]:
                  Connected 'clk_wiz_locked' from clk_wiz_0_inst to drive 'rst_n'
                  cleanly after MMCM lock (instead of tying rst_n to constant 1'b1),
                  and synchronized the closed-loop ARQ feedback signals from 
                  rx0_clk to tx0_clk inside sda_encoder_inst.
               5. [Rev 2.7 - 2026-10-30 02:53 KST - Audit Fix N05 & Normative FCCH Default]:
                  - Connected dedicated 'peer_fb_rxfn', 'peer_fb_ack', and 
                    'peer_fb_ack_valid' wires between sda_decoder_inst and 
                    sda_encoder_inst alongside 'arq_fb_*' (local RX CRC feedback), 
                    and exposed top-level parameter 'LOOPBACK_ARQ_DIRECT' (1 = 
                    single-board optical loopback, 0 = two-terminal separate link).
                  - Updated default static FCCH inputs to normative 'No Message' 
                    values per SDA OISL Table 2-12 & Section 2.6.3.3.5 
                    (fcch_opcode = 4'hF, fcch_pl = 16'hFFFF).
               6. [Rev 2.8 - 2026-10-30 11:45 KST - Audit Fix A18]:
                  Widened 'seg_valid_bytes' interconnect wire to 14 bits ([13:0]) 
                  to match front_end_inst and sda_encoder_inst with zero port-width 
                  padding/pruning warnings during top-level elaboration.
               7. [Rev 3.2 - 2026-11-01 15:49 KST - Baseline C02 Timer & Feedback Clock Alignment]:
                  Exposed configurable ARQ holdoff timer parameters (ARQ_SIM_SCALE_ENABLE,
                  ARQ_HOLDOFF_CFG, ARQ_HOLDOFF_MULT, ARQ_MAX_RETX, ARQ_HOLDOFF_TICKS)
                  without altering hardware defaults, and connected 'rx0_clk' to
                  '.clk_feedback' on sda_encoder_inst for true RX-domain feedback capture.
               8. [Rev 3.3 - 2026-11-10 KST - Batch 1B.5 Single-PHY Duplex & Shared-QPLL0 Hardware Integration]:
                  - Derived default 'LOOPBACK_ARQ_DIRECT' from '(SIM_MODE != 0)' and
                    propagated 'SIM_MODE' uniformly across front-end, encoder, FSO GTH
                    wrapper, decoder, and back-end.
                  - Guarded simulation-only observation ports and unused serial lanes
                    [3:2] under `ifndef SYNTHESIS while retaining internal wires for
                    RTL/ILA connectivity and exposing physical AXKU062 board GPIO pins
                    (sfp_loss[1:0], sys_rst_btn_n, led_status[3:0]) in synthesis.
                  - Connected formatted backend XGMII TX and Ethernet datapath clock/reset
                    to the unified SFP1 duplex PHY in 'front_end_inst', and routed its
                    shared QPLL0 outputs to 'u_fso_gth_core'.
                  - Added a 100 MHz non-self-resetting QPLL0 owner recovery supervisor
                    (distinguishing startup, normal operation, and post-fault recovery
                    with timeout and cooldown), per-domain reset synchronizers, and
                    'gt_vio_0' telemetry with toggle-handshake multibit snapshot CDC.
               9. [Rev 3.4 - 2026-11-10 KST - Unified Single-Line SIM_MODE Knob & Parameter Documentation]:
                  - Consolidated 'SIM_MODE' into a single unambiguous top-level parameter
                    declaration (removing the dual `ifdef SYNTHESIS parameter split) and
                    added an explicit synthesis elaboration guard requiring SIM_MODE == 0
                    when building FPGA hardware bitstreams.
                  - Added comprehensive per-parameter inline documentation detailing all
                    valid options, units, and simulation/hardware behaviors for ETRI handover.
               10. [Rev 3.5 - 2026-11-11 KST - Batch 1B.7 Audit Closure - Exact 320 ns Recovery Pulse & Scoped Sticky Lock-Loss]:
                  - Fixed off-by-one controlled recovery reset pulse width in Section 7C
                    by asserting 'eth_phy_rst_out' directly upon transition into
                    'QPLL_SUP_PULSE_RST' and holding across counts 0 .. ETH_PHY_RST_PULSE_CYC-1
                    (exact 32 cycles = 320.0 ns @ 100 MHz), while keeping cold power-up
                    reset naturally bounded by MMCM/master-reset readiness plus POR hold.
                  - Added FDCE-style sticky lock-ok detector ('sup_qpll0_ok_sticky') with
                    asynchronous '!shared_qpll0_lock' clear priority and a 32-cycle (320 ns)
                    post-reset settle guard ('relock_settle_cnt') in 'QPLL_SUP_RELOCK_WAIT'
                    so startup, self-induced owner 'qpllreset' lock drops, and true new/transient
                    faults are cleanly separated without reset oscillation.
                  - Enforced set-overrides-clear priority on 'vio_eth_rst_lat' and aligned
                    'qpll_owner_retry_cnt' strictly to controlled 'QPLL_SUP_PULSE_RST' entries.
               11. [Rev 3.6 - 2026-11-11 KST - Batch 2 Tahap 4C - Structural TX/RX/Egress Recovery & Epoch Wiring]:
                  - Propagated single-knob 'SIM_MODE' parameter explicitly to
                    'u_gth64b66b_tx', 'u_gth64b66b_rx', and 'sda_decoder_inst'.
                  - Connected 'gth_tx_ready' and 'tx_pipe_xfer_ready' between
                    'sda_encoder_inst' and 'u_gth64b66b_tx', and connected
                    'gth_rx_ready', 'rx_block_locked', and 'rx_pipe_xfer_ready'
                    between 'u_gth64b66b_rx' and 'sda_decoder_inst'.
                  - Connected 'reassembled_eth_tlast', 'reassembled_eth_tready',
                    'eth_core_status[0]' ('eth_pcs_block_lock'), 6-bit Gray
                    completion counter 'eg_clean_term_gray', and 7-step epoch
                    freeze / transport-reset handshakes between 'sda_decoder_inst'
                    and 'back_end_inst' while keeping Section 7 frozen 100% intact.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Synchronize TX and RX link readiness independently into the 100 MHz
    supervisor, then combine the synchronized levels. Preserve all external
    ports, clock sources, GTH recovery sequencing, and system parameters.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev E.1 - 2026-11-14 KST - ETRI Timing Candidate E]
    Add one hardware-only RX elastic-buffer reset distribution stage after
    the existing rx0_clk reset synchronizer. Both clocks of u_gth64b66b_rx
    remain connected to rx0_clk and all of that module's state shares one
    additional release cycle. Asynchronous assertion, the decoder reset,
    optical recovery sequencing and simulation-mode reset timing remain
    unchanged. MAX_FANOUT applies only to the new local distribution stage.
    Validation: portable reset/transaction regression; routed recovery and
    physical fan-out remain subject to Candidate E implementation review.
===========================================================================
*/

module SDAOISL10Gto10G_top #(
    // -----------------------------------------------------------------------
    // MASTER SYSTEM MODE SWITCH (SINGLE-KNOB CONTROL FOR ALL SUBMODULES)
    //   1 = Standalone Simulation Mode:
    //       - Activates internal 2,000-byte Jumbo packet generator.
    //       - Bypasses 10G Ethernet PCS/PMA IP and uses local FSO GTHE3_COMMON.
    //       - Enables single-FPGA loopback ARQ & scaled timer; allows TB error inject.
    //   0 = Full Hardware / Shared-QPLL0 Duplex Mode (REQUIRED FOR SYNTHESIS):
    //       - Disables internal packet gen; uses external PC Python UDP via SFP1.
    //       - Instantiates unified SFP1 Ethernet PHY (X1Y10, QPLL0 owner) and
    //         shares QPLL0 with SFP2 FSO GTH (X1Y9); forces error_inject mask OFF.
    //       - Enables two-terminal peer ARQ routing, normative timers, 100 MHz
    //         QPLL0 recovery supervisor, Batch 2 baseband/egress recovery, and VIO.
    // -----------------------------------------------------------------------
    parameter SIM_MODE                       = 1,

    // -----------------------------------------------------------------------
    // SELECTIVE REPEAT ARQ TOPOLOGY & TIMER PARAMETERS (SDA OISL v2.1.2)
    // -----------------------------------------------------------------------
    // ARQ Feedback Routing Mode (Automatically follows SIM_MODE unless overridden):
    //   1 = Single-FPGA Optical Loopback (routes local RX CRC 'arq_fb_*' to TX tracker).
    //   0 = Two-Terminal Hardware Link (uses remote peer Header 'peer_fb_*' for TX tracker
    //       and places local RX CRC feedback into outbound TX FSO Header RXFN/ACK).
    parameter LOOPBACK_ARQ_DIRECT            = (SIM_MODE != 0),

    // ARQ Holdoff Timer Scaling Mode (Automatically follows SIM_MODE):
    //   1 = Simulation-Scaled Mode (uses 'ARQ_HOLDOFF_TICKS' directly in tx0_clk cycles).
    //   0 = Normative Hardware Mode (uses full SDA OISL holdoff formula from CFG & MULT).
    parameter ARQ_SIM_SCALE_ENABLE           = (SIM_MODE != 0),

    // Normative 8-bit ARQ Holdoff Configuration Register (Range: 8'd0 .. 8'd255):
    //   Active when ARQ_SIM_SCALE_ENABLE == 0 (Hardware Mode). Default 8'd255 sets the
    //   maximum normative holdoff window per SDA OISL v2.1.2.
    parameter [7:0]  ARQ_HOLDOFF_CFG         = 8'd255,

    // Normative ARQ Holdoff Window Multiplier (Integer >= 1):
    //   Active when ARQ_SIM_SCALE_ENABLE == 0 (Hardware Mode). Scales ARQ_HOLDOFF_CFG
    //   (Default = 16) to cover full optical propagation + FEC/deframer RTT.
    parameter integer ARQ_HOLDOFF_MULT       = 16,

    // Maximum ARQ Retransmission Attempts per DATA Frame (Range: 3'd0 .. 3'd7):
    //   Default 3'd5 allows up to 5 retransmissions (6 total TX attempts) before
    //   declaring retry exhaustion and releasing the TX tracker/RAM slot.
    parameter [2:0]  ARQ_MAX_RETX            = 3'd5,

    // Simulation-Only Holdoff Timeout in tx0_clk Cycles (322.265625 MHz):
    //   Active ONLY when ARQ_SIM_SCALE_ENABLE == 1 (ignored in Hardware Mode).
    //   - 16'd500  : Default fast baseline for Mode 0 (Clean) & Mode 1 (FEC Repair).
    //   - 16'd8000 : Overridden by testbench in Mode 2 (~24.82 us > ~13.5 us RTT)
    //                so every retransmission is causally triggered by NAK arrival.
    parameter [15:0] ARQ_HOLDOFF_TICKS       = 16'd500,

    // -----------------------------------------------------------------------
    // 10G ETHERNET PCS/PMA & 100 MHz SHARED-QPLL0 RECOVERY SUPERVISOR PARAMETERS
    // (Active ONLY when SIM_MODE == 0; ignored when SIM_MODE == 1)
    // -----------------------------------------------------------------------
    // 10GBASE-R PCS/PMA RX Reset Timer Speedup Control (for SIM_MODE == 0):
    //   1'b0 = Hardware Nominal/Max CDR Reset Wait (1,121,562 cycles = ~3.59 ms;
    //          MUST remain 1'b0 for FPGA hardware synthesis).
    //   1'b1 = Simulation Speedup Wait (1,515 cycles = ~4.85 us; overridden ONLY
    //          by SIM_MODE == 0 xsim testbenches to speed up PHY bring-up).
    parameter        ETH_SIM_SPEEDUP          = 1'b0,

    // QPLL0 Lock / Re-Lock Timeout in clk_100M Cycles (100.0 MHz, 10 ns/cycle):
    //   Maximum wait window in QPLL_SUP_STARTUP_WAIT and QPLL_SUP_RELOCK_WAIT
    //   before declaring a QPLL0 lock timeout. Default 24'd200_000 = 2.00 ms.
    parameter [23:0] QPLL_STARTUP_TIMEOUT_CYC = 24'd200_000,

    // QPLL0 Inter-Retry Cooldown in clk_100M Cycles (100.0 MHz, 10 ns/cycle):
    //   Mandatory quiet wait in QPLL_SUP_COOLDOWN before issuing a new Ethernet
    //   PHY reset pulse after a timeout, preventing reset oscillation.
    //   Default 24'd100_000 = 1.00 ms.
    parameter [23:0] QPLL_RETRY_COOLDOWN_CYC  = 24'd100_000,

    // QPLL0 Lock Stability Qualification Window in clk_100M Cycles (10 ns/cycle):
    //   Number of consecutive cycles 'shared_qpll0_lock' must stay HIGH before
    //   transitioning to QPLL_SUP_NORMAL. Default 8'd64 = 640 ns.
    parameter [7:0]  QPLL_LOCK_QUAL_CYC       = 8'd64,

    // Controlled Ethernet PHY Active-High Reset Pulse Width in clk_100M Cycles (10 ns/cycle):
    //   Exact duration of controlled 'eth_reset' recovery pulses issued in QPLL_SUP_PULSE_RST
    //   once master_rst_n_100m is active (cold power-on reset naturally spans MMCM/POR settle
    //   plus ETH_PHY_RST_PULSE_CYC cycles). Default 6'd32 = exact 320.0 ns (~50 coreclk cycles).
    parameter [5:0]  ETH_PHY_RST_PULSE_CYC    = 6'd32
)(
    input  wire        sys_clk_p,
    input  wire        sys_clk_n,
    output wire [1:0]  tx_disable,
    input  wire        fso_refclk_n,
    input  wire        fso_refclk_p,
    output wire        fan,
`ifdef SYNTHESIS
    // Hardware-Only Physical Board Control, Status & Active SFP1/SFP2 Serial Lanes
    // (Automatically selected by Vivado during Run Synthesis / Generate Bitstream)
    input  wire [1:0]  sfp_loss,
    input  wire        sys_rst_btn_n,
    input  wire [1:0]  RXN_IN,
    input  wire [1:0]  RXP_IN,
    output wire [1:0]  TXN_OUT,
    output wire [1:0]  TXP_OUT,
    output wire [3:0]  led_status
`else
    // Simulation-Compatible Reference Clocks, 4-Lane Bus & Observation Ports
    // (Automatically selected by Vivado xsim during Run Simulation)
    input  wire        mgtrefclk_n,
    input  wire        mgtrefclk_p,    
    input  wire [3:0]  RXN_IN,
    input  wire [3:0]  RXP_IN,
    output wire [3:0]  TXN_OUT,
    output wire [3:0]  TXP_OUT,
    
    // Probing & Status Outputs
    output wire [31:0] tx_fso_data_out,
    output wire        tx_fso_valid_out,
    output wire [31:0] rx_fso_data_out,
    output wire        rx_fso_valid_out,
    output wire [7:0]  rx_dec_hdr_tdata,
    output wire        rx_dec_hdr_tvalid,
    output wire [31:0] rx_dec_pld_tdata,
    output wire        rx_dec_pld_tvalid,
    output wire [31:0] pc2_xgmii_txd,
    output wire [3:0]  pc2_xgmii_txc,
    output wire        rx_preamble_locked,
    output wire        rx_block_locked,
    output wire        gth_link_up,
    output wire        eth_data_error_flag
`endif
);

    // =======================================================
    // SYNTHESIS SAFETY GUARD:
    // Prevents accidental FPGA bitstream synthesis with SIM_MODE != 0
    // without instantiating a dummy missing module in the Sources tree.
    // =======================================================
`ifdef SYNTHESIS
    generate
        if (SIM_MODE != 0) begin : gen_synth_requires_sim_mode_0
            initial begin
                $fatal(1, "[SYNTHESIS GUARD] SIM_MODE is %0d! Set parameter SIM_MODE = 0 in SDAOISL10Gto10G_top.v before running FPGA Synthesis.", SIM_MODE);
            end
        end
    endgenerate
`endif

    // =======================================================
    // INTERNAL DECLARATIONS FOR SYNTHESIS vs SIMULATION PORTS
    // Preserves internal wires when observation ports are hidden in synthesis
    // =======================================================
    wire [3:0] led_status_int;

`ifdef SYNTHESIS
    wire        mgtrefclk_n = 1'b0;
    wire        mgtrefclk_p = 1'b0;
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

    wire [1:0]  sfp_loss_in      = sfp_loss;
    wire        sys_rst_btn_n_in = sys_rst_btn_n;
    assign      led_status       = led_status_int;
`else
    wire [1:0]  sfp_loss_in      = 2'b00;
    wire        sys_rst_btn_n_in = 1'b1;
    wire [3:0]  led_status       = led_status_int;
`endif

    // =======================================================
    // CLOCKING, INTERCONNECT & RESET WIRES
    // =======================================================
    wire sys_clk;
    wire clk_100M;
    wire clk_logic;
    wire clk_wiz_locked;
    wire tx0_clk;
    wire rx0_clk;

    wire rst_n;
    wire rst_n_100m;
    wire rst_n_tx0;
    wire rst_n_rx0;
    wire eth_reset;

    wire        eth_phy_tx_disable;
    wire        eth_datapath_clk;
    wire [3:0]  telemetry_crc_events;
    wire [1:0]  telemetry_launch_events;
    wire        telemetry_clean_term;
    wire        eth_datapath_rst_n;
    wire        shared_qpll0_clk;
    wire        shared_qpll0_refclk;
    wire        shared_qpll0_lock;
    wire [7:0]  eth_core_status;
    wire        eth_resetdone;
    wire        eth_txuserrdy;

    wire        fso_ext_tx_dp_rst;
    wire        fso_ext_rx_dp_rst;
    wire        fso_gtpowergood;
    wire        fso_qpll0_reset_req_unused;
    wire [2:0]  fso_rec_state;
    wire [7:0]  fso_rec_retry_cnt;

    wire        gth_tx_ready;
    wire        gth_rx_ready;
    wire        tx_pipe_xfer_ready_w;
    wire        rx_pipe_xfer_ready_w;

    wire [5:0]  eg_clean_term_gray_w;
    wire        eg_fault_event_w;
    wire        eg_epoch_freeze_req_w;
    wire        eg_epoch_freeze_ack_w;
    wire [5:0]  eg_epoch_final_bin_w;
    wire        eg_transport_rst_req_w;
    wire        eg_transport_rst_ack_w;

    wire        hdr_crc_ok_w;
    wire        pld_crc_ok_w;

    wire        fso_txp_ch1, fso_txn_ch1;
    wire        eth_txp_ch0, eth_txn_ch0;

    assign tx_disable = (SIM_MODE == 0) ? {1'b0, eth_phy_tx_disable} : 2'b00;
    assign fan        = 1'b0;

    IBUFGDS sys_clk_inst (
        .I  (sys_clk_p),
        .IB (sys_clk_n),
        .O  (sys_clk)
    );

    clk_wiz_0 clk_wiz_0_inst (
        .clk_in1  (sys_clk),
        .reset    (1'b0),
        .locked   (clk_wiz_locked),
        .clk_out1 (clk_100M),
        .clk_out2 (clk_logic)
    );

    // =======================================================
    // 1. INGRESS TRAFFIC SOURCE (SIMULATION vs HARDWARE)
    // =======================================================
    wire [31:0] xgmii_txd_in;
    wire [3:0]  xgmii_txc_in;

    generate
        if (SIM_MODE == 1) begin : gen_sim_mode
            wire        trigger_en;
            wire [31:0] gen_axis_tdata;
            wire [3:0]  gen_axis_tkeep;
            wire        gen_axis_tvalid;
            wire        gen_axis_tlast;
            wire        gen_axis_tready;

            autorun autorun_inst (
                .clk   (tx0_clk),
                .rst_n (rst_n),
                .flag  (trigger_en) 
            );

            eth_axis_packet_gen packet_gen_inst (
                .clk              (tx0_clk),
                .rst_n            (rst_n),
                .trigger          (trigger_en),
                .frame_size_bytes (16'd2000), 
                .m_axis_tdata     (gen_axis_tdata),
                .m_axis_tkeep     (gen_axis_tkeep),
                .m_axis_tvalid    (gen_axis_tvalid),
                .m_axis_tlast     (gen_axis_tlast),
                .m_axis_tready    (gen_axis_tready)
            );

            xgmii_tx_encoder xgmii_encoder_inst (
                .clk              (tx0_clk),
                .rst_n            (rst_n),
                .s_axis_tdata     (gen_axis_tdata),
                .s_axis_tkeep     (gen_axis_tkeep),
                .s_axis_tvalid    (gen_axis_tvalid),
                .s_axis_tlast     (gen_axis_tlast),
                .s_axis_tready    (gen_axis_tready),
                .xgmii_txd        (xgmii_txd_in),
                .xgmii_txc        (xgmii_txc_in)
            );
        end else begin : gen_hw_mode
            assign xgmii_txd_in = 32'd0;
            assign xgmii_txc_in = 4'd0;
        end
    endgenerate

    // =======================================================
    // 2. ETHERNET RX/TX FRONT-END (Unified SFP1 Duplex PHY @ X1Y10)
    //    Note: Both front_end_inst and u_fso_gth_core connect directly to
    //    fso_refclk_p/n (Pin T6/T5, Bank 226 MGTREFCLK1). Because IBUFDS_GTE3
    //    is mutually exclusive across SIM_MODE == 0 (inside front_end_inst)
    //    and SIM_MODE == 1 (inside u_fso_gth_core), exactly one IBUFDS_GTE3
    //    is elaborated on T6/T5 with zero fabric LUTs on the dedicated net.
    // =======================================================
    wire [31:0] seg_axis_tdata;
    wire        seg_axis_tvalid;
    wire        seg_axis_tlast;
    wire        seg_axis_tready;
    wire [13:0] seg_valid_bytes; // [Rev 2.8 - Fix A18] Full 14-bit packet/segment byte count

    eth_rx_front_end_top #(
        .RUN_MODE (SIM_MODE)
    ) front_end_inst (
        .clk                 (tx0_clk),
        .rst_n               (rst_n),
        .xgmii_rxd           (xgmii_txd_in),  
        .xgmii_rxc           (xgmii_txc_in),
        .backend_xgmii_txd   (pc2_xgmii_txd),
        .backend_xgmii_txc   (pc2_xgmii_txc),
        .fso_data_out        (seg_axis_tdata),     
        .fso_valid           (seg_axis_tvalid),
        .fso_last            (seg_axis_tlast),
        .fso_ready           (seg_axis_tready),
        .seg_valid_bytes     (seg_valid_bytes),
        .refclk_p            (fso_refclk_p),
        .refclk_n            (fso_refclk_n),
        .reset               (eth_reset),
        .dclk                (clk_100M),
        .sfp_signal_detect   (~sfp_loss_in[0]),
        .sim_speedup_control (ETH_SIM_SPEEDUP),
        .rxp                 (RXP_IN[0]),    
        .rxn                 (RXN_IN[0]),
        .txp                 (eth_txp_ch0),
        .txn                 (eth_txn_ch0),
        .phy_tx_disable      (eth_phy_tx_disable),
        .eth_datapath_clk    (eth_datapath_clk),
        .eth_datapath_rst_n  (eth_datapath_rst_n),
        .shared_qpll0_clk    (shared_qpll0_clk),
        .shared_qpll0_refclk (shared_qpll0_refclk),
        .shared_qpll0_lock   (shared_qpll0_lock),
        .eth_core_status     (eth_core_status),
        .eth_resetdone       (eth_resetdone),
        .eth_txuserrdy       (eth_txuserrdy)
    );

    // =======================================================
    // 3. SDA ENCODER (Connected to Dual-Channel Closed-Loop ARQ Feedback)
    // =======================================================
    wire [15:0] arq_fb_rxfn;
    wire        arq_fb_ack;
    wire        arq_fb_ack_valid;

    // [Rev 2.7 - Fix N05] Dedicated Peer Header ACK Wires
    wire [15:0] peer_fb_rxfn;
    wire        peer_fb_ack;
    wire        peer_fb_ack_valid;

    sda_encoder #(
        .SIM_MODE             (SIM_MODE),
        .LOOPBACK_ARQ_DIRECT  (LOOPBACK_ARQ_DIRECT),
        .ARQ_SIM_SCALE_ENABLE (ARQ_SIM_SCALE_ENABLE),
        .ARQ_HOLDOFF_CFG      (ARQ_HOLDOFF_CFG),
        .ARQ_HOLDOFF_MULT     (ARQ_HOLDOFF_MULT),
        .ARQ_MAX_RETX         (ARQ_MAX_RETX),
        .ARQ_HOLDOFF_TICKS    (ARQ_HOLDOFF_TICKS)
    ) sda_encoder_inst (
        .clk_feedback        (rx0_clk),
        .clk_logic           (clk_logic), 
        .clk_gth             (tx0_clk),   
        .rst_n               (rst_n),
        .gth_tx_ready        (gth_tx_ready),
        .tx_pipe_xfer_ready  (tx_pipe_xfer_ready_w),
        .s_axis_eth_tdata    (seg_axis_tdata),
        .s_axis_eth_tvalid   (seg_axis_tvalid),
        .s_axis_eth_tlast    (seg_axis_tlast),
        .s_axis_eth_tready   (seg_axis_tready),
        .seg_valid_bytes     (seg_valid_bytes),
        .mgmt_trigger_1hz    (1'b0),
        .rx_phy_ts_sec       (6'd15),
        .rx_phy_ts_picosec   (40'd16678204759),
        .tx_phy_ts_sec       (6'd15),
        .tx_phy_ts_picosec   (40'd0),
        .range_meters        (64'h4153_12D0_0000_0000),
        .range_ts_sec        (32'd1476000000),
        .range_ts_picosec    (40'd0),
        .ts_valid            (1'b1),
        .tod_seconds_in      (6'd15), 
        .fcch_opcode         (4'hF),      // [Rev 2.7] Normative Table 2-12 'No Message' (4'b1111)
        .fcch_pl             (16'hFFFF),  // [Rev 2.7] Normative Sec. 2.6.3.3.5 All-Ones (16'hFFFF)
        .rx_rxfn_in          (arq_fb_rxfn),      
        .rx_ack_in           (arq_fb_ack),       
        .rx_ack_valid_in     (arq_fb_ack_valid),
        .peer_rxfn_in        (peer_fb_rxfn),
        .peer_ack_in         (peer_fb_ack),
        .peer_ack_valid_in   (peer_fb_ack_valid),
        .tx_fso_data_out     (tx_fso_data_out),
        .tx_fso_valid_out    (tx_fso_valid_out),
        .eth_data_error_flag (eth_data_error_flag),
        .telemetry_launch_events (telemetry_launch_events)
    );

    // =======================================================
    // 4. GTH 64B/66B OPTICAL TRANSCEIVER (SFP2 Channel 1 @ X1Y9)
    // =======================================================
    wire        tx_gearbox_stall;
    wire [31:0] gt_txdata_int;
    wire [5:0]  gt_txheader_int;
    wire [6:0]  gt_txsequence_int;

    wire [31:0] gt_rxdata_int;
    wire [1:0]  gt_rxdatavalid_int;
    wire [5:0]  gt_rxheader_int;
    wire [1:0]  gt_rxheadervalid_int;
    wire [1:0]  gt_rxstartofseq_int;
    wire        gt_rxgearboxslip_int;

    gth64b66b_tx #(
        .SIM_MODE           (SIM_MODE)
    ) u_gth64b66b_tx (
        .clk_312_5          (tx0_clk),
        .clk_gth            (tx0_clk),
        .rst_n              (rst_n_tx0),
        .gth_tx_ready       (gth_tx_ready),
        .tx_pipe_xfer_ready (tx_pipe_xfer_ready_w),
        .up_data_in         (tx_fso_data_out),
        .up_valid_in        (tx_fso_valid_out),
        .tx_stall_out       (tx_gearbox_stall),
        .gt_txdata_out      (gt_txdata_int),
        .gt_txheader_out    (gt_txheader_int),
        .gt_txsequence_out  (gt_txsequence_int)
    );

    fso_gth_core_wrapper #(
        .SIM_MODE (SIM_MODE)
    ) u_fso_gth_core (
        .clk_100_freerun            (clk_100M),
        .sys_rst_n                  (rst_n_100m),
        .gt_refclk_p                (fso_refclk_p),
        .gt_refclk_n                (fso_refclk_n),
        .shared_qpll0_clk           (shared_qpll0_clk),
        .shared_qpll0_refclk        (shared_qpll0_refclk),
        .shared_qpll0_lock          (shared_qpll0_lock),
        .ext_tx_datapath_rst        (fso_ext_tx_dp_rst),
        .ext_rx_datapath_rst        (fso_ext_rx_dp_rst),
        .txp_out                    (fso_txp_ch1),
        .txn_out                    (fso_txn_ch1),
        .rxp_in                     (RXP_IN[1]),
        .rxn_in                     (RXN_IN[1]),
        .tx0_clk                    (tx0_clk),
        .rx0_clk                    (rx0_clk),
        .gth_tx_ready               (gth_tx_ready),
        .gth_rx_ready               (gth_rx_ready),
        .gth_link_up                (gth_link_up),
        .fso_gtpowergood            (fso_gtpowergood),
        .fso_qpll0_reset_req_unused (fso_qpll0_reset_req_unused),
        .fso_rec_state_out          (fso_rec_state),
        .fso_rec_retry_cnt_out      (fso_rec_retry_cnt),
        .gt_txdata_in               (gt_txdata_int),
        .gt_txheader_in             (gt_txheader_int),
        .gt_txsequence_in           (gt_txsequence_int),
        .gt_rxdata_out              (gt_rxdata_int),
        .gt_rxdatavalid_out         (gt_rxdatavalid_int),
        .gt_rxheader_out            (gt_rxheader_int),
        .gt_rxheadervalid_out       (gt_rxheadervalid_int),
        .gt_rxstartofseq_out        (gt_rxstartofseq_int),
        .gt_rxgearboxslip_in        (gt_rxgearboxslip_int)
    );

    // [Rev E.1] Localize the RX elastic-buffer reset tree without changing
    // either ASYNC_REG stage in the master reset synchronizer. The decoder
    // continues to qualify this receiver's block lock before releasing data.
    // The fan-out objective does not change any clock or protocol constant.
    wire rst_n_rx_elastic;
    generate
        if (SIM_MODE == 0) begin : gen_hw_rx_elastic_reset_distribution
            (* MAX_FANOUT = 128 *) reg rx_elastic_rst_n_reg = 1'b0;
            always @(posedge rx0_clk or negedge rst_n_rx0) begin
                if (!rst_n_rx0) rx_elastic_rst_n_reg <= 1'b0;
                else           rx_elastic_rst_n_reg <= 1'b1;
            end
            assign rst_n_rx_elastic = rx_elastic_rst_n_reg;
        end else begin : gen_sim_rx_elastic_reset_distribution
            assign rst_n_rx_elastic = rst_n_rx0;
        end
    endgenerate

    gth64b66b_rx #(
        .SIM_MODE             (SIM_MODE),
        .COMMON_CLK_COMPACT   (SIM_MODE == 0)
    ) u_gth64b66b_rx (
        .clk_gth              (rx0_clk),
        .clk_312_5            (rx0_clk),
        .rst_n                (rst_n_rx_elastic), // [Rev E.1] Coherent local release.
        .gth_rx_ready         (gth_rx_ready),
        .rx_pipe_xfer_ready   (rx_pipe_xfer_ready_w),
        .gt_rxdata_in         (gt_rxdata_int),
        .gt_rxdatavalid_in    (gt_rxdatavalid_int),
        .gt_rxheader_in       (gt_rxheader_int),
        .gt_rxheadervalid_in  (gt_rxheadervalid_int),
        .gt_rxgearboxslip_out (gt_rxgearboxslip_int),
        .rx_block_locked      (rx_block_locked),
        .down_data            (rx_fso_data_out),
        .down_dv              (rx_fso_valid_out)
    );

    // =======================================================
    // 5. SDA DECODER (CDC 3 -> core_rx -> CDC 4 -> Deframer -> Reassembly)
    // =======================================================
    wire [31:0] reassembled_eth_tdata;
    wire        reassembled_eth_tvalid;
    wire        reassembled_eth_tlast;
    wire [1:0]  reassembled_eth_rem_mod4;
    wire        reassembled_eth_tready;

    sda_decoder #(
        .LOOPBACK_ARQ_DIRECT  (LOOPBACK_ARQ_DIRECT),
        .SIM_MODE             (SIM_MODE)
    ) sda_decoder_inst (
        .clk_gth              (rx0_clk),
        .clk_logic            (clk_logic),
        .rst_n                (rst_n),
        .gth_rx_ready         (gth_rx_ready),
        .rx_block_locked      (rx_block_locked),
        .rx_pipe_xfer_ready   (rx_pipe_xfer_ready_w),
        .rx_fso_valid_in      (rx_fso_valid_out),
        .rx_fso_data_in       (rx_fso_data_out),
        .m_axis_eth_tdata     (reassembled_eth_tdata),
        .m_axis_eth_tvalid    (reassembled_eth_tvalid),
        .m_axis_eth_tlast     (reassembled_eth_tlast),
        .m_axis_eth_tkeep_rem (reassembled_eth_rem_mod4),
        .m_axis_eth_tready    (reassembled_eth_tready),
        .eg_clean_term_gray   (eg_clean_term_gray_w),
        .eg_fault_event       (eg_fault_event_w),
        .eg_epoch_freeze_req  (eg_epoch_freeze_req_w),
        .eg_epoch_freeze_ack  (eg_epoch_freeze_ack_w),
        .eg_epoch_final_bin   (eg_epoch_final_bin_w),
        .eg_transport_rst_req (eg_transport_rst_req_w),
        .eg_transport_rst_ack (eg_transport_rst_ack_w),
        .arq_fb_rxfn          (arq_fb_rxfn),
        .arq_fb_ack           (arq_fb_ack),
        .arq_fb_ack_valid     (arq_fb_ack_valid),
        .peer_fb_rxfn         (peer_fb_rxfn),
        .peer_fb_ack          (peer_fb_ack),
        .peer_fb_ack_valid    (peer_fb_ack_valid),
        .m_axis_hdr_tvalid    (rx_dec_hdr_tvalid),
        .m_axis_hdr_tdata     (rx_dec_hdr_tdata),
        .m_axis_fso_tvalid    (rx_dec_pld_tvalid),
        .m_axis_fso_tdata     (rx_dec_pld_tdata),
        .rx_preamble_locked   (rx_preamble_locked),
        .hdr_crc_ok           (hdr_crc_ok_w),
        .pld_crc_ok           (pld_crc_ok_w),
        .telemetry_crc_events (telemetry_crc_events)
    );

    // =======================================================
    // 6. ETHERNET TX BACK-END (Formats XGMII TX to SFP1 Duplex PHY)
    // =======================================================
    eth_tx_back_end_top #(
        .RUN_MODE             (SIM_MODE),
        .EXACT_LAST_BYTES     (1)
    ) back_end_inst (
        .clk                  (rx0_clk),
        .rst_n                (rst_n),
        .eth_datapath_clk     (eth_datapath_clk),
        .eth_datapath_rst_n   (eth_datapath_rst_n),
        .eth_pcs_block_lock   (eth_core_status[0]),
        .data_in              (reassembled_eth_tdata),
        .en                   (reassembled_eth_tvalid),
        .last_in              (reassembled_eth_tlast),
        .rem_mod4_in          (reassembled_eth_rem_mod4),
        .telemetry_clean_term (telemetry_clean_term),
        .ready_out            (reassembled_eth_tready),
        .eg_clean_term_gray   (eg_clean_term_gray_w),
        .eg_fault_event       (eg_fault_event_w),
        .eg_epoch_freeze_req  (eg_epoch_freeze_req_w),
        .eg_epoch_freeze_ack  (eg_epoch_freeze_ack_w),
        .eg_epoch_final_bin   (eg_epoch_final_bin_w),
        .eg_transport_rst_req (eg_transport_rst_req_w),
        .eg_transport_rst_ack (eg_transport_rst_ack_w),
        .xgmii_txd            (pc2_xgmii_txd),
        .xgmii_txc            (pc2_xgmii_txc)
    );

`ifdef SYNTHESIS
    assign TXP_OUT = {fso_txp_ch1, eth_txp_ch0};
    assign TXN_OUT = {fso_txn_ch1, eth_txn_ch0};
`else
    assign TXP_OUT = {2'b00, fso_txp_ch1, eth_txp_ch0};
    assign TXN_OUT = {2'b00, fso_txn_ch1, eth_txn_ch0};
`endif

    // =======================================================
    // 7. SYSTEM RESET, QPLL0 OWNER RECOVERY SUPERVISOR & VIO TELEMETRY
    //    - SIM_MODE == 1: Preserves exact baseline reset wiring (rst_n = clk_wiz_locked)
    //      with zero additional registers in the Grand Top schematic.
    //    - SIM_MODE == 0: Activates per-domain reset synchronizers, 100 MHz
    //      non-self-resetting QPLL0 owner recovery FSM, and gt_vio_0 hub.
    // =======================================================
    generate
        if (SIM_MODE != 0) begin : gen_sim_reset_passthru
            // [Rev 2.4 - Audit Fix F06] Exact baseline reset mapping for frozen regressions
            assign rst_n             = clk_wiz_locked;
            assign rst_n_100m        = clk_wiz_locked;
            assign rst_n_tx0         = clk_wiz_locked;
            assign rst_n_rx0         = clk_wiz_locked;
            assign eth_reset         = ~clk_wiz_locked;
            assign fso_ext_tx_dp_rst = 1'b0;
            assign fso_ext_rx_dp_rst = 1'b0;
            assign led_status_int    = {rx_preamble_locked, rx_block_locked, 1'b0, gth_link_up};
        end else begin : gen_hw_supervisor_and_vio
            // -----------------------------------------------------------------
            // 7A. Physical Button Glitch Filter & VIO Control Rising-Edge Pulses
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] btn_rst_n_sync_r = 2'b11;
            reg [4:0] btn_low_cnt      = 5'd0;
            reg       btn_rst_asserted = 1'b0;

            always @(posedge clk_100M or negedge clk_wiz_locked) begin
                if (!clk_wiz_locked) begin
                    btn_rst_n_sync_r <= 2'b00;
                    btn_low_cnt      <= 5'd0;
                    btn_rst_asserted <= 1'b1;
                end else begin
                    btn_rst_n_sync_r <= {btn_rst_n_sync_r[0], sys_rst_btn_n_in};
                    if (!btn_rst_n_sync_r[1]) begin
                        if (btn_low_cnt < 5'd16)
                            btn_low_cnt <= btn_low_cnt + 5'd1;
                        else
                            btn_rst_asserted <= 1'b1;
                    end else begin
                        btn_low_cnt      <= 5'd0;
                        btn_rst_asserted <= 1'b0;
                    end
                end
            end

            wire        vio_master_rst_raw;
            wire        vio_eth_phy_rst_raw;
            wire        vio_fso_tx_dp_rst_raw;
            wire        vio_fso_rx_dp_rst_raw;
            wire        vio_clr_telemetry_raw;
            wire        vio_err_inj_en_reserved;
            wire [19:0] vio_probe_out6;
            wire [19:0] vio_probe_out7;

            reg       vio_master_rst_d1    = 1'b0;
            reg       vio_eth_phy_rst_d1   = 1'b0;
            reg       vio_clr_telemetry_d1 = 1'b0;
            reg [5:0] vio_master_stretch   = 6'd0;

            wire vio_master_rst_rise    = vio_master_rst_raw    & ~vio_master_rst_d1;
            wire vio_eth_phy_rst_rise   = vio_eth_phy_rst_raw   & ~vio_eth_phy_rst_d1;
            wire vio_clr_telemetry_rise = vio_clr_telemetry_raw & ~vio_clr_telemetry_d1;

            always @(posedge clk_100M or negedge clk_wiz_locked) begin
                if (!clk_wiz_locked) begin
                    vio_master_rst_d1    <= 1'b0;
                    vio_eth_phy_rst_d1   <= 1'b0;
                    vio_clr_telemetry_d1 <= 1'b0;
                    vio_master_stretch   <= 6'd0;
                end else begin
                    vio_master_rst_d1    <= vio_master_rst_raw;
                    vio_eth_phy_rst_d1   <= vio_eth_phy_rst_raw;
                    vio_clr_telemetry_d1 <= vio_clr_telemetry_raw;

                    if (vio_master_rst_rise)
                        vio_master_stretch <= 6'd32;
                    else if (vio_master_stretch != 6'd0)
                        vio_master_stretch <= vio_master_stretch - 6'd1;
                end
            end

            // -----------------------------------------------------------------
            // 7B. Master System Reset & Per-Domain Reset Synchronizers
            //     Asserts only on MMCM unlock, physical reset button, or explicit
            //     VIO master session reset; never triggered by optical glitches!
            // -----------------------------------------------------------------
            wire master_rst_req = (~clk_wiz_locked) | btn_rst_asserted | (vio_master_stretch != 6'd0);

            reg [4:0] por_settle_cnt    = 5'd0;
            reg       master_rst_n_100m = 1'b0;

            always @(posedge clk_100M or posedge master_rst_req) begin
                if (master_rst_req) begin
                    por_settle_cnt    <= 5'd0;
                    master_rst_n_100m <= 1'b0;
                end else if (por_settle_cnt < 5'd16) begin
                    por_settle_cnt    <= por_settle_cnt + 5'd1;
                    master_rst_n_100m <= 1'b0;
                end else begin
                    master_rst_n_100m <= 1'b1;
                end
            end

            (* ASYNC_REG = "TRUE" *) reg [1:0] logic_rst_n_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] tx0_rst_n_sync_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rx0_rst_n_sync_r   = 2'b00;

            always @(posedge clk_logic or negedge master_rst_n_100m) begin
                if (!master_rst_n_100m) logic_rst_n_sync_r <= 2'b00;
                else                    logic_rst_n_sync_r <= {logic_rst_n_sync_r[0], 1'b1};
            end

            always @(posedge tx0_clk or negedge master_rst_n_100m) begin
                if (!master_rst_n_100m) tx0_rst_n_sync_r <= 2'b00;
                else                    tx0_rst_n_sync_r <= {tx0_rst_n_sync_r[0], 1'b1};
            end

            always @(posedge rx0_clk or negedge master_rst_n_100m) begin
                if (!master_rst_n_100m) rx0_rst_n_sync_r <= 2'b00;
                else                    rx0_rst_n_sync_r <= {rx0_rst_n_sync_r[0], 1'b1};
            end

            assign rst_n_100m = master_rst_n_100m;
            assign rst_n      = logic_rst_n_sync_r[1];
            assign rst_n_tx0  = tx0_rst_n_sync_r[1];
            assign rst_n_rx0  = rx0_rst_n_sync_r[1];

            assign fso_ext_tx_dp_rst = vio_fso_tx_dp_rst_raw;
            assign fso_ext_rx_dp_rst = vio_fso_rx_dp_rst_raw;

            // -----------------------------------------------------------------
            // 7C. 100 MHz Shared-QPLL0 Owner Recovery Supervisor
            //     - Runs on free-running clk_100M (never self-reset by eth_reset).
            //     - Distinguishes startup, self-induced reset lock-loss, and new
            //       or transient faults via FDCE-style sticky lock-ok detection.
            //     - Issues exact ETH_PHY_RST_PULSE_CYC (320.0 ns) recovery pulses.
            //     - Never resets QPLL0 due to SFP2 LOS or SDA CRC errors.
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] qpll0_lock_100m_r = 2'b00;
            always @(posedge clk_100M) begin
                qpll0_lock_100m_r <= {qpll0_lock_100m_r[0], shared_qpll0_lock};
            end
            wire qpll0_lock_100m_sync = qpll0_lock_100m_r[1];

            localparam [2:0] QPLL_SUP_POR_RESET    = 3'd0;
            localparam [2:0] QPLL_SUP_STARTUP_WAIT = 3'd1;
            localparam [2:0] QPLL_SUP_NORMAL       = 3'd2;
            localparam [2:0] QPLL_SUP_PULSE_RST    = 3'd3;
            localparam [2:0] QPLL_SUP_RELOCK_WAIT  = 3'd4;
            localparam [2:0] QPLL_SUP_COOLDOWN     = 3'd5;

            localparam [5:0] ETH_RST_LAST_IDX = (ETH_PHY_RST_PULSE_CYC <= 6'd1) ?
                                                6'd0 : (ETH_PHY_RST_PULSE_CYC - 6'd1);

            reg [2:0]  qpll_sup_state       = QPLL_SUP_POR_RESET;
            reg [23:0] qpll_sup_timer       = 24'd0;
            reg [7:0]  qpll_lock_qual_cnt   = 8'd0;
            reg [5:0]  relock_settle_cnt    = 6'd0;
            reg [5:0]  eth_rst_pulse_cnt    = 6'd0;
            reg        eth_phy_rst_out      = 1'b1;
            reg        vio_eth_rst_lat      = 1'b0;
            reg [3:0]  qpll_owner_retry_cnt = 4'd0;

            // [Rev 3.5] Scoped Sticky Lock-OK Detector (FDCE asynchronous clear):
            // - Cleared asynchronously whenever shared_qpll0_lock == 0 (fault overrides
            //   synchronous re-arm; silicon minimum pulse bounded by FDCE T_RPW).
            // - Held synchronously at 0 during POR, PULSE_RST, and the 32-cycle (320 ns)
            //   post-eth_reset settle window in RELOCK_WAIT so the owner IP's internal
            //   qpllreset (~170..270 ns after eth_reset release) is never treated as a
            //   new fault after recovery completes.
            wire sup_qpll0_loss_async = ~shared_qpll0_lock;
            wire sup_force_sticky_clr = (!master_rst_n_100m) ||
                                        (qpll_sup_state == QPLL_SUP_POR_RESET) ||
                                        (qpll_sup_state == QPLL_SUP_PULSE_RST) ||
                                        ((qpll_sup_state == QPLL_SUP_RELOCK_WAIT) &&
                                         (relock_settle_cnt < 6'd32));
            wire sup_rearm_sticky_ok  = ((qpll_sup_state == QPLL_SUP_STARTUP_WAIT) &&
                                         qpll0_lock_100m_sync && (qpll_lock_qual_cnt == 8'd0)) ||
                                        ((qpll_sup_state == QPLL_SUP_RELOCK_WAIT) &&
                                         (relock_settle_cnt >= 6'd32) &&
                                         qpll0_lock_100m_sync && (qpll_lock_qual_cnt == 8'd0)) ||
                                        ((qpll_sup_state == QPLL_SUP_COOLDOWN) &&
                                         qpll0_lock_100m_sync && (qpll_lock_qual_cnt == 8'd0));

            reg sup_qpll0_ok_sticky = 1'b0;
            always @(posedge clk_100M or posedge sup_qpll0_loss_async) begin
                if (sup_qpll0_loss_async) begin
                    sup_qpll0_ok_sticky <= 1'b0;
                end else if (sup_force_sticky_clr) begin
                    sup_qpll0_ok_sticky <= 1'b0;
                end else if (sup_rearm_sticky_ok) begin
                    sup_qpll0_ok_sticky <= 1'b1;
                end
            end

            (* ASYNC_REG = "TRUE" *) reg [1:0] sup_qpll0_ok_sync_r = 2'b00;
            always @(posedge clk_100M) begin
                sup_qpll0_ok_sync_r <= {sup_qpll0_ok_sync_r[0], sup_qpll0_ok_sticky};
            end
            wire sup_qpll0_ok_100m = sup_qpll0_ok_sync_r[1];

            always @(posedge clk_100M) begin
                if (!master_rst_n_100m) begin
                    qpll_sup_state       <= QPLL_SUP_POR_RESET;
                    qpll_sup_timer       <= 24'd0;
                    qpll_lock_qual_cnt   <= 8'd0;
                    relock_settle_cnt    <= 6'd0;
                    eth_rst_pulse_cnt    <= 6'd0;
                    eth_phy_rst_out      <= 1'b1;
                    vio_eth_rst_lat      <= 1'b0;
                    qpll_owner_retry_cnt <= 4'd0;
                end else begin
                    if (vio_clr_telemetry_rise)
                        qpll_owner_retry_cnt <= 4'd0;

                    case (qpll_sup_state)
                        QPLL_SUP_POR_RESET: begin
                            eth_phy_rst_out    <= 1'b1;
                            qpll_sup_timer     <= 24'd0;
                            qpll_lock_qual_cnt <= 8'd0;
                            relock_settle_cnt  <= 6'd0;
                            if (eth_rst_pulse_cnt >= ETH_RST_LAST_IDX) begin
                                eth_phy_rst_out   <= 1'b0;
                                eth_rst_pulse_cnt <= 6'd0;
                                qpll_sup_state    <= QPLL_SUP_STARTUP_WAIT;
                            end else begin
                                eth_rst_pulse_cnt <= eth_rst_pulse_cnt + 6'd1;
                            end
                        end

                        QPLL_SUP_STARTUP_WAIT: begin
                            eth_phy_rst_out <= 1'b0;
                            if (qpll0_lock_100m_sync) begin
                                if (qpll_lock_qual_cnt == 8'd0) begin
                                    // Cycle 0 triggers sup_rearm_sticky_ok
                                    qpll_lock_qual_cnt <= 8'd1;
                                end else if ((qpll_lock_qual_cnt >= 8'd4) && !sup_qpll0_ok_100m) begin
                                    // Transient lock drop during startup qualification; restart
                                    qpll_lock_qual_cnt <= 8'd0;
                                end else if (qpll_lock_qual_cnt >= QPLL_LOCK_QUAL_CYC - 8'd1) begin
                                    if (sup_qpll0_ok_100m) begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                        qpll_sup_timer     <= 24'd0;
                                        qpll_sup_state     <= QPLL_SUP_NORMAL;
                                    end else begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                    end
                                end else begin
                                    qpll_lock_qual_cnt <= qpll_lock_qual_cnt + 8'd1;
                                end
                            end else begin
                                qpll_lock_qual_cnt <= 8'd0;
                                if (qpll_sup_timer >= QPLL_STARTUP_TIMEOUT_CYC - 24'd1) begin
                                    qpll_sup_timer <= 24'd0;
                                    qpll_sup_state <= QPLL_SUP_COOLDOWN;
                                end else begin
                                    qpll_sup_timer <= qpll_sup_timer + 24'd1;
                                end
                            end
                        end

                        QPLL_SUP_NORMAL: begin
                            eth_phy_rst_out    <= 1'b0;
                            qpll_sup_timer     <= 24'd0;
                            qpll_lock_qual_cnt <= 8'd0;
                            relock_settle_cnt  <= 6'd0;
                            eth_rst_pulse_cnt  <= 6'd0;

                            if (!qpll0_lock_100m_sync || !sup_qpll0_ok_100m || vio_eth_rst_lat) begin
                                // [Rev 3.5] Assert eth_phy_rst_out immediately on entry into
                                // QPLL_SUP_PULSE_RST so pulse duration is exact N cycles (320.0 ns).
                                vio_eth_rst_lat   <= 1'b0;
                                eth_phy_rst_out   <= 1'b1;
                                eth_rst_pulse_cnt <= 6'd0;
                                if (qpll_owner_retry_cnt != 4'hF)
                                    qpll_owner_retry_cnt <= qpll_owner_retry_cnt + 4'd1;
                                qpll_sup_state    <= QPLL_SUP_PULSE_RST;
                            end
                        end

                        QPLL_SUP_PULSE_RST: begin
                            // Hold active-high PHY reset across exact ETH_PHY_RST_PULSE_CYC cycles
                            // (counts 0 .. ETH_RST_LAST_IDX). Does NOT clear vio_eth_rst_lat here!
                            qpll_sup_timer     <= 24'd0;
                            qpll_lock_qual_cnt <= 8'd0;
                            relock_settle_cnt  <= 6'd0;

                            if (eth_rst_pulse_cnt >= ETH_RST_LAST_IDX) begin
                                eth_phy_rst_out   <= 1'b0;
                                eth_rst_pulse_cnt <= 6'd0;
                                qpll_sup_state    <= QPLL_SUP_RELOCK_WAIT;
                            end else begin
                                eth_phy_rst_out   <= 1'b1;
                                eth_rst_pulse_cnt <= eth_rst_pulse_cnt + 6'd1;
                            end
                        end

                        QPLL_SUP_RELOCK_WAIT: begin
                            eth_phy_rst_out <= 1'b0;
                            if (relock_settle_cnt < 6'd32) begin
                                // Wait 320 ns post-eth_reset so internal owner qpllreset (~170..270 ns)
                                // asserts cleanly before qualifying QPLL0 re-lock.
                                relock_settle_cnt  <= relock_settle_cnt + 6'd1;
                                qpll_lock_qual_cnt <= 8'd0;
                                qpll_sup_timer     <= qpll_sup_timer + 24'd1;
                            end else if (qpll0_lock_100m_sync) begin
                                if (qpll_lock_qual_cnt == 8'd0) begin
                                    qpll_lock_qual_cnt <= 8'd1;
                                end else if ((qpll_lock_qual_cnt >= 8'd4) && !sup_qpll0_ok_100m) begin
                                    qpll_lock_qual_cnt <= 8'd0;
                                end else if (qpll_lock_qual_cnt >= QPLL_LOCK_QUAL_CYC - 8'd1) begin
                                    if (sup_qpll0_ok_100m) begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                        qpll_sup_timer     <= 24'd0;
                                        qpll_sup_state     <= QPLL_SUP_NORMAL;
                                    end else begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                    end
                                end else begin
                                    qpll_lock_qual_cnt <= qpll_lock_qual_cnt + 8'd1;
                                end
                            end else begin
                                qpll_lock_qual_cnt <= 8'd0;
                                if (qpll_sup_timer >= QPLL_STARTUP_TIMEOUT_CYC - 24'd1) begin
                                    qpll_sup_timer <= 24'd0;
                                    qpll_sup_state <= QPLL_SUP_COOLDOWN;
                                end else begin
                                    qpll_sup_timer <= qpll_sup_timer + 24'd1;
                                end
                            end
                        end

                        QPLL_SUP_COOLDOWN: begin
                            eth_phy_rst_out <= 1'b0;
                            if (qpll0_lock_100m_sync) begin
                                if (qpll_lock_qual_cnt == 8'd0) begin
                                    qpll_lock_qual_cnt <= 8'd1;
                                end else if ((qpll_lock_qual_cnt >= 8'd4) && !sup_qpll0_ok_100m) begin
                                    qpll_lock_qual_cnt <= 8'd0;
                                end else if (qpll_lock_qual_cnt >= QPLL_LOCK_QUAL_CYC - 8'd1) begin
                                    if (sup_qpll0_ok_100m) begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                        qpll_sup_timer     <= 24'd0;
                                        qpll_sup_state     <= QPLL_SUP_NORMAL;
                                    end else begin
                                        qpll_lock_qual_cnt <= 8'd0;
                                    end
                                end else begin
                                    qpll_lock_qual_cnt <= qpll_lock_qual_cnt + 8'd1;
                                end
                            end else begin
                                qpll_lock_qual_cnt <= 8'd0;
                                if (qpll_sup_timer >= QPLL_RETRY_COOLDOWN_CYC - 24'd1) begin
                                    // [Rev 3.5] Exact N-cycle recovery pulse launch after quiet cooldown
                                    qpll_sup_timer    <= 24'd0;
                                    vio_eth_rst_lat   <= 1'b0;
                                    eth_phy_rst_out   <= 1'b1;
                                    eth_rst_pulse_cnt <= 6'd0;
                                    if (qpll_owner_retry_cnt != 4'hF)
                                        qpll_owner_retry_cnt <= qpll_owner_retry_cnt + 4'd1;
                                    qpll_sup_state    <= QPLL_SUP_PULSE_RST;
                                end else begin
                                    qpll_sup_timer <= qpll_sup_timer + 24'd1;
                                end
                            end
                        end

                        default: begin
                            qpll_sup_state <= QPLL_SUP_POR_RESET;
                        end
                    endcase

                    // [Rev 3.5] Set-overrides-clear priority placed AFTER FSM consumption
                    if (vio_eth_phy_rst_rise)
                        vio_eth_rst_lat <= 1'b1;
                end
            end

            assign eth_reset = eth_phy_rst_out;

            // -----------------------------------------------------------------
            // 7D. Event-Driven ARQ/CRC Counter Snapshot Handshake CDC -> VIO
            //     Counts 1-cycle 'arq_fb_ack_valid' frame events in 'rx0_clk'
            //     and transfers coherent 12-bit snapshots to 'clk_100M'.
            // -----------------------------------------------------------------
            reg [5:0]  rx_data_ack_cnt   = 6'd0;
            reg [5:0]  rx_data_nak_cnt   = 6'd0;
            reg [11:0] src_snap_hold_reg = 12'd0;
            reg        src_snap_req_tog  = 1'b0;

            (* ASYNC_REG = "TRUE" *) reg [1:0] src_snap_ack_sync_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] dst_snap_req_sync_r = 2'b00;
            reg        dst_snap_ack_tog          = 1'b0;
            reg [11:0] vio_arq_crc_snapshot_100m = 12'd0;

            always @(posedge rx0_clk or negedge rst_n_rx0) begin
                if (!rst_n_rx0) begin
                    rx_data_ack_cnt     <= 6'd0;
                    rx_data_nak_cnt     <= 6'd0;
                    src_snap_hold_reg   <= 12'd0;
                    src_snap_req_tog    <= 1'b0;
                    src_snap_ack_sync_r <= 2'b00;
                end else begin
                    src_snap_ack_sync_r <= {src_snap_ack_sync_r[0], dst_snap_ack_tog};

                    if (arq_fb_ack_valid) begin
                        if (arq_fb_ack)
                            rx_data_ack_cnt <= rx_data_ack_cnt + 6'd1;
                        else
                            rx_data_nak_cnt <= rx_data_nak_cnt + 6'd1;
                    end

                    // Launch next coherent snapshot only when previous toggle handshake completed
                    if (src_snap_req_tog == src_snap_ack_sync_r[1]) begin
                        src_snap_hold_reg <= {rx_data_nak_cnt, rx_data_ack_cnt};
                        src_snap_req_tog  <= ~src_snap_req_tog;
                    end
                end
            end

            always @(posedge clk_100M) begin
                if (!master_rst_n_100m) begin
                    dst_snap_req_sync_r       <= 2'b00;
                    dst_snap_ack_tog          <= 1'b0;
                    vio_arq_crc_snapshot_100m <= 12'd0;
                end else begin
                    dst_snap_req_sync_r <= {dst_snap_req_sync_r[0], src_snap_req_tog};
                    if (dst_snap_req_sync_r[1] != dst_snap_ack_tog) begin
                        vio_arq_crc_snapshot_100m <= src_snap_hold_reg;
                        dst_snap_ack_tog          <= dst_snap_req_sync_r[1];
                    end
                end
            end

            // -----------------------------------------------------------------
            // 7E. Single-Bit Status 2-FF Synchronizers into 100 MHz VIO & LEDs
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] eth_pcs_lock_100m_r  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] eth_rstdone_100m_r   = 2'b00;
            // [Rev S2.1] Keep TX/RX readiness separate through both CDC stages.
            (* ASYNC_REG = "TRUE" *) reg [1:0] gth_tx_up_100m_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] gth_rx_up_100m_r = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rx_blk_lock_100m_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] rx_pre_lock_100m_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] eth_data_err_100m_r  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] sfp0_loss_100m_r     = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] sfp1_loss_100m_r     = 2'b00;

            always @(posedge clk_100M) begin
                eth_pcs_lock_100m_r <= {eth_pcs_lock_100m_r[0], eth_core_status[0]};
                eth_rstdone_100m_r  <= {eth_rstdone_100m_r[0],  eth_resetdone};
                gth_tx_up_100m_r <= {gth_tx_up_100m_r[0], gth_tx_ready};
                gth_rx_up_100m_r <= {gth_rx_up_100m_r[0], gth_rx_ready};
                rx_blk_lock_100m_r  <= {rx_blk_lock_100m_r[0],  rx_block_locked};
                rx_pre_lock_100m_r  <= {rx_pre_lock_100m_r[0],  rx_preamble_locked};
                eth_data_err_100m_r <= {eth_data_err_100m_r[0], eth_data_error_flag};
                sfp0_loss_100m_r    <= {sfp0_loss_100m_r[0],    sfp_loss_in[0]};
                sfp1_loss_100m_r    <= {sfp1_loss_100m_r[0],    sfp_loss_in[1]};
            end

            wire eth_pcs_lock_100m = eth_pcs_lock_100m_r[1];
            wire eth_rstdone_100m  = eth_rstdone_100m_r[1];
            // [Rev S2.1] Combine levels only after independent synchronization.
            wire gth_link_up_100m = gth_tx_up_100m_r[1] & gth_rx_up_100m_r[1];
            wire rx_blk_lock_100m  = rx_blk_lock_100m_r[1];
            wire rx_pre_lock_100m  = rx_pre_lock_100m_r[1];
            wire eth_data_err_100m = eth_data_err_100m_r[1];
            wire fso_full_up_100m  = gth_link_up_100m & rx_blk_lock_100m & rx_pre_lock_100m;

            assign led_status_int = {
                rx_pre_lock_100m,
                rx_blk_lock_100m,
                eth_pcs_lock_100m,
                (clk_wiz_locked & qpll0_lock_100m_sync)
            };

            reg [1:0] nak_events_q;
            always @(posedge rx0_clk or negedge rst_n_rx0) begin
                if (!rst_n_rx0) nak_events_q <= 2'd0;
                else nak_events_q <= {peer_fb_ack_valid && !peer_fb_ack,
                                      arq_fb_ack_valid && !arq_fb_ack};
            end
            wire [11:0] vio_probe_in9;
            stage04_vio_telemetry u_measurement (
                .clk(clk_100M), .rst_n(master_rst_n_100m),
                .rx_clk(rx0_clk), .tx_clk(tx0_clk), .eth_clk(eth_datapath_clk),
                .rx_events({nak_events_q, telemetry_crc_events}),
                .tx_events(telemetry_launch_events), .eth_event(telemetry_clean_term),
                .optical_up(fso_full_up_100m && !sfp1_loss_100m_r[1]),
                .select_word(vio_probe_out6), .command_word(vio_probe_out7),
                .legacy_page(vio_arq_crc_snapshot_100m), .read_page(vio_probe_in9)
            );

            gt_vio_0 u_gt_vio_0 (
                .clk        (clk_100M),
                .probe_in0  (qpll0_lock_100m_sync),
                .probe_in1  (eth_pcs_lock_100m),
                .probe_in2  (fso_full_up_100m),
                .probe_in3  ({1'b0, qpll_sup_state}),
                .probe_in4  ({fso_gtpowergood, fso_rec_state}),
                .probe_in5  ({sfp1_loss_100m_r[1], sfp0_loss_100m_r[1], rx_pre_lock_100m, rx_blk_lock_100m}),
                .probe_in6  (qpll_owner_retry_cnt),
                .probe_in7  (eth_rstdone_100m),
                .probe_in8  (eth_data_err_100m),
                .probe_in9  (vio_probe_in9),
                .probe_out0 (vio_master_rst_raw),
                .probe_out1 (vio_eth_phy_rst_raw),
                .probe_out2 (vio_fso_tx_dp_rst_raw),
                .probe_out3 (vio_fso_rx_dp_rst_raw),
                .probe_out4 (vio_clr_telemetry_raw),
                .probe_out5 (vio_err_inj_en_reserved),
                .probe_out6 (vio_probe_out6),
                .probe_out7 (vio_probe_out7)
            );
        end
    endgenerate

endmodule
