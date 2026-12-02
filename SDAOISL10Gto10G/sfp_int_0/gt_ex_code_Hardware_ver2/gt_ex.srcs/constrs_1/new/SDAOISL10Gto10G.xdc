#==============================================================================
# Company      : WiComAI Lab, Kookmin University
# Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
# File Name    : SDAOISL10Gto10G.xdc
# Target Board : ALINX AXKU062 / XCKU060-FFVA1156-2-I
# Description  : Integrated Stage 2/3 candidate constraints for the 14 November
#                2026 RTL delivery. Physical pins, electrical settings, clock
#                definitions, permanent bus budgets, and ILA configuration are
#                retained from the reviewed Stage 1 candidate.
#
# Revision History:
#   Rev 3.4.1 (2026-11-14 KST): Corrected 30 extraneous '+' tokens in Stage 1.
#   Rev 4.0-B (2026-11-14 KST): Integrated RTL candidate; removed obsolete
#     Stage 1 quarantine rules, restored reviewed single-bit CDC budgets, and
#     added bounds for newly registered controls and local reset synchronizers.
#
#   Rev 4.1-C (2026-11-14 KST): Matched Candidate C registered status sources
#     and local reset guards. Retained all existing physical/clock/debug commands
#     and numeric delay/skew budgets. Added only dedicated reset CLR boundaries.
#
# Validation Status:
#   CANDIDATE_FOR_SYNTHESIS_RECONCILIATION. NOT TIMING OR HARDWARE SIGN-OFF.
#   Use only with the matching integrated Stage 2/3 RTL, SIM_MODE=0.
#   Run the post-synthesis collector before implementation. New register names
#   and synthesis merges cannot be certified from the previous routed DCP.
#   No asynchronous clock groups, functional same-clock false paths, or broad
#   module-level CDC waivers are added. Remaining CDC defects must stay visible.
#   clk_wiz_0 must retain CONFIG.PRIM_SOURCE=No_buffer.
#==============================================================================

# HISTORICAL REVISION RECORD (retained for traceability):
#   - Rev 1.0 (Initial) : Physical constraints and 3 stage-dedicated ILA cores.
#   - Rev 2.7 (2026-10-30 02:53 KST) : [Audit Fix N15 - Exact Differential Clock Pins]
#   - Rev 3.0 (2026-11-10 KST) : [Batch 1B.6 Single-PHY Duplex & Shared-QPLL0]
#   - Rev 3.1 (2026-11-10 KST) : [Vivado 2025.2 Elaboration Constraint Cleanup]
#   - Rev 3.2 (2026-11-13 KST) : [Stage 1 Candidate 1 - Clock/IO/CDC Discipline]
#     1. [Stage 1A] Paired with clk_wiz_0 CONFIG.PRIM_SOURCE = No_buffer to
#        retain top-level IBUFGDS sys_clk_inst as the sole input buffer and
#        clk_sys_200m (5.000 ns) as the single primary system clock with
#        traceable 0.050 ns (0.010 UI) input jitter (target: resolve TIMING-2/TIMING-4; requires candidate reports).
#     2. [Stage 1C] Added CFGBVS = VCCO and CONFIG_VOLTAGE = 3.3 per ACKU060
#        Rev 1.0 Sheet 2 & Sheet 6 (W7 -> VCCO_0_65 = +3.3V via R123=0R, R124=NC;
#        target: resolve DRC CFGBVS-1; physical board confirmation pending).
#     3. [Stage 1C] Updated sys_clk_p/n (AK17/AK16, Bank 45 HP +1.2V, external
#        R72=100R, AC-coupled 0.6V nominal bias) from DIFF_HSTL_I_18 to
#        DIFF_SSTL12; Rev 3.3 explicitly selects ODT=RTT_NONE (DIFF_TERM is N/A).
#     4. [Stage 1C] Split GPIO IOSTANDARDs strictly by schematic bank rail:
#        Bank 64 HR (+3.3V via R35=0R) & Bank 65 HR (+3.3V via R123=0R) set to
#        LVCMOS33; Bank 66 HP (+1.8V fixed on Sheet 7: E12, F12, L9) kept at
#        LVCMOS18. Added targeted asynchronous GPIO timing exceptions.
#     5. [Stage 1B] Removed global asynchronous clock groups (target: remove
#        the 24 overridden max_delay warnings while keeping functional MMCM
#        100/200 MHz inter-clock paths timed) and replaced with principled per-bus
#        set_max_delay -datapath_only, per-bus set_bus_skew, verified stage-1
#        1-bit synchronizer exceptions, and narrow STAGE2_PENDING quarantines.
#   - Rev 3.3 (2026-11-13 KST): [Stage 1 Candidate 2 - Audited Endpoint Scope]
#     1. Replace S2-Q1/Q2/Q3 broad false paths with explicit source-register
#        lists and audited destination-pin families; keep first-stage D bounded.
#     2. Restrict sfp_loss[0] to its five first-stage D endpoints evidenced in
#        impl_timing_summary.rpt; retain PCS coreclk/dclk/rxusrclk2 receivers.
#     3. Set ODT=RTT_NONE explicitly for the externally terminated DIFF_SSTL12
#        clock. DIFF_TERM is not applicable to this standard (UG571 Tables 1-44/77).
#     4. Replace S2-Q4 coordinator-wide source wildcards with the exact RTL
#        pipe_xfer_en operands; preserve all original delay/skew budgets and ILA.
#
#   - Rev 3.4 (2026-11-13 KST): [Stage 1 Candidate 3 - Routed Evidence Repair]
#     1. Resolve audited source/destination cells with replica-aware queries;
#        remove dependence on exact _rep__N / _replica_N names of an old build.
#     2. Include the synthesized pipe_xfer_en_reg_reg source on the explicitly
#        audited elastic-buffer destinations; keep first-stage D bounds intact.
#     3. Reconcile backend reset destinations with Rev 3.3 CDC evidence, including
#        replicas of local_bridge_rst_n. These remain STAGE2_PENDING RTL defects.
#     4. Include the missing TX-resetdone operand at the existing 6 ns first-D
#        bound and the sticky-QPLL operand only at dedicated async /CLR pins.
#     5. Remove two user max-delay rules overridden by GTH IP and the duplicate
#        PCS/PMA PRE exception. Vendor IP constraints are not edited.
#     6. Retain all other delay/skew budgets, clock/IO settings, and three ILAs.
#

# -----------------------------------------------------------------------------
# 1. BITSTREAM, SPIx8 FLASH & BANK 0 CONFIGURATION VOLTAGE PROPERTIES
#    Basis: ACKU060 Rev 1.0 Sheet 2 (W7 CFGBVS_0 -> VCCO_0_65), Sheet 6
#           (R123 = 0R to +3.3V, R124 = NC to +1.8V), Sheet 16 (Dual QSPI x8).
#    Hardware Check Note: Confirm R123/R35 population on lab SOM before flash.
# -----------------------------------------------------------------------------
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 8 [current_design]
set_property CONFIG_MODE SPIx8 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN PULLUP [current_design]

# -----------------------------------------------------------------------------
# 2. SYSTEM DIFFERENTIAL CLOCK (200.0 MHz Oscillator -> AK17 / AK16, Bank 45 HP)
#    Basis: ACKU060 Rev 1.0 Sheet 3 & Sheet 16 + DS892 Table 2/14 + UG571:
#      - Bank 45 VCCO = +1.2V; SiT9121AI-2B1-33E200.000000 AC-coupled via
#        C141/C143 (0.1 uF) to 1k/1k divider on +1.2V (Vbias = VCCO_45/2 = 0.6V).
#      - External differential termination R72 = 100R/1% is populated on-board;
#        internal ODT is explicitly RTT_NONE; DIFF_TERM is N/A for DIFF_SSTL12.
#      - DIFF_SSTL12 VICM = [0.450V .. 0.750V] @ 1.20V. The 143.7 mV
#        calculated common-mode margin assumes rail +/-5% and 1% dividers;
#        it is not a measured board margin or a complete signal-integrity result.
#      - clk_wiz_0 is set to PRIM_SOURCE = No_buffer; jitter 0.050 ns = 0.010 UI.
# -----------------------------------------------------------------------------
set_property PACKAGE_PIN AK17 [get_ports sys_clk_p]
set_property PACKAGE_PIN AK16 [get_ports sys_clk_n]
set_property IOSTANDARD DIFF_SSTL12 [get_ports {sys_clk_p sys_clk_n}]
set_property ODT RTT_NONE [get_ports {sys_clk_p sys_clk_n}]

create_clock -name clk_sys_200m -period 5.000 -waveform {0.000 2.500} [get_ports sys_clk_p]
set_input_jitter clk_sys_200m 0.050

# -----------------------------------------------------------------------------
# 3. DEDICATED GTH REFCLK (156.25 MHz -> T6/T5), SERIAL PINS & SHARED COMMON
#    - Dedicated MGT pins MUST NOT receive SelectIO IOSTANDARD properties.
#    - Primary clock on fso_refclk_p (6.400 ns) is created by EARLY-scoped
#      Eth_10G_PCS_PMA_RX_TX.xdc; do not redefine here.
# -----------------------------------------------------------------------------
set_property PACKAGE_PIN T6 [get_ports fso_refclk_p]
set_property PACKAGE_PIN T5 [get_ports fso_refclk_n]

# SFP1 Serial Pins (Bank 226, Channel 2 -> GTHE3_CHANNEL_X1Y10: 10GBASE-R PHY)
set_property PACKAGE_PIN T2 [get_ports {RXP_IN[0]}]
set_property PACKAGE_PIN T1 [get_ports {RXN_IN[0]}]
set_property PACKAGE_PIN U4 [get_ports {TXP_OUT[0]}]
set_property PACKAGE_PIN U3 [get_ports {TXN_OUT[0]}]

# SFP2 Serial Pins (Bank 226, Channel 1 -> GTHE3_CHANNEL_X1Y9: SDA OISL 64B/66B)
set_property PACKAGE_PIN V2 [get_ports {RXP_IN[1]}]
set_property PACKAGE_PIN V1 [get_ports {RXN_IN[1]}]
set_property PACKAGE_PIN W4 [get_ports {TXP_OUT[1]}]
set_property PACKAGE_PIN W3 [get_ports {TXN_OUT[1]}]

# Shared Quad X1Y2 Common Block (Owned by SFP1 Ethernet Core in SIM_MODE == 0)
set_property LOC GTHE3_COMMON_X1Y2 [get_cells {front_end_inst/gen_hw_eth_phy_rx.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_gt_common_block/Eth_10G_PCS_PMA_RX_TX_gt_common_wrapper_i/common_inst/gthe3_common_gen.GTHE3_COMMON_PRIM_INST}]

# -----------------------------------------------------------------------------
# 4. PHYSICAL GPIO PINS, SCHEMATIC-BASED BANK IOSTANDARDS & TARGETED GPIO TIMING
#    - Bank 64 HR (VCCO = +3.3V via R35=0R, Sheet 6): AN11, AM11, AP9, AN9, AK11
#    - Bank 65 HR (VCCO = +3.3V via R123=0R, Sheet 6): N27, H23
#    - Bank 66 HP (VCCO = +1.8V fixed, Sheet 7): E12, F12, L9
# -----------------------------------------------------------------------------
# SFP1 & SFP2 TX Disable (Active-High: 0 = Laser Enabled, Bank 64 HR +3.3V)
set_property PACKAGE_PIN AN11 [get_ports {tx_disable[0]}]
set_property PACKAGE_PIN AM11 [get_ports {tx_disable[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {tx_disable[0] tx_disable[1]}]

# SFP1 & SFP2 Optical Loss of Signal (High = LOS, Bank 64 HR +3.3V)
set_property PACKAGE_PIN AP9 [get_ports {sfp_loss[0]}]
set_property PACKAGE_PIN AN9 [get_ports {sfp_loss[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {sfp_loss[0] sfp_loss[1]}]

# Cooling Fan Control (Active-Low: 0 = Fan ON, Bank 64 HR +3.3V)
set_property PACKAGE_PIN AK11 [get_ports fan]
set_property IOSTANDARD LVCMOS33 [get_ports fan]

# System Reset Pushbutton (KEY2 / FPGA_RSETn, Active-Low, Bank 65 HR +3.3V)
set_property PACKAGE_PIN N27 [get_ports sys_rst_btn_n]
set_property IOSTANDARD LVCMOS33 [get_ports sys_rst_btn_n]

# User Status LEDs: LED[2:0] on Bank 66 HP (+1.8V), LED[3] on Bank 65 HR (+3.3V)
set_property PACKAGE_PIN E12 [get_ports {led_status[0]}]
set_property PACKAGE_PIN F12 [get_ports {led_status[1]}]
set_property PACKAGE_PIN L9  [get_ports {led_status[2]}]
set_property PACKAGE_PIN H23 [get_ports {led_status[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {led_status[0] led_status[1] led_status[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_status[3]}]

# Targeted Asynchronous Board-Level GPIO Timing Exceptions (NOT blanket GPIO):
#   - Mechanical pushbutton & asynchronous SFP+ LOS open-drain/LVTTL inputs feed
#     dedicated 2-FF synchronizers (and PCS signal_detect resync in SFP1 PHY).
#   - Visual human-eye LEDs and static/slow MSA SFP+ TX_DISABLE control have no
#     external synchronous capture clock.
set_false_path -from [get_ports sys_rst_btn_n] -to [get_pins {gen_hw_supervisor_and_vio.btn_rst_n_sync_r_reg[0]/D}]
set_false_path -from [get_ports {sfp_loss[1]}] -to [get_pins {gen_hw_supervisor_and_vio.sfp1_loss_100m_r_reg[0]/D}]
# Exact five first-stage D endpoints from baseline impl_timing_summary.rpt.
# OOC IP internals may appear only after linking; the post-synthesis audit
# records the full matched set. This remains an exact five-endpoint allow-list.
set_false_path -from [get_ports {sfp_loss[0]}] \
    -to [get_pins -hierarchical -regexp {^(front_end_inst/gen_hw_eth_phy_rx\.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_block_i/Eth_10G_PCS_PMA_RX_TX_local_clock_reset_block/signal_detect_coreclk_sync_i/sync1_r_reg\[0\]/D|front_end_inst/gen_hw_eth_phy_rx\.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_block_i/Eth_10G_PCS_PMA_RX_TX_local_clock_reset_block/signal_detect_dclk_sync_i/sync1_r_reg\[0\]/D|front_end_inst/gen_hw_eth_phy_rx\.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_block_i/signal_detect_coreclk_sync_i/sync1_r_reg\[0\]/D|front_end_inst/gen_hw_eth_phy_rx\.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_block_i/signal_detect_rxusrclk2_sync_i/sync1_r_reg\[0\]/D|gen_hw_supervisor_and_vio\.sfp0_loss_100m_r_reg\[0\]/D)$}]
set_false_path -to   [get_ports {led_status[0] led_status[1] led_status[2] led_status[3] tx_disable[0]}]

# =============================================================================
# 5. PRINCIPLED PER-CROSSING CDC CONSTRAINTS (REPLACES GLOBAL CLOCK GROUPS)
#    Note: clk_out1_clk_wiz_0 (100 MHz) <-> clk_out2_clk_wiz_0 (200 MHz) share
#          the same MMCM: functional inter-clock paths remain TIMED.
#          Dedicated asynchronous reset-synchronizer pins are listed in C6.
# =============================================================================

# -----------------------------------------------------------------------------
# 5A. CUSTOM GRAY-CODED POINTER BUSES (PERMANENT: MAX_DELAY + PER-BUS SKEW)
#     Baseline reference: 8 buses, 94 source FFs and 94 first-stage FFs.
#     Candidate RTL removes functional-clear muxes from G1/G2/G3 synchronizers.
#     Counts, direct connectivity, ASYNC_REG, and fanout require fresh synthesis.
# -----------------------------------------------------------------------------
# [G1] CDC 1 Completed Header Frame Gray Counter: tx0_clk (3.103 ns) -> clk_logic (5.000 ns)
#      16 bits; normal-operation updates at most once per 16 tx0_clk cycles (49.65 ns).
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_1/hdr_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_1/hdr_gray_s1_reg[*]/D}] 4.000
set_bus_skew \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_1/hdr_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/u_cdc_tx_1/hdr_gray_s1_reg[*]}] 2.400

# [G2] CDC 1 Completed Payload Frame Gray Counter: tx0_clk (3.103 ns) -> clk_logic (5.000 ns)
#      16 bits; normal-operation updates at most once per 478 tx0_clk cycles (1483.25 ns).
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_1/pld_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_1/pld_gray_s1_reg[*]/D}] 4.000
set_bus_skew \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_1/pld_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/u_cdc_tx_1/pld_gray_s1_reg[*]}] 2.400

# [G3] CDC 2 128-Bit FIFO Write Beat Gray Counter: clk_logic (5.000 ns) -> tx0_clk (3.103 ns)
#      32 bits; single-step (+1) per accepted 200 MHz FIFO write (min 5.000 ns).
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/wr_fifo_beats_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/wr_fifo_beats_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/wr_fifo_beats_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/u_cdc_tx_2/wr_fifo_beats_gray_s1_reg[*]}] 2.400

# [G4] Backend Egress Clean /T/ Completion Gray Counter: eth_clk (3.200 ns) -> rx0_clk (3.103 ns)
#      6 bits; single-step (+1) per completed Ethernet packet (>= 64.0 ns).
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.eg_clean_term_gray_r_reg[*]}] \
    -to   [get_pins  {sda_decoder_inst/u_ethernet_frame_reassembly/gen_hw_ledger_and_epoch_replay.term_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {back_end_inst/stream_cdc.eg_clean_term_gray_r_reg[*]}] \
    -to   [get_cells {sda_decoder_inst/u_ethernet_frame_reassembly/gen_hw_ledger_and_epoch_replay.term_gray_s1_reg[*]}] 2.400

# [G5..G8] SDA Encoder 32-Slot ARQ & Peer Feedback FIFO Write/Read Gray Pointers
#          6 bits each; rx0_clk (3.103 ns) <-> tx0_clk (3.103 ns); +1 max per cycle.
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_arq_wr_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/arq_wr_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {sda_encoder_inst/src_arq_wr_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/arq_wr_gray_s1_reg[*]}] 2.400

set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_peer_wr_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/peer_wr_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {sda_encoder_inst/src_peer_wr_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/peer_wr_gray_s1_reg[*]}] 2.400

set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/dst_arq_rd_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/src_arq_rd_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {sda_encoder_inst/dst_arq_rd_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/src_arq_rd_gray_s1_reg[*]}] 2.400

set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/dst_peer_rd_gray_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/src_peer_rd_gray_s1_reg[*]/D}] 3.100
set_bus_skew \
    -from [get_cells {sda_encoder_inst/dst_peer_rd_gray_reg[*]}] \
    -to   [get_cells {sda_encoder_inst/src_peer_rd_gray_s1_reg[*]}] 2.400

# -----------------------------------------------------------------------------
# 5B. COHERENT REQ/ACK SNAPSHOTS & POINTER-QUALIFIED SLOT MEMORY READS (PERMANENT)
#     During normal protocol operation, data buses are held in the source until
#     a 2-FF synchronized request/Gray-pointer proves stability in dst domain.
# -----------------------------------------------------------------------------
# [S1] CDC 2 Req/Ack Word-Count & Flushed Hold Snapshot: clk_logic -> tx0_clk
#      30 active word bits + 1 flush bit; held constant across snap_req_s1/s2
#      (minimum capture window >= 2 * 3.103 ns = 6.206 ns -> 4.500 ns max_delay).
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/snap_gth_words_hold_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/total_words_written_sync1_reg[*]/D}] 4.500
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/snap_flushed_hold_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/writer_flushed_sync2_reg/D}] 4.500

# [S2] Egress Freeze Epoch Final Binary Snapshot: eth_clk -> rx0_clk
#      6 bits; frozen after 3 quiet cycles and captured only after 2-FF
#      freeze_done_s_r[1] asserts (min window >= 6.206 ns -> 4.500 ns max_delay).
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.eg_epoch_final_bin_r_reg[*]}] \
    -to   [get_pins  {sda_decoder_inst/u_ethernet_frame_reassembly/gen_hw_ledger_and_epoch_replay.latched_final_bin_reg[*]/D}] 4.500

# [S3] VIO Supervisor Telemetry Snapshot: rx0_clk (3.103 ns) -> clk_100M (10.000 ns)
#      12 bits; held constant across 2-FF dst_snap_req_sync_r[1:0] in clk_100M
#      (minimum capture window >= 2 * 10.000 ns = 20.000 ns -> 8.000 ns max_delay).
set_max_delay -datapath_only \
    -from [get_cells {gen_hw_supervisor_and_vio.src_snap_hold_reg_reg[*]}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.vio_arq_crc_snapshot_100m_reg[*]/D}] 8.000

# [S4] SDA Encoder 32-Slot ARQ & Peer Feedback Distributed FF Array Reads: rx0_clk -> tx0_clk
#      512+512 RXFN FFs & 32+32 ACK FFs -> 16+16+1+1 coherent capture FFs; slot
#      is written before/with src_*_wr_gray and read only after 2-FF *_wr_gray_s2
#      (minimum capture window >= 6.206 ns -> 5.000 ns max_delay through MUXF7).
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_arq_rxfn_q_reg[*][*]}] \
    -to   [get_pins  {sda_encoder_inst/arq_rxfn_coherent_reg[*]/D}] 5.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_peer_rxfn_q_reg[*][*]}] \
    -to   [get_pins  {sda_encoder_inst/peer_rxfn_coherent_reg[*]/D}] 5.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_arq_ack_q_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/arq_ack_coherent_reg/D}] 5.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_peer_ack_q_reg[*]}] \
    -to   [get_pins  {sda_encoder_inst/peer_ack_coherent_reg/D}] 5.000

# =============================================================================
# PART 2: SINGLE-BIT CDC, DEDICATED RESET SYNCHRONIZERS, AND ILA CORES
# (Single complete file; no manual concatenation is required.)
# =============================================================================

# -----------------------------------------------------------------------------
# 5C. 1-BIT SYNCHRONIZERS, STATUS CDC & DEDICATED RESET SYNCHRONIZERS
#     - Bounded status paths target stage-1 /D inputs (or async assertion
#       pins /CLR, /PRE of dedicated 2-FF reset synchronizer chains).
#     - Stage-1 -> Stage-2 paths inside the destination clock domain remain TIMED.
# -----------------------------------------------------------------------------
# [C1] Top-Level Supervisor, VIO Handshake Toggles & Transceiver Status -> 100 MHz / GTH
set_max_delay -datapath_only \
    -from [get_cells {gen_hw_supervisor_and_vio.dst_snap_ack_tog_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.src_snap_ack_sync_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {gen_hw_supervisor_and_vio.src_snap_req_tog_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.dst_snap_req_sync_r_reg[0]/D}] 6.000
# Candidate C: source-register the PCS/PMA reset-done telemetry in coreclk_out.
# The existing first-stage 100 MHz bound remains 6.000 ns.
set_max_delay -datapath_only \
    -from [get_cells {front_end_inst/gen_hw_eth_phy_rx.eth_resetdone_core_r_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.eth_rstdone_100m_r_reg[0]/D}] 6.000
set_max_delay -datapath_only \
    -from [get_cells {front_end_inst/gen_hw_eth_phy_rx.physical_mac_rx_tx_inst/inst/ten_gig_eth_pcs_pma_block_i/Eth_10G_PCS_PMA_RX_TX_core/ten_gig_eth_pcs_pma_inst/G_IS_BASER.ten_gig_eth_pcs_pma_inst/BASER32.ten_gig_eth_pcs_pma_inst/rxusrclk2_coreclk_resyncs_i/resynch[0].synch_inst/q_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.eth_pcs_lock_100m_r_reg[0]/D}] 6.000
set_max_delay -datapath_only \
    -from [get_cells {u_gth64b66b_rx/rx_block_locked_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.rx_blk_lock_100m_r_reg[0]/D}] 6.000

# [C2] FSO GTH Wrapper Reset-Done Status <-> 100 MHz Helper/Supervisor
# Userclk-active inputs to the GTH reset controller remain owned by IP XDC.
# Removed duplicate max_delay rules: Rev 3.3 exceptions 109/110 were totally
# overridden by vendor FP 8. The vendor constraint itself is not altered.
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/u_gth_fso_64b66b/inst/gen_gtwizard_gthe3_top.gth_fso_64b66b_gtwizard_gthe3_inst/gen_gtwizard_gthe3.gen_reset_controller_internal.gen_single_instance.gtwiz_reset_inst/reset_synchronizer_rx_done_inst/rst_in_out_reg}] \
    -to   [get_pins  {u_fso_gth_core/gen_hw_shared_qpll.rx_done_sync_r_reg[0]/D}] 6.000
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/u_gth_fso_64b66b/inst/gen_gtwizard_gthe3_top.gth_fso_64b66b_gtwizard_gthe3_inst/gen_gtwizard_gthe3.gen_reset_controller_internal.gen_single_instance.gtwiz_reset_inst/reset_synchronizer_tx_done_inst/rst_in_out_reg}] \
    -to   [get_pins  {u_fso_gth_core/gen_hw_shared_qpll.tx_done_sync_r_reg[0]/D}] 6.000

# [C3] SDA Encoder Feedback FIFO Readiness & TX Coordinator / CDC 1 / CDC 2 Handshakes
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/src_local_ready_reg}] \
    -to   [get_pins  {sda_encoder_inst/dst_sees_src_ready_s1_reg/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/dst_local_ready_reg}] \
    -to   [get_pins  {sda_encoder_inst/src_sees_dst_ready_s1_reg/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/gen_hw_tx_coord_fsm.quiesce_req_logic_reg}] \
    -to   [get_pins  {sda_encoder_inst/gen_hw_tx_coord_fsm.quiesce_req_gth_s_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/gen_hw_tx_coord_fsm.tx_open_cmd_logic_reg}] \
    -to   [get_pins  {sda_encoder_inst/gen_hw_tx_coord_fsm.tx_open_gth_s_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/gen_hw_tx_coord_fsm.flush_req_reg_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_1/gen_hw_cdc1_flush_ctrl.flush_req_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/gen_hw_tx_coord_fsm.framer_quiesced_lvl_reg}] \
    -to   [get_pins  {sda_encoder_inst/gen_hw_tx_coord_fsm.framer_quiesced_s_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_1/gen_hw_cdc1_flush_ctrl.wr_flush_done_lvl_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_1/gen_hw_cdc1_flush_ctrl.wr_done_sync_r_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.rd_clr_done_lvl_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.rd_done_logic_r_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/snap_req_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/snap_req_s1_reg/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/snap_ack_gth_reg}] \
    -to   [get_pins  {sda_encoder_inst/u_cdc_tx_2/snap_ack_s1_reg/D}] 4.000

# [C4] SDA Decoder RX Coordinator & CDC 3 / CDC 4 4-Phase Flush Handshakes
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/gen_hw_rx_coord_fsm.flush_req_reg_reg}] \
    -to   [get_pins  {sda_decoder_inst/u_cdc_rx_3/gen_hw_cdc3_flush_ctrl.flush_req_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/gen_hw_rx_coord_fsm.abort_req_logic_reg}] \
    -to   [get_pins  {sda_decoder_inst/gen_hw_rx_coord_fsm.abort_req_gth_s_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {u_gth64b66b_rx/rx_block_locked_reg}] \
    -to   [get_pins  {sda_decoder_inst/gen_hw_rx_coord_fsm.blk_lock_s_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/gen_hw_rx_coord_fsm.abort_active_gth_reg}] \
    -to   [get_pins  {sda_decoder_inst/gen_hw_rx_coord_fsm.abort_ack_s_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/u_cdc_rx_3/gen_hw_cdc3_flush_ctrl.wr_flush_done_lvl_reg}] \
    -to   [get_pins  {sda_decoder_inst/u_cdc_rx_3/gen_hw_cdc3_flush_ctrl.wr_done_sync_r_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.rd_clr_done_lvl_reg}] \
    -to   [get_pins  {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.rd_done_logic_r_reg[0]/D}] 4.000

# [C5] Backend Egress Epoch Health, Freeze & Transport Reset Handshakes (eth_clk <-> rx0_clk)
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.fault_latched_m_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.m_fault_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.fmt_rst_active_m_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.fmt_rst_act_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.freeze_done_m_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.freeze_done_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.eg_epoch_healthy_m_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.m_healthy_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.m_trst_ready_lvl_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.m_trst_rdy_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.m_clk_alive_lvl_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.m_alive_s_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.bridge/gen_handshake_s_fire_mode.s_local_rst_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.bridge/gen_handshake_s_fire_mode.m_src_rst_sync_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/u_ethernet_frame_reassembly/gen_hw_ledger_and_epoch_replay.freeze_req_r_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.freeze_req_m_s_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.fmt_rst_req_s_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.fmt_rst_req_m_s_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {back_end_inst/stream_cdc.fmt_release_cmd_reg}] \
    -to   [get_pins  {back_end_inst/stream_cdc.fmt_rel_cmd_m_s_reg[0]/D}] 3.100

# [C6] Dedicated 2-FF Reset Synchronizer Async Assertion Pins ONLY (Section 7.6)
# The QPLL helper rule includes the reviewed sticky/quiesce operands and the
# Candidate C reset-done operand of tx/rx_ready_gate_async_n. Only /CLR is excepted;
# stage-1 Q -> stage-2 D and the stage-2 functional fanout stay timed.
#      Local-domain functional paths stay TIMED. Foreign-domain reset fanout
#      remains subject to report_cdc; the previous S2-Q2/Q3 waivers are removed.
set_false_path \
    -from [get_cells {gen_hw_supervisor_and_vio.master_rst_n_100m_reg}] \
    -to   [get_pins  {gen_hw_supervisor_and_vio.logic_rst_n_sync_r_reg[*]/CLR gen_hw_supervisor_and_vio.tx0_rst_n_sync_r_reg[*]/CLR gen_hw_supervisor_and_vio.rx0_rst_n_sync_r_reg[*]/CLR}]
set_false_path \
    -from [get_cells -hierarchical -regexp -include_replicated_objects -filter {IS_SEQUENTIAL == 1} {^(u_fso_gth_core/gen_hw_shared_qpll\.fso_rx_quiesce_reg|u_fso_gth_core/gen_hw_shared_qpll\.qpll0_ok_sticky_100m_reg|u_fso_gth_core/u_gth_fso_64b66b/inst/gen_gtwizard_gthe3_top\.gth_fso_64b66b_gtwizard_gthe3_inst/gen_gtwizard_gthe3\.gen_reset_controller_internal\.gen_single_instance\.gtwiz_reset_inst/reset_synchronizer_rx_done_inst/rst_in_out_reg)(_rep(__[0-9]+)?|_replica(_[0-9]+)?)*$}] \
    -to   [get_pins  {u_fso_gth_core/gen_hw_shared_qpll.rx_qplllock_usr_sync_reg[*]/CLR}]
set_false_path \
    -from [get_cells -hierarchical -regexp -include_replicated_objects -filter {IS_SEQUENTIAL == 1} {^(u_fso_gth_core/gen_hw_shared_qpll\.fso_tx_quiesce_reg|u_fso_gth_core/gen_hw_shared_qpll\.qpll0_ok_sticky_100m_reg|u_fso_gth_core/u_gth_fso_64b66b/inst/gen_gtwizard_gthe3_top\.gth_fso_64b66b_gtwizard_gthe3_inst/gen_gtwizard_gthe3\.gen_reset_controller_internal\.gen_single_instance\.gtwiz_reset_inst/reset_synchronizer_tx_done_inst/rst_in_out_reg)(_rep(__[0-9]+)?|_replica(_[0-9]+)?)*$}] \
    -to   [get_pins  {u_fso_gth_core/gen_hw_shared_qpll.tx_qplllock_usr_sync_reg[*]/CLR}]
# PCS/PMA reset synchronizer PRE pins are owned by the scoped IP XDC.
# Removed duplicate top-level eth_phy_rst_out rule (Rev 3.3 FP 142).

# -----------------------------------------------------------------------------
# 5D. INTEGRATED CANDIDATE CONTROLS (NO STAGE2_PENDING QUARANTINE)
# New source-registered controls terminate at first-stage D pins only.
# The limits below retain the Stage 1 domain budgets: 3.100 ns into GTH,
# 4.000 ns into 200 MHz logic, and 6.000 ns into the 100 MHz supervisor.
# These are implementation constraints, not a substitute for CDC correctness.
# -----------------------------------------------------------------------------
# Separate GTH TX status synchronization before the 100 MHz AND.
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/gen_hw_shared_qpll.tx_qplllock_usr_sync_reg[1]}] \
    -to [get_pins {gen_hw_supervisor_and_vio.gth_tx_up_100m_r_reg[0]/D}] 6.000
# Separate GTH RX status synchronization before the 100 MHz AND.
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/gen_hw_shared_qpll.rx_qplllock_usr_sync_reg[1]}] \
    -to [get_pins {gen_hw_supervisor_and_vio.gth_rx_up_100m_r_reg[0]/D}] 6.000
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/gen_hw_shared_qpll.tx_qplllock_usr_sync_reg[1]}] \
    -to [get_pins {sda_encoder_inst/gen_hw_tx_coord_fsm.gth_tx_rdy_logic_s_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_cells {u_fso_gth_core/gen_hw_shared_qpll.rx_qplllock_usr_sync_reg[1]}] \
    -to [get_pins {sda_decoder_inst/gen_hw_rx_coord_fsm.gth_rx_rdy_s_reg[0]/D}] 4.000
# Candidate C adds source registers for CDC2 rd_busy_gth_r, CDC3 wr_busy_gth_r,
# and decoder abort/drain telemetry. Existing first-stage budgets are unchanged.
# Retain bounded timing to named first-stage D pins; no false path is used.
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {u_fso_gth_core/u_bufg_gt_rx/O}]] \
    -to [get_pins {sda_decoder_inst/gen_hw_rx_coord_fsm.hdr_abt_busy_s_reg[0]/D sda_decoder_inst/gen_hw_rx_coord_fsm.pld_drn_busy_s_reg[0]/D sda_decoder_inst/u_cdc_rx_3/gen_hw_cdc3_flush_ctrl.wr_busy_sync_r_reg[0]/D sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.rd_busy_logic_r_reg[0]/D}] 4.000
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {u_fso_gth_core/u_bufg_gt_tx/O}]] \
    -to [get_pins {sda_encoder_inst/u_cdc_tx_1/gen_hw_cdc1_flush_ctrl.wr_busy_sync_r_reg[0]/D sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.rd_busy_logic_r_reg[0]/D}] 4.000
# Source-register aliases may merge; constrain only named first-stage sinks.
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {clk_wiz_0_inst/clk_out2}]] \
    -to [get_pins {sda_encoder_inst/u_cdc_tx_1/gen_hw_cdc1_flush_ctrl.xfer_en_gth_r_reg[0]/D sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.xfer_en_gth_r_reg[0]/D}] 3.100
# Source-register aliases may merge; constrain only named first-stage sinks.
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {clk_wiz_0_inst/clk_out2}]] \
    -to [get_pins {sda_decoder_inst/u_cdc_rx_3/gen_hw_cdc3_flush_ctrl.xfer_en_gth_r_reg[0]/D sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.xfer_en_gth_r_reg[0]/D}] 3.100
# TX elastic clocks are tied to tx0_clk. Synthesis may merge its two equal
# first-stage chains; the collector records both requested and actual objects.
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {clk_wiz_0_inst/clk_out2}]] \
    -to [get_pins -hierarchical -regexp {^u_gth64b66b_tx/gen_hw_elast_ready\.pipe_rdy_(wr|rd)_s_reg\[0\]/D$}] 3.100
set_max_delay -datapath_only \
    -from [get_clocks -of_objects [get_pins {clk_wiz_0_inst/clk_out2}]] \
    -to [get_pins {u_gth64b66b_rx/gen_hw_byte_conserving_capture.pipe_rdy_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.rd_clr_req_lvl_reg}] \
    -to [get_pins {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.rd_clr_req_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.srst_released_lvl_reg}] \
    -to [get_pins {sda_encoder_inst/u_cdc_tx_2/gen_hw_cdc2_flush_ctrl.srst_rel_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.rd_clr_req_lvl_reg}] \
    -to [get_pins {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.rd_clr_req_gth_r_reg[0]/D}] 3.100
set_max_delay -datapath_only \
    -from [get_cells {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.srst_released_lvl_reg}] \
    -to [get_pins {sda_decoder_inst/u_cdc_rx_4/gen_hw_cdc4_flush_ctrl.srst_rel_gth_r_reg[0]/D}] 3.100
# Held ingress reset-pending level enters a dedicated TX-domain 2-FF chain.
set_max_delay -datapath_only \
    -from [get_cells {front_end_inst/stream_cdc.bridge/s_reset_pending_reg}] \
    -to [get_pins {front_end_inst/stream_cdc.bridge/fifo_reset_m_reg[0]/D}] 3.100

# -----------------------------------------------------------------------------
# 5E. LOCAL RESET RELEASE BOUNDARIES
# Exception scope is restricted to asynchronous assertion pins of explicitly
# named two-stage release synchronizers. Functional D/CE/RAM controls are not
# waived. Same-domain stage-1 Q -> stage-2 D paths remain normally timed.
# Exact names and synthesis merging must be reconciled by the collector.
# -----------------------------------------------------------------------------
set_false_path -to [get_pins {sda_encoder_inst/feedback_reset_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_encoder_inst/feedback_dst_reset_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_decoder_inst/gth_session_rst_n_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_encoder_inst/u_cdc_tx_1/clk_gth_session_rst_n_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_encoder_inst/u_cdc_tx_2/clk_gth_session_rst_n_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_decoder_inst/u_cdc_rx_3/clk_gth_session_rst_n_sync_reg[*]/CLR}]
set_false_path -to [get_pins {sda_decoder_inst/u_cdc_rx_4/clk_gth_session_rst_n_sync_reg[*]/CLR}]
set_false_path -to [get_pins {back_end_inst/stream_cdc.s_clk_rst_sync_r_reg[*]/CLR}]
set_false_path -to [get_pins {back_end_inst/stream_cdc.m_sess_rst_sync_r_reg[*]/CLR}]
set_false_path -to [get_pins {front_end_inst/native_clock.eth_dp_rst_sync_r_reg[*]/CLR}]
set_false_path -to [get_pins {front_end_inst/stream_cdc.m_clk_rst_sync_r_reg[*]/CLR}]
set_false_path -to [get_pins {front_end_inst/stream_cdc.bridge/reset_sync_reg[*]/CLR}]
set_false_path -to [get_pins {front_end_inst/stream_cdc.bridge/m_reset_release_reg[*]/CLR}]
set_false_path -to [get_pins {back_end_inst/stream_cdc.bridge/s_domain_release_reg[*]/CLR}]
set_false_path -to [get_pins {back_end_inst/stream_cdc.bridge/m_domain_release_reg[*]/CLR}]

# Candidate C: qualify backend sticky-guard release in each local clock domain.
# Functional sticky PRE/D/CE pins remain timed; only dedicated chain CLR is excepted.
set_false_path -to [get_pins {back_end_inst/stream_cdc.dp_guard_release_s_reg[*]/CLR}]
set_false_path -to [get_pins {back_end_inst/stream_cdc.dp_guard_release_m_reg[*]/CLR}]

# Stage 04 measurement crossings. Only the first stage of each single-bit
# synchronizer receives a datapath-only constraint. Normal timing still applies
# from the first synchronizer stage to the second and to all functional logic.
set_max_delay -datapath_only \
    -from [get_cells -hierarchical -regexp {.*u_measurement/(request_q_reg|u_(rx|tx|eth)/overflow_q_reg)}] \
    -to [get_pins -hierarchical -regexp {.*u_measurement/u_(rx|tx|eth)/(request_sync|overflow_sync)_reg\[0\]/D}] 3.100
# The source reset is asynchronously asserted and released by the two local
# synchronizer stages. Their Q-to-D and local release fanout remain timed.
set_false_path -to [get_pins -hierarchical -regexp {.*u_measurement/u_(rx|tx|eth)/reset_sync_reg\[[01]\]/CLR}]

# Remaining reset fanout, combined assertion qualifiers and functional permission
# fanout stay visible in report_cdc. No CDC-11 waiver is installed by this file.

# =============================================================================
# 6. STAGE-BASED INTEGRATED LOGIC ANALYZER (ILA) CONFIGURATION
# =============================================================================

# -----------------------------------------------------------------------------
# ILA 1 (u_ila_0): TX STAGE MONITOR (Inside u_gth64b66b_tx, Clock: tx0_clk)
# -----------------------------------------------------------------------------
create_debug_core u_ila_0 ila
set_property ALL_PROBE_SAME_MU true [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU_CNT 1 [get_debug_cores u_ila_0]
set_property C_ADV_TRIGGER false [get_debug_cores u_ila_0]
set_property C_DATA_DEPTH 4096 [get_debug_cores u_ila_0]
set_property C_EN_STRG_QUAL false [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 0 [get_debug_cores u_ila_0]
set_property C_TRIGIN_EN false [get_debug_cores u_ila_0]
set_property C_TRIGOUT_EN false [get_debug_cores u_ila_0]

set_property port_width 1 [get_debug_ports u_ila_0/clk]
connect_debug_port u_ila_0/clk [get_nets [list tx0_clk]]

set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_0/probe0]
set_property port_width 33 [get_debug_ports u_ila_0/probe0]
connect_debug_port u_ila_0/probe0 [get_nets [list u_gth64b66b_tx/dbg_tx_fso_valid \
    {u_gth64b66b_tx/dbg_tx_fso_data[0]}  {u_gth64b66b_tx/dbg_tx_fso_data[1]}  {u_gth64b66b_tx/dbg_tx_fso_data[2]}  {u_gth64b66b_tx/dbg_tx_fso_data[3]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[4]}  {u_gth64b66b_tx/dbg_tx_fso_data[5]}  {u_gth64b66b_tx/dbg_tx_fso_data[6]}  {u_gth64b66b_tx/dbg_tx_fso_data[7]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[8]}  {u_gth64b66b_tx/dbg_tx_fso_data[9]}  {u_gth64b66b_tx/dbg_tx_fso_data[10]} {u_gth64b66b_tx/dbg_tx_fso_data[11]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[12]} {u_gth64b66b_tx/dbg_tx_fso_data[13]} {u_gth64b66b_tx/dbg_tx_fso_data[14]} {u_gth64b66b_tx/dbg_tx_fso_data[15]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[16]} {u_gth64b66b_tx/dbg_tx_fso_data[17]} {u_gth64b66b_tx/dbg_tx_fso_data[18]} {u_gth64b66b_tx/dbg_tx_fso_data[19]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[20]} {u_gth64b66b_tx/dbg_tx_fso_data[21]} {u_gth64b66b_tx/dbg_tx_fso_data[22]} {u_gth64b66b_tx/dbg_tx_fso_data[23]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[24]} {u_gth64b66b_tx/dbg_tx_fso_data[25]} {u_gth64b66b_tx/dbg_tx_fso_data[26]} {u_gth64b66b_tx/dbg_tx_fso_data[27]} \
    {u_gth64b66b_tx/dbg_tx_fso_data[28]} {u_gth64b66b_tx/dbg_tx_fso_data[29]} {u_gth64b66b_tx/dbg_tx_fso_data[30]} {u_gth64b66b_tx/dbg_tx_fso_data[31]}]]

create_debug_port u_ila_0 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_0/probe1]
set_property port_width 16 [get_debug_ports u_ila_0/probe1]
connect_debug_port u_ila_0/probe1 [get_nets [list \
    {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[0]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[1]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[2]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[3]} \
    {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[4]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[5]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[6]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[7]} \
    {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[8]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[9]}  {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[10]} {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[11]} \
    {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[12]} {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[13]} {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[14]} {u_gth64b66b_tx/dbg_tx_fso_byte_cnt[15]}]]

create_debug_port u_ila_0 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_0/probe2]
set_property port_width 16 [get_debug_ports u_ila_0/probe2]
connect_debug_port u_ila_0/probe2 [get_nets [list \
    {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[0]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[1]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[2]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[3]} \
    {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[4]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[5]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[6]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[7]} \
    {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[8]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[9]}  {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[10]} {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[11]} \
    {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[12]} {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[13]} {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[14]} {u_gth64b66b_tx/dbg_tx_fso_frame_cnt[15]}]]

# -----------------------------------------------------------------------------
# ILA 2 (u_ila_1): GTH OPTICAL LINK MONITOR (Inside u_gth64b66b_rx, Clock: rx0_clk)
# -----------------------------------------------------------------------------
create_debug_core u_ila_1 ila
set_property ALL_PROBE_SAME_MU true [get_debug_cores u_ila_1]
set_property ALL_PROBE_SAME_MU_CNT 1 [get_debug_cores u_ila_1]
set_property C_ADV_TRIGGER false [get_debug_cores u_ila_1]
set_property C_DATA_DEPTH 4096 [get_debug_cores u_ila_1]
set_property C_EN_STRG_QUAL false [get_debug_cores u_ila_1]
set_property C_INPUT_PIPE_STAGES 0 [get_debug_cores u_ila_1]
set_property C_TRIGIN_EN false [get_debug_cores u_ila_1]
set_property C_TRIGOUT_EN false [get_debug_cores u_ila_1]

set_property port_width 1 [get_debug_ports u_ila_1/clk]
connect_debug_port u_ila_1/clk [get_nets [list rx0_clk]]

set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_1/probe0]
set_property port_width 2 [get_debug_ports u_ila_1/probe0]
connect_debug_port u_ila_1/probe0 [get_nets [list \
    u_gth64b66b_rx/dbg_gth_rx_ready u_gth64b66b_rx/dbg_rx_block_locked]]

create_debug_port u_ila_1 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_1/probe1]
set_property port_width 33 [get_debug_ports u_ila_1/probe1]
connect_debug_port u_ila_1/probe1 [get_nets [list u_gth64b66b_rx/dbg_gth_rx_valid \
    {u_gth64b66b_rx/dbg_gth_rx_data[0]}  {u_gth64b66b_rx/dbg_gth_rx_data[1]}  {u_gth64b66b_rx/dbg_gth_rx_data[2]}  {u_gth64b66b_rx/dbg_gth_rx_data[3]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[4]}  {u_gth64b66b_rx/dbg_gth_rx_data[5]}  {u_gth64b66b_rx/dbg_gth_rx_data[6]}  {u_gth64b66b_rx/dbg_gth_rx_data[7]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[8]}  {u_gth64b66b_rx/dbg_gth_rx_data[9]}  {u_gth64b66b_rx/dbg_gth_rx_data[10]} {u_gth64b66b_rx/dbg_gth_rx_data[11]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[12]} {u_gth64b66b_rx/dbg_gth_rx_data[13]} {u_gth64b66b_rx/dbg_gth_rx_data[14]} {u_gth64b66b_rx/dbg_gth_rx_data[15]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[16]} {u_gth64b66b_rx/dbg_gth_rx_data[17]} {u_gth64b66b_rx/dbg_gth_rx_data[18]} {u_gth64b66b_rx/dbg_gth_rx_data[19]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[20]} {u_gth64b66b_rx/dbg_gth_rx_data[21]} {u_gth64b66b_rx/dbg_gth_rx_data[22]} {u_gth64b66b_rx/dbg_gth_rx_data[23]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[24]} {u_gth64b66b_rx/dbg_gth_rx_data[25]} {u_gth64b66b_rx/dbg_gth_rx_data[26]} {u_gth64b66b_rx/dbg_gth_rx_data[27]} \
    {u_gth64b66b_rx/dbg_gth_rx_data[28]} {u_gth64b66b_rx/dbg_gth_rx_data[29]} {u_gth64b66b_rx/dbg_gth_rx_data[30]} {u_gth64b66b_rx/dbg_gth_rx_data[31]}]]

create_debug_port u_ila_1 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_1/probe2]
set_property port_width 16 [get_debug_ports u_ila_1/probe2]
connect_debug_port u_ila_1/probe2 [get_nets [list \
    {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[0]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[1]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[2]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[3]} \
    {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[4]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[5]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[6]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[7]} \
    {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[8]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[9]}  {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[10]} {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[11]} \
    {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[12]} {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[13]} {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[14]} {u_gth64b66b_rx/dbg_gth_rx_byte_cnt[15]}]]

create_debug_port u_ila_1 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_1/probe3]
set_property port_width 16 [get_debug_ports u_ila_1/probe3]
connect_debug_port u_ila_1/probe3 [get_nets [list \
    {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[0]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[1]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[2]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[3]} \
    {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[4]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[5]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[6]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[7]} \
    {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[8]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[9]}  {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[10]} {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[11]} \
    {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[12]} {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[13]} {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[14]} {u_gth64b66b_rx/dbg_gth_rx_frame_cnt[15]}]]

# -----------------------------------------------------------------------------
# ILA 3 (u_ila_2): SFP1 EGRESS MONITOR (Inside back_end_inst, Clock: eth_datapath_clk)
# -----------------------------------------------------------------------------
create_debug_core u_ila_2 ila
set_property ALL_PROBE_SAME_MU true [get_debug_cores u_ila_2]
set_property ALL_PROBE_SAME_MU_CNT 1 [get_debug_cores u_ila_2]
set_property C_ADV_TRIGGER false [get_debug_cores u_ila_2]
set_property C_DATA_DEPTH 4096 [get_debug_cores u_ila_2]
set_property C_EN_STRG_QUAL false [get_debug_cores u_ila_2]
set_property C_INPUT_PIPE_STAGES 0 [get_debug_cores u_ila_2]
set_property C_TRIGIN_EN false [get_debug_cores u_ila_2]
set_property C_TRIGOUT_EN false [get_debug_cores u_ila_2]

set_property port_width 1 [get_debug_ports u_ila_2/clk]
connect_debug_port u_ila_2/clk [get_nets [list eth_datapath_clk]]

set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_2/probe0]
set_property port_width 36 [get_debug_ports u_ila_2/probe0]
connect_debug_port u_ila_2/probe0 [get_nets [list \
    {back_end_inst/dbg_pc2_xgmii_txd[0]}  {back_end_inst/dbg_pc2_xgmii_txd[1]}  {back_end_inst/dbg_pc2_xgmii_txd[2]}  {back_end_inst/dbg_pc2_xgmii_txd[3]} \
    {back_end_inst/dbg_pc2_xgmii_txd[4]}  {back_end_inst/dbg_pc2_xgmii_txd[5]}  {back_end_inst/dbg_pc2_xgmii_txd[6]}  {back_end_inst/dbg_pc2_xgmii_txd[7]} \
    {back_end_inst/dbg_pc2_xgmii_txd[8]}  {back_end_inst/dbg_pc2_xgmii_txd[9]}  {back_end_inst/dbg_pc2_xgmii_txd[10]} {back_end_inst/dbg_pc2_xgmii_txd[11]} \
    {back_end_inst/dbg_pc2_xgmii_txd[12]} {back_end_inst/dbg_pc2_xgmii_txd[13]} {back_end_inst/dbg_pc2_xgmii_txd[14]} {back_end_inst/dbg_pc2_xgmii_txd[15]} \
    {back_end_inst/dbg_pc2_xgmii_txd[16]} {back_end_inst/dbg_pc2_xgmii_txd[17]} {back_end_inst/dbg_pc2_xgmii_txd[18]} {back_end_inst/dbg_pc2_xgmii_txd[19]} \
    {back_end_inst/dbg_pc2_xgmii_txd[20]} {back_end_inst/dbg_pc2_xgmii_txd[21]} {back_end_inst/dbg_pc2_xgmii_txd[22]} {back_end_inst/dbg_pc2_xgmii_txd[23]} \
    {back_end_inst/dbg_pc2_xgmii_txd[24]} {back_end_inst/dbg_pc2_xgmii_txd[25]} {back_end_inst/dbg_pc2_xgmii_txd[26]} {back_end_inst/dbg_pc2_xgmii_txd[27]} \
    {back_end_inst/dbg_pc2_xgmii_txd[28]} {back_end_inst/dbg_pc2_xgmii_txd[29]} {back_end_inst/dbg_pc2_xgmii_txd[30]} {back_end_inst/dbg_pc2_xgmii_txd[31]} \
    {back_end_inst/dbg_pc2_xgmii_txc[0]}  {back_end_inst/dbg_pc2_xgmii_txc[1]}  {back_end_inst/dbg_pc2_xgmii_txc[2]}  {back_end_inst/dbg_pc2_xgmii_txc[3]}]]

create_debug_port u_ila_2 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_2/probe1]
set_property port_width 16 [get_debug_ports u_ila_2/probe1]
connect_debug_port u_ila_2/probe1 [get_nets [list \
    {back_end_inst/dbg_rx_eth_byte_cnt[0]}  {back_end_inst/dbg_rx_eth_byte_cnt[1]}  {back_end_inst/dbg_rx_eth_byte_cnt[2]}  {back_end_inst/dbg_rx_eth_byte_cnt[3]} \
    {back_end_inst/dbg_rx_eth_byte_cnt[4]}  {back_end_inst/dbg_rx_eth_byte_cnt[5]}  {back_end_inst/dbg_rx_eth_byte_cnt[6]}  {back_end_inst/dbg_rx_eth_byte_cnt[7]} \
    {back_end_inst/dbg_rx_eth_byte_cnt[8]}  {back_end_inst/dbg_rx_eth_byte_cnt[9]}  {back_end_inst/dbg_rx_eth_byte_cnt[10]} {back_end_inst/dbg_rx_eth_byte_cnt[11]} \
    {back_end_inst/dbg_rx_eth_byte_cnt[12]} {back_end_inst/dbg_rx_eth_byte_cnt[13]} {back_end_inst/dbg_rx_eth_byte_cnt[14]} {back_end_inst/dbg_rx_eth_byte_cnt[15]}]]

create_debug_port u_ila_2 probe
set_property PROBE_TYPE DATA_AND_TRIGGER [get_debug_ports u_ila_2/probe2]
set_property port_width 16 [get_debug_ports u_ila_2/probe2]
connect_debug_port u_ila_2/probe2 [get_nets [list \
    {back_end_inst/dbg_rx_eth_pkt_cnt[0]}  {back_end_inst/dbg_rx_eth_pkt_cnt[1]}  {back_end_inst/dbg_rx_eth_pkt_cnt[2]}  {back_end_inst/dbg_rx_eth_pkt_cnt[3]} \
    {back_end_inst/dbg_rx_eth_pkt_cnt[4]}  {back_end_inst/dbg_rx_eth_pkt_cnt[5]}  {back_end_inst/dbg_rx_eth_pkt_cnt[6]}  {back_end_inst/dbg_rx_eth_pkt_cnt[7]} \
    {back_end_inst/dbg_rx_eth_pkt_cnt[8]}  {back_end_inst/dbg_rx_eth_pkt_cnt[9]}  {back_end_inst/dbg_rx_eth_pkt_cnt[10]} {back_end_inst/dbg_rx_eth_pkt_cnt[11]} \
    {back_end_inst/dbg_rx_eth_pkt_cnt[12]} {back_end_inst/dbg_rx_eth_pkt_cnt[13]} {back_end_inst/dbg_rx_eth_pkt_cnt[14]} {back_end_inst/dbg_rx_eth_pkt_cnt[15]}]]

# Connect Debug Hub to Global 100 MHz BUFG Clock (clk_100M)
set_property C_CLK_INPUT_FREQ_HZ 100000000 [get_debug_cores dbg_hub]
set_property C_ENABLE_CLK_DIVIDER false [get_debug_cores dbg_hub]
set_property C_USER_SCAN_CHAIN 1 [get_debug_cores dbg_hub]
connect_debug_port dbg_hub/clk [get_nets clk_100M]
