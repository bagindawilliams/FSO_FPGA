`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Carry final-beat byte metadata and export the qualified TERM event.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : eth_tx_back_end_top
Description  : Top-Level 10G Ethernet Transmit Back-End (Egress to PC 2).
               Integrates the Ethernet MAC TX Packing Buffer, 32-bit XGMII 
               TX Formatter (/S/ 0xFB & /T/ 0xFD), 10G Ethernet PCS/PMA TX 
               IP Core, and ChipScope ILA 3 (u_ila_2) telemetry counters.

               Module Function & Parameter Basis:
               - RUN_MODE != 0 (Simulation / Direct XGMII Mode): Operates
                 entirely in the synchronous 'clk' (rx0_clk) domain with
                 'eth_packet_cdc' bypassed so frozen end-to-end simulation
                 scoreboards observe cycle-identical XGMII output.
               - RUN_MODE == 0 (Hardware / Unified Single-PHY SFP1 Mode):
                 Eliminates the duplicate second Ethernet PCS/PMA IP instance.
                 Writes reassembled Ethernet frames into 'eth_packet_cdc'
                 (DATA_DEPTH = 4096, MAX_PACKET_WORDS = 512,
                 OUTPUT_PACKET_GAP_CYCLES = 4) in the 'clk' (rx0_clk) domain
                 and drains 'eth_packet_cdc', 'eth_mac_packing_tx',
                 'xgmii_tx_formatter', and ChipScope ILA 3 ('u_ila_2')
                 telemetry registers synchronously in 'eth_datapath_clk'
                 (312.5 MHz 'txusrclk2_out' exported by 'eth_rx_front_end_top').
                 The formatted 32-bit 'xgmii_txd/txc' output feeds both the
                 SFP1 duplex PHY ('Eth_10G_PCS_PMA_RX_TX') in the front-end
                 and any top-level simulation/ILA observers.
               - Batch 2 Egress Handshake, 6-Bit Gray Completion & Epoch Closure:
                 * When RUN_MODE == 1 (SIM_MODE == 1): Hard-wires ready_out = 1'b1
                   and bypasses all epoch/CDC logic for 100% cycle-identical
                   baseline Mode 0/1/2 operation.
                 * When RUN_MODE == 0 (SIM_MODE == 0): Enables USE_S_READY_HANDSHAKE = 1
                   (keeping END_ON_VALID_GAP = 1), gates both ready_out and
                   bridge.s_valid symmetrically with eg_src_accept_en so stalled
                   upstream beats are never double-written, tracks clean control-lane
                   XGMII /T/ completions per /S/-opened packet via a session-retained
                   6-bit Gray counter (eg_clean_term_gray), and executes the 4-phase
                   epoch-freeze snapshot (eg_epoch_final_bin) and PG057/UG974
                   transport reset handshake without resetting egress on local
                   SFP2 optical faults.

               Revision Notes:
               1. Preserved all original architecture descriptions.
               2. Wrapped eth_10g_pcs_pma_tx_0 inside a generate block 
                  controlled by RUN_MODE (1 = Simulation / XGMII Direct Output, 
                  0 = Hardware SFP+ Mode).
               3. Placed ILA 3 (u_ila_2) telemetry registers inside this 
                  sub-module so SDAOISL10Gto10G_top remains 100% structural.
               4. Connected DRP loopback and configuration_vector on 
                  physical_mac_tx_inst so the 10G PCS/PMA core completes 
                  hardware reset properly.
               5. [Rev 2026-10-22 07:09 KST]: Updated timescale precision to 
                  1ns/1ps for project-wide simulation consistency.
               6. [Rev 2.4 - 2026-10-29 13:07 KST - Deep Audit Section 6 Fix]:
                  Updated 'xgmii_is_active' detection from '(xgmii_txd != 32'h0707_0707)'
                  to '(xgmii_txc_wire != 4'b1111)' so legal Ethernet payload words 
                  matching 0x07070707 (with TXC == 4'b0000) are counted accurately.
               7. [Rev 2.5 - 2026-10-29 15:19 KST - Audit Fix R01 & R14]:
                  Restored exact child port connections on u_packing and u_formatter.
               8. [Rev 2.6 - 2026-10-30 00:55 KST - Audit Fix N09]:
                  Moved 'dbg_rx_eth_pkt_cnt' increment outside the 'if (xgmii_is_active)'
                  block and triggered it on the XGMII Terminate delimiter (/T/ = 0xFD,
                  where xgmii_txc_wire == 4'b1111 and xgmii_txd_wire[7:0] == 8'hFD, or any
                  control lane containing 8'hFD), ensuring backend_counter.sv counts every
                  transmitted Ethernet packet accurately.
               9. [Rev 2.9 - 2026-10-30 18:25 KST - Audit Fix B21 - Explicit Telemetry Counter Separation]:
                  Separated egress telemetry into three unambiguous metrics:
                    (a) 'dbg_rx_eth_pkt_cnt'       : Completed Ethernet packets (incremented on /T/).
                    (b) 'dbg_rx_eth_data_byte_cnt' : Pure Layer-2 Ethernet MAC frame bytes (DA..FCS,
                        excluding /S/, 8-Byte Preamble/SFD, and /T/ control lanes; counts 2,000B).
                    (c) 'dbg_rx_eth_byte_cnt'      : Active 32-bit XGMII bus-slot burst bytes
                        (includes 8B Preamble/SFD + MAC payload + 4B /T/ word = 2,012B).
               10. [Rev 3.0 - 2026-11-04 11:30 KST - Clean 1-File-Per-Module Separation & Hardware Egress Gap]:
                   Extracted 'eth_packet_cdc' into its own standalone source file 
                   (eth_packet_cdc.v) and bound the hardware egress bridge instance 
                   (active when RUN_MODE == 0) with OUTPUT_PACKET_GAP_CYCLES = 4 so 
                   xgmii_tx_formatter always receives 4 cycles of m_valid == 0 (1 cycle 
                   /T/ + 3 cycles IPG_WAIT) between back-to-back queued packets.
               11. [Rev 3.1 - 2026-11-10 KST - Batch 1B.4 Single-PHY Egress Clocking & Duplicate PHY Removal]:
                   Removed the duplicate 'eth_10g_pcs_pma_tx_0' transceiver instance
                   and unused physical serial ports so SFP1 uses the single duplex
                   'Eth_10G_PCS_PMA_RX_TX' core in 'eth_rx_front_end_top'. Added
                   'eth_datapath_clk' and 'eth_datapath_rst_n' inputs to clock the
                   read side of 'eth_packet_cdc', 'u_packing', 'u_formatter', and
                   all ILA 3 ('u_ila_2') debug registers in the 312.5 MHz Ethernet
                   PHY domain when RUN_MODE == 0, while keeping the 'eth_packet_cdc'
                   write side in the 'clk' (rx0_clk) domain with 2-FF synchronized
                   write-reset release.
               12. [Rev 3.2 - 2026-11-11 KST - Batch 2 Tahap 4A - Accepted Handshake, 6-Bit Gray /T/ Counter & Epoch Closure]:
                   Added 'eth_pcs_block_lock', 'last_in', 'ready_out', and the
                   7-step epoch-closure / transport-reset interface ('eg_clean_term_gray',
                   'eg_fault_event', 'eg_epoch_freeze_req/ack', 'eg_epoch_final_bin',
                   'eg_transport_rst_req/ack'). Preserved 'RUN_MODE == 1' ('SIM_MODE == 1')
                   100% unchanged while enabling symmetric 's_fire' gating, control-lane
                   '/S/'->'/T/' single-increment Gray completion counting retained under
                   session 'rst_n', constant snapshot holding during freeze, and dual-domain
                   transport reset verification in 'RUN_MODE == 0' ('SIM_MODE == 0').
               13. [Rev S2.2 - 2026-11-14 KST - Domain-Local Datapath Fault Release]:
                   Added dedicated two-stage release chains for the combined session/
                   Ethernet datapath reset. Immediate asynchronous fault assertion
                   remains active with either clock stopped. Release of the destination
                   guard and source sticky catcher is now local to each clock domain.
                   Preserved all parameters, ports, FIFO settings, packet gaps, Gray
                   counter widths, epoch ownership, and RUN_MODE != 0 behavior.
                   Recovery may wait one additional destination edge and two source
                   edges; steady-state payload timing and values are unchanged.
===========================================================================
*/

module eth_tx_back_end_top #(
    parameter RUN_MODE = 1, // 1 = direct simulation, 0 = hardware
    parameter EXACT_LAST_BYTES = 0
)(
    input  wire        clk,                // Write-side FSO RX Clock (rx0_clk) / Direct Sim Clock
    input  wire        rst_n,              // Active-low system reset

    // 312.5 MHz Ethernet PHY Datapath Clock, Reset & Steady PCS Lock from eth_rx_front_end_top (RUN_MODE == 0)
    input  wire        eth_datapath_clk,
    input  wire        eth_datapath_rst_n,
    input  wire        eth_pcs_block_lock,
    
    // Input 1922 Byte / 2008 Byte Reassembled Ethernet Frame from ethernet_frame_reassembly
    input  wire [31:0] data_in,
    input  wire        en,
    input  wire        last_in,
    input  wire [1:0]  rem_mod4_in,
    output wire        telemetry_clean_term,
    output wire        ready_out,

    // Batch 2 Egress 6-Bit Gray Completion & 7-Step Epoch-Closure Interface (RUN_MODE == 0)
    output wire [5:0]  eg_clean_term_gray,
    output wire        eg_fault_event,
    input  wire        eg_epoch_freeze_req,
    output wire        eg_epoch_freeze_ack,
    output wire [5:0]  eg_epoch_final_bin,
    input  wire        eg_transport_rst_req,
    output wire        eg_transport_rst_ack,
    
    // Formatted 32-bit XGMII TX Output (Routes to Front-End Duplex PHY in HW & Testbench Probe in Sim)
    output wire [31:0] xgmii_txd,
    output wire [3:0]  xgmii_txc
);

    function [5:0] bin2gray6(input [5:0] b);
        begin
            bin2gray6 = (b >> 1) ^ b;
        end
    endfunction

    wire datapath_clk;
    wire datapath_rst_n;
    wire fmt_sub_rst_n;

    wire [31:0] pack_data;
    wire        pack_valid;
    wire [15:0] tx_word_cnt;
    wire [15:0] tx_byte_cnt;

    wire [31:0] xgmii_txd_wire;
    wire [3:0]  xgmii_txc_wire;

    wire [31:0] native_data;
    wire        native_en, native_last, pack_last;
    wire [1:0]  native_rem_mod4, pack_rem_mod4;

    // Control-lane qualified XGMII Start (/S/ = 0xFB) and Terminate (/T/ = 0xFD) detectors
    // Data bytes equal to 8'hFB or 8'hFD have xgmii_txc_wire[lane] == 1'b0 and NEVER match!
    wire xgmii_has_start = (xgmii_txc_wire[0] && (xgmii_txd_wire[7:0]   == 8'hFB)) ||
                           (xgmii_txc_wire[1] && (xgmii_txd_wire[15:8]  == 8'hFB)) ||
                           (xgmii_txc_wire[2] && (xgmii_txd_wire[23:16] == 8'hFB)) ||
                           (xgmii_txc_wire[3] && (xgmii_txd_wire[31:24] == 8'hFB));

    wire xgmii_has_term  = (xgmii_txc_wire[0] && (xgmii_txd_wire[7:0]   == 8'hFD)) ||
                           (xgmii_txc_wire[1] && (xgmii_txd_wire[15:8]  == 8'hFD)) ||
                           (xgmii_txc_wire[2] && (xgmii_txd_wire[23:16] == 8'hFD)) ||
                           (xgmii_txc_wire[3] && (xgmii_txd_wire[31:24] == 8'hFD));

    generate
        if (RUN_MODE == 0) begin : native_clock
            assign datapath_clk   = eth_datapath_clk;
            assign datapath_rst_n = eth_datapath_rst_n;
        end else begin : simulation_clock
            assign datapath_clk   = clk;
            assign datapath_rst_n = rst_n;
        end
    endgenerate

    generate
        if (RUN_MODE == 0) begin : stream_cdc
            // -----------------------------------------------------------------
            // A. Session Reset Synchronizers & Sticky Async Datapath Fault Catchers
            //    Local SFP2 FSO resets do NOT drop eth_datapath_rst_n or
            //    eth_pcs_block_lock, so egress never resets on local FSO faults!
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] s_clk_rst_sync_r = 2'b00;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) s_clk_rst_sync_r <= 2'b00;
                else        s_clk_rst_sync_r <= {s_clk_rst_sync_r[0], 1'b1};
            end
            wire s_clk_rst_n = s_clk_rst_sync_r[1];

            (* ASYNC_REG = "TRUE" *) reg [1:0] m_sess_rst_sync_r = 2'b00;
            always @(posedge datapath_clk or negedge rst_n) begin
                if (!rst_n) m_sess_rst_sync_r <= 2'b00;
                else        m_sess_rst_sync_r <= {m_sess_rst_sync_r[0], 1'b1};
            end
            wire m_sess_rst_n = m_sess_rst_sync_r[1];

            // Async-set / sync-clear sticky catchers ensure even a sub-cycle or
            // stopped-clock drop of eth_datapath_rst_n is captured immediately!
            wire async_dp_guard_rst_n = rst_n & eth_datapath_rst_n;

            // [Rev S2.2] The combined reset is an assertion request only.
            // Keep both ASYNC_REG stages free of functional enables/clears so
            // release is synchronized independently to each receiving clock.
            // A short fault or stopped clock still clears the chains immediately.
            (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] dp_guard_release_m = 2'b00;
            (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] dp_guard_release_s = 2'b00;
            always @(posedge datapath_clk or negedge async_dp_guard_rst_n) begin
                if (!async_dp_guard_rst_n)
                    dp_guard_release_m <= 2'b00;
                else
                    dp_guard_release_m <= {dp_guard_release_m[0], 1'b1};
            end
            always @(posedge clk or negedge async_dp_guard_rst_n) begin
                if (!async_dp_guard_rst_n)
                    dp_guard_release_s <= 2'b00;
                else
                    dp_guard_release_s <= {dp_guard_release_s[0], 1'b1};
            end

            reg clr_dp_sticky_m = 1'b0;
            wire eg_async_guard_ok_m = dp_guard_release_m[1];
            wire dp_guard_rst_n_s = dp_guard_release_s[1];

            reg clr_dp_sticky_s      = 1'b0;
            reg dp_rst_drop_sticky_s = 1'b0;
            reg s_startup_armed      = 1'b0;
            // [Rev S2.2] Preserve sticky event ownership and clear conditions.
            // The functional latch receives an asynchronously asserted but
            // source-clock-synchronously released reset from the chain above.
            always @(posedge clk or negedge dp_guard_rst_n_s) begin
                if (!dp_guard_rst_n_s) begin
                    dp_rst_drop_sticky_s <= 1'b1;
                end else if (!s_startup_armed || clr_dp_sticky_s) begin
                    dp_rst_drop_sticky_s <= 1'b0;
                end
            end

            // -----------------------------------------------------------------
            // B. Bridge Instantiation (END_ON_VALID_GAP = 1, USE_S_READY_HANDSHAKE = 1)
            // -----------------------------------------------------------------
            wire [31:0] dropped_packets, overflow_count, underflow_count;
            wire [12:0] source_occupancy;
            wire        bridge_s_ready;
            wire        bridge_s_rst_busy;
            wire        bridge_m_rst_busy;

            reg         local_bridge_rst_n = 1'b1;
            wire        eff_bridge_s_rst_n = s_clk_rst_n & local_bridge_rst_n;
            wire        eg_src_accept_en;

            // Symmetric gating prevents upstream stall while bridge double-writes!
            wire        bridge_s_valid_in  = en & eg_src_accept_en;
            assign      ready_out          = bridge_s_ready & eg_src_accept_en;

            eth_packet_cdc #(
                .DATA_WIDTH               (32),
                .DATA_DEPTH               (4096),
                .MAX_PACKET_WORDS         (512),
                .END_ON_VALID_GAP         (1),
                .OUTPUT_PACKET_GAP_CYCLES (4),
                .USE_S_READY_HANDSHAKE    (1),
                .CARRY_LAST_REM_MOD4      (EXACT_LAST_BYTES)
            ) bridge (
                .s_clk            (clk),
                .s_rst_n          (eff_bridge_s_rst_n),
                .m_clk            (datapath_clk),
                .m_rst_n          (datapath_rst_n),
                .s_data           (data_in),
                .s_valid          (bridge_s_valid_in),
                .s_last           (last_in),
                .s_rem_mod4       (rem_mod4_in),
                .s_bad            (1'b0),
                .m_data           (native_data),
                .m_valid          (native_en),
                .m_last           (native_last),
                .m_rem_mod4       (native_rem_mod4),
                .m_ready          (1'b1),
                .dropped_packets  (dropped_packets),
                .overflow_words   (overflow_count),
                .underflow_count  (underflow_count),
                .source_occupancy (source_occupancy),
                .s_ready          (bridge_s_ready),
                .s_rst_busy       (bridge_s_rst_busy),
                .m_rst_busy       (bridge_m_rst_busy)
            );

            // -----------------------------------------------------------------
            // C. Destination Domain (datapath_clk): 6-Bit Gray Completion Counter,
            //    Epoch Health Guard, Constant Freeze Snapshot & Formatter Reset
            // -----------------------------------------------------------------
            reg  [6:0] steady_cnt_m     = 7'd0;
            reg        link_steady_m    = 1'b0;
            reg        m_clk_alive_lvl  = 1'b0;

            wire raw_phy_ok_m = (datapath_rst_n == 1'b1) &&
                                (eth_pcs_block_lock == 1'b1) &&
                                eg_async_guard_ok_m;

            always @(posedge datapath_clk or negedge m_sess_rst_n) begin
                if (!m_sess_rst_n) begin
                    steady_cnt_m    <= 7'd0;
                    link_steady_m   <= 1'b0;
                    m_clk_alive_lvl <= 1'b0;
                end else begin
                    m_clk_alive_lvl <= eg_async_guard_ok_m && (datapath_rst_n == 1'b1);
                    if (raw_phy_ok_m) begin
                        if (steady_cnt_m >= 7'd63)
                            link_steady_m <= 1'b1;
                        else
                            steady_cnt_m  <= steady_cnt_m + 7'd1;
                    end else begin
                        steady_cnt_m  <= 7'd0;
                        link_steady_m <= 1'b0;
                    end
                end
            end

            reg fmt_rst_req_s   = 1'b0;
            reg fmt_release_cmd = 1'b0;
            (* ASYNC_REG = "TRUE" *) reg [1:0] freeze_req_m_s  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] fmt_rst_req_m_s = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] fmt_rel_cmd_m_s = 2'b00;

            reg        eg_initial_armed_m    = 1'b0;
            reg        eg_epoch_healthy_m    = 1'b0;
            reg        eg_pkt_open_m         = 1'b0;
            reg        fault_latched_m       = 1'b0;
            reg  [5:0] eg_clean_term_bin     = 6'd0;
            reg  [5:0] eg_clean_term_gray_r  = 6'd0;
            reg  [5:0] eg_epoch_final_bin_r  = 6'd0;
            reg  [1:0] frz_settle_cnt_m      = 2'd0;
            reg        freeze_done_m         = 1'b0;
            reg        fmt_rst_n_reg         = 1'b0;
            reg        fmt_rst_active_m      = 1'b0;
            reg  [2:0] trst_done_cnt_m       = 3'd0;
            reg        m_trst_ready_lvl      = 1'b0;

            wire       freeze_req_m_sync     = freeze_req_m_s[1];
            wire       fmt_rst_req_m_sync    = fmt_rst_req_m_s[1];
            wire       fmt_rel_cmd_m_sync    = fmt_rel_cmd_m_s[1];

            // Immediate combinational epoch cutoff prevents a /T/ on a fault edge from counting
            wire       eff_epoch_healthy_m   = eg_epoch_healthy_m && raw_phy_ok_m && (!freeze_req_m_sync);
            reg clean_term_event_q;
            assign telemetry_clean_term = clean_term_event_q;
            always @(posedge datapath_clk or negedge m_sess_rst_n) begin
                if (!m_sess_rst_n) clean_term_event_q <= 1'b0;
                else clean_term_event_q <= eff_epoch_healthy_m && xgmii_has_term && eg_pkt_open_m;
            end
            wire [5:0] next_clean_term_bin   = eg_clean_term_bin + 6'd1;

            always @(posedge datapath_clk or negedge m_sess_rst_n) begin
                if (!m_sess_rst_n) begin
                    freeze_req_m_s       <= 2'b00;
                    fmt_rst_req_m_s      <= 2'b00;
                    fmt_rel_cmd_m_s      <= 2'b00;
                    eg_initial_armed_m   <= 1'b0;
                    eg_epoch_healthy_m   <= 1'b0;
                    eg_pkt_open_m        <= 1'b0;
                    fault_latched_m      <= 1'b0;
                    eg_clean_term_bin    <= 6'd0;
                    eg_clean_term_gray_r <= 6'd0;
                    eg_epoch_final_bin_r <= 6'd0;
                    frz_settle_cnt_m     <= 2'd0;
                    freeze_done_m        <= 1'b0;
                    fmt_rst_n_reg        <= 1'b0;
                    fmt_rst_active_m     <= 1'b0;
                    trst_done_cnt_m      <= 3'd0;
                    m_trst_ready_lvl     <= 1'b0;
                    clr_dp_sticky_m      <= 1'b0;
                end else begin
                    freeze_req_m_s  <= {freeze_req_m_s[0],  eg_epoch_freeze_req};
                    fmt_rst_req_m_s <= {fmt_rst_req_m_s[0], fmt_rst_req_s};
                    fmt_rel_cmd_m_s <= {fmt_rel_cmd_m_s[0], fmt_release_cmd};
                    clr_dp_sticky_m <= 1'b0;

                    // 1. Glitch-free synchronous reset for u_packing & u_formatter
                    if ((datapath_rst_n != 1'b1) || (fmt_rst_req_m_sync && !fmt_rel_cmd_m_sync)) begin
                        fmt_rst_n_reg    <= 1'b0;
                        fmt_rst_active_m <= fmt_rst_req_m_sync;
                    end else begin
                        fmt_rst_n_reg    <= 1'b1;
                        if (!fmt_rst_req_m_sync)
                            fmt_rst_active_m <= 1'b0;
                    end

                    // 2. Initial Cold-Startup Arming vs. Fault / Freeze / Transport Re-Arm
                    if (!eg_initial_armed_m) begin
                        if (link_steady_m && !bridge_m_rst_busy && fmt_rst_n_reg) begin
                            eg_initial_armed_m <= 1'b1;
                            eg_epoch_healthy_m <= 1'b1;
                        end
                    end else begin
                        if (eg_epoch_healthy_m && (!raw_phy_ok_m)) begin
                            eg_epoch_healthy_m <= 1'b0;
                            eg_pkt_open_m      <= 1'b0;
                            fault_latched_m    <= 1'b1;
                        end else if (freeze_req_m_sync) begin
                            eg_epoch_healthy_m <= 1'b0;
                            eg_pkt_open_m      <= 1'b0;
                        end
                    end

                    // 3. Single-increment-per-packet /S/ -> /T/ completion tracking
                    //    Retained strictly under m_sess_rst_n across PHY resets!
                    if (eff_epoch_healthy_m) begin
                        if (xgmii_has_start && !xgmii_has_term) begin
                            eg_pkt_open_m <= 1'b1;
                        end else if (xgmii_has_term && eg_pkt_open_m) begin
                            eg_clean_term_bin    <= next_clean_term_bin;
                            eg_clean_term_gray_r <= bin2gray6(next_clean_term_bin);
                            eg_pkt_open_m        <= 1'b0;
                        end
                    end else begin
                        eg_pkt_open_m <= 1'b0;
                    end

                    // 4. Step 2 & 3 Freeze Snapshot Handshake (eg_epoch_final_bin held strictly constant!)
                    if (!freeze_req_m_sync) begin
                        frz_settle_cnt_m <= 2'd0;
                        freeze_done_m    <= 1'b0;
                    end else if (!freeze_done_m) begin
                        if (!eff_epoch_healthy_m) begin
                            if (frz_settle_cnt_m >= 2'd2) begin
                                eg_epoch_final_bin_r <= eg_clean_term_bin;
                                freeze_done_m        <= 1'b1;
                            end else begin
                                frz_settle_cnt_m <= frz_settle_cnt_m + 2'd1;
                            end
                        end
                    end

                    // 5. Step 6 Destination-Side Transport Reset & New Epoch Re-Arm Confirmation
                    if (!fmt_rst_req_m_sync) begin
                        trst_done_cnt_m  <= 3'd0;
                        m_trst_ready_lvl <= 1'b0;
                    end else if (fmt_rel_cmd_m_sync && fmt_rst_n_reg &&
                                 !bridge_m_rst_busy && link_steady_m) begin
                        if (trst_done_cnt_m >= 3'd4) begin
                            if (!m_trst_ready_lvl) begin
                                eg_epoch_healthy_m <= 1'b1;
                                fault_latched_m    <= 1'b0;
                                clr_dp_sticky_m    <= 1'b1;
                                m_trst_ready_lvl   <= 1'b1;
                            end
                        end else begin
                            trst_done_cnt_m <= trst_done_cnt_m + 3'd1;
                        end
                    end else begin
                        trst_done_cnt_m  <= 3'd0;
                        m_trst_ready_lvl <= 1'b0;
                    end
                end
            end

            assign fmt_sub_rst_n      = fmt_rst_n_reg;
            assign eg_clean_term_gray = eg_clean_term_gray_r;
            assign eg_epoch_final_bin = eg_epoch_final_bin_r;

            // -----------------------------------------------------------------
            // D. Source Domain (clk = rx0_clk): Fault Latch, Freeze Ack &
            //    4-Phase Transport Reset Coordinator
            // -----------------------------------------------------------------
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_healthy_s_r     = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_fault_s_r       = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] freeze_done_s_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_alive_s_r       = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] fmt_rst_act_s_r   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_trst_rdy_s_r    = 2'b00;

            always @(posedge clk or negedge s_clk_rst_n) begin
                if (!s_clk_rst_n) begin
                    m_healthy_s_r   <= 2'b00;
                    m_fault_s_r     <= 2'b00;
                    freeze_done_s_r <= 2'b00;
                    m_alive_s_r     <= 2'b00;
                    fmt_rst_act_s_r <= 2'b00;
                    m_trst_rdy_s_r  <= 2'b00;
                end else begin
                    m_healthy_s_r   <= {m_healthy_s_r[0],   eg_epoch_healthy_m};
                    m_fault_s_r     <= {m_fault_s_r[0],     fault_latched_m};
                    freeze_done_s_r <= {freeze_done_s_r[0], freeze_done_m};
                    m_alive_s_r     <= {m_alive_s_r[0],     m_clk_alive_lvl};
                    fmt_rst_act_s_r <= {fmt_rst_act_s_r[0], fmt_rst_active_m};
                    m_trst_rdy_s_r  <= {m_trst_rdy_s_r[0],  m_trst_ready_lvl};
                end
            end

            wire m_healthy_s_sync   = m_healthy_s_r[1];
            wire m_fault_s_sync     = m_fault_s_r[1];
            wire freeze_done_s_sync = freeze_done_s_r[1];
            wire m_alive_s_sync     = m_alive_s_r[1];
            wire fmt_rst_act_s_sync = fmt_rst_act_s_r[1];
            wire m_trst_rdy_s_sync  = m_trst_rdy_s_r[1];

            localparam [2:0] TRST_IDLE          = 3'd0;
            localparam [2:0] TRST_WAIT_M_CLK    = 3'd1;
            localparam [2:0] TRST_PULSE         = 3'd2;
            localparam [2:0] TRST_WAIT_BUSY_CLR = 3'd3;
            localparam [2:0] TRST_ACK_HOLD      = 3'd4;

            reg [2:0] trst_state              = TRST_IDLE;
            reg [3:0] s_pulse_cnt             = 4'd0;
            reg       eg_fault_latch_s        = 1'b0;
            reg       eg_transport_rst_ack_r  = 1'b0;

            always @(posedge clk or negedge s_clk_rst_n) begin
                if (!s_clk_rst_n) begin
                    s_startup_armed        <= 1'b0;
                    eg_fault_latch_s       <= 1'b0;
                    clr_dp_sticky_s        <= 1'b0;
                    trst_state             <= TRST_IDLE;
                    s_pulse_cnt            <= 4'd0;
                    local_bridge_rst_n     <= 1'b1;
                    fmt_rst_req_s          <= 1'b0;
                    fmt_release_cmd        <= 1'b0;
                    eg_transport_rst_ack_r <= 1'b0;
                end else begin
                    clr_dp_sticky_s <= 1'b0;

                    if (!s_startup_armed) begin
                        if (m_healthy_s_sync && !bridge_s_rst_busy) begin
                            s_startup_armed <= 1'b1;
                            clr_dp_sticky_s <= 1'b1;
                        end
                    end else if ((trst_state == TRST_IDLE) && !eg_transport_rst_ack_r) begin
                        if (dp_rst_drop_sticky_s || m_fault_s_sync || !m_healthy_s_sync) begin
                            eg_fault_latch_s <= 1'b1;
                        end
                    end

                    case (trst_state)
                        TRST_IDLE: begin
                            local_bridge_rst_n     <= 1'b1;
                            fmt_rst_req_s          <= 1'b0;
                            fmt_release_cmd        <= 1'b0;
                            eg_transport_rst_ack_r <= 1'b0;
                            s_pulse_cnt            <= 4'd0;
                            if (eg_transport_rst_req && !m_trst_rdy_s_sync && !fmt_rst_act_s_sync) begin
                                trst_state <= TRST_WAIT_M_CLK;
                            end
                        end

                        TRST_WAIT_M_CLK: begin
                            // Wait for SFP1 datapath clock to be active before issuing local resets
                            local_bridge_rst_n <= 1'b1;
                            fmt_release_cmd    <= 1'b0;
                            s_pulse_cnt        <= 4'd0;
                            if (m_alive_s_sync) begin
                                local_bridge_rst_n <= 1'b0;
                                fmt_rst_req_s      <= 1'b1;
                                trst_state         <= TRST_PULSE;
                            end
                        end

                        TRST_PULSE: begin
                            if (!m_alive_s_sync) begin
                                local_bridge_rst_n <= 1'b1;
                                fmt_rst_req_s      <= 1'b0;
                                trst_state         <= TRST_WAIT_M_CLK;
                            end else begin
                                if (s_pulse_cnt < 4'd7)
                                    s_pulse_cnt <= s_pulse_cnt + 4'd1;

                                if ((s_pulse_cnt >= 4'd7) && fmt_rst_act_s_sync) begin
                                    local_bridge_rst_n <= 1'b1;
                                    fmt_release_cmd    <= 1'b1;
                                    trst_state         <= TRST_WAIT_BUSY_CLR;
                                end
                            end
                        end

                        TRST_WAIT_BUSY_CLR: begin
                            local_bridge_rst_n <= 1'b1;
                            if (!m_alive_s_sync) begin
                                fmt_rst_req_s   <= 1'b0;
                                fmt_release_cmd <= 1'b0;
                                trst_state      <= TRST_WAIT_M_CLK;
                            end else if (!bridge_s_rst_busy && m_trst_rdy_s_sync && m_healthy_s_sync) begin
                                eg_fault_latch_s       <= 1'b0;
                                clr_dp_sticky_s        <= 1'b1;
                                fmt_rst_req_s          <= 1'b0;
                                fmt_release_cmd        <= 1'b0;
                                eg_transport_rst_ack_r <= 1'b1;
                                trst_state             <= TRST_ACK_HOLD;
                            end
                        end

                        TRST_ACK_HOLD: begin
                            eg_transport_rst_ack_r <= 1'b1;
                            if (!eg_transport_rst_req && !m_trst_rdy_s_sync && !fmt_rst_act_s_sync) begin
                                eg_transport_rst_ack_r <= 1'b0;
                                trst_state             <= TRST_IDLE;
                            end
                        end

                        default: trst_state <= TRST_IDLE;
                    endcase
                end
            end

            assign eg_src_accept_en     = s_startup_armed && m_healthy_s_sync &&
                                          (!eg_fault_latch_s) && (!dp_rst_drop_sticky_s) &&
                                          (!eg_epoch_freeze_req) && (!eg_transport_rst_req) &&
                                          (trst_state == TRST_IDLE) && (!eg_transport_rst_ack_r);

            assign eg_fault_event       = eg_fault_latch_s;
            assign eg_epoch_freeze_ack  = eg_epoch_freeze_req && freeze_done_s_sync;
            assign eg_transport_rst_ack = eg_transport_rst_ack_r;

            // Simulation invariant: frozen snapshot must never mutate while ack is high!
            // synthesis translate_off
            reg [5:0] sim_held_final_bin = 6'd0;
            reg       sim_ack_d1         = 1'b0;
            always @(posedge clk) begin
                if (s_clk_rst_n === 1'b1) begin
                    sim_ack_d1 <= eg_epoch_freeze_ack;
                    if (eg_epoch_freeze_ack && !sim_ack_d1) begin
                        sim_held_final_bin <= eg_epoch_final_bin;
                    end else if (eg_epoch_freeze_ack && sim_ack_d1) begin
                        if (eg_epoch_final_bin !== sim_held_final_bin)
                            $fatal(1, "[EGRESS EPOCH SNAPSHOT VIOLATION] eg_epoch_final_bin mutated while eg_epoch_freeze_ack == 1!");
                    end
                end
            end
            // synthesis translate_on

        end else begin : stream_direct
            // RUN_MODE == 1 (SIM_MODE == 1): 100% direct synchronous passthrough
            assign native_data          = data_in;
            assign native_en            = en;
            assign native_last          = last_in;
            assign native_rem_mod4      = rem_mod4_in;
            assign telemetry_clean_term = 1'b0;
            assign fmt_sub_rst_n        = datapath_rst_n;
            assign ready_out            = 1'b1;
            assign eg_clean_term_gray   = 6'd0;
            assign eg_fault_event       = 1'b0;
            assign eg_epoch_freeze_ack  = 1'b0;
            assign eg_epoch_final_bin   = 6'd0;
            assign eg_transport_rst_ack = 1'b0;
        end
    endgenerate

    // 1. Dynamic MAC Stream Packer (Packing and Segmentation)
    eth_mac_packing_tx u_packing (
        .clk         (datapath_clk),
        .rst_n       (fmt_sub_rst_n),
        .mux_data    (native_data),
        .mux_valid   (native_en),
        .mux_last    (native_last),
        .mux_rem_mod4(native_rem_mod4),
        .pack_last   (pack_last),
        .pack_rem_mod4(pack_rem_mod4),
        .pack_data   (pack_data),
        .pack_valid  (pack_valid),
        .tx_word_cnt (tx_word_cnt),
        .tx_byte_cnt (tx_byte_cnt)
    );

    // 2. IEEE 802.3ae 32-bit XGMII Transmit Formatter
    xgmii_tx_formatter #(.EXACT_LAST_BYTES(EXACT_LAST_BYTES)) u_formatter (
        .clk       (datapath_clk),
        .rst_n     (fmt_sub_rst_n),
        .mac_data  (pack_data),
        .mac_valid (pack_valid),
        .mac_last  (pack_last),
        .mac_rem_mod4 (pack_rem_mod4),
        .xgmii_txd (xgmii_txd_wire),
        .xgmii_txc (xgmii_txc_wire)
    );

    // Forward formatted 32-bit XGMII TX stream to Front-End Duplex SFP1 PHY (RUN_MODE == 0)
    // and Top-Level Simulation Scoreboard Output (RUN_MODE != 0)
    assign xgmii_txd = xgmii_txd_wire;
    assign xgmii_txc = xgmii_txc_wire;

    // =========================================================================
    // 3. INTERNAL ILA 3 (u_ila_2) RX & PC 2 EGRESS TELEMETRY COUNTERS
    //    Housed inside eth_tx_back_end_top so Top Schematic stays clean!
    //    Clocked by 'datapath_clk' (eth_datapath_clk in HW, rx0_clk in Sim).
    // =========================================================================
    (* mark_debug = "true", dont_touch = "true" *) reg [31:0] dbg_pc2_xgmii_txd;
    (* mark_debug = "true", dont_touch = "true" *) reg [3:0]  dbg_pc2_xgmii_txc;
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_rx_eth_byte_cnt;      // Active XGMII bus-slot bytes (4..2012)
    (* mark_debug = "true", dont_touch = "true" *) reg [15:0] dbg_rx_eth_pkt_cnt;       // Completed Ethernet packet count
    reg [15:0] dbg_rx_eth_data_byte_cnt; // [Rev 2.9 - Fix B21] Pure Layer-2 MAC bytes (DA..FCS = 2000B)
    reg [15:0] last_eth_data_byte_cnt;   // Latched Layer-2 MAC byte count of most recent completed packet
    reg [15:0] total_completed_pkts_unused = 16'd0;
    reg [1:0]  preamble_word_skip;       // Skips first 2 words (8B Preamble/SFD) for pure MAC byte count

    wire       xgmii_is_active  = (xgmii_txc_wire != 4'b1111);
    wire [2:0] valid_data_lanes = (!xgmii_txc_wire[3]) + (!xgmii_txc_wire[2]) +
                                  (!xgmii_txc_wire[1]) + (!xgmii_txc_wire[0]);

    always @(posedge datapath_clk or negedge fmt_sub_rst_n) begin
        if (!fmt_sub_rst_n) begin
            dbg_pc2_xgmii_txd           <= 32'h0707_0707;
            dbg_pc2_xgmii_txc           <= 4'b1111;
            dbg_rx_eth_byte_cnt         <= 16'd0;
            dbg_rx_eth_pkt_cnt          <= 16'd0;
            dbg_rx_eth_data_byte_cnt    <= 16'd0;
            last_eth_data_byte_cnt      <= 16'd0;
            total_completed_pkts_unused <= 16'd0;
            preamble_word_skip          <= 2'd0;
        end else begin
            dbg_pc2_xgmii_txd <= xgmii_txd_wire;
            dbg_pc2_xgmii_txc <= xgmii_txc_wire;

            if (xgmii_has_term) begin
                dbg_rx_eth_pkt_cnt          <= dbg_rx_eth_pkt_cnt + 16'd1;
                dbg_rx_eth_byte_cnt         <= dbg_rx_eth_byte_cnt + 16'd4;
                dbg_rx_eth_data_byte_cnt    <= dbg_rx_eth_data_byte_cnt + {13'd0, valid_data_lanes};
                last_eth_data_byte_cnt      <= dbg_rx_eth_data_byte_cnt + {13'd0, valid_data_lanes};
                total_completed_pkts_unused <= total_completed_pkts_unused + 16'd1;
                preamble_word_skip          <= 2'd0;
            end else if (xgmii_is_active) begin
                dbg_rx_eth_byte_cnt <= dbg_rx_eth_byte_cnt + 16'd4;
                if (preamble_word_skip < 2'd2) begin
                    // Skip Word 0 (/S/ + 3B Preamble) and Word 1 (3B Preamble + SFD)
                    preamble_word_skip <= preamble_word_skip + 2'd1;
                end else begin
                    // Count pure Layer-2 Ethernet MAC bytes (DA, SA, EtherType, Payload, FCS)
                    dbg_rx_eth_data_byte_cnt <= dbg_rx_eth_data_byte_cnt + {13'd0, valid_data_lanes};
                end
            end else begin
                dbg_rx_eth_byte_cnt      <= 16'd0;
                dbg_rx_eth_data_byte_cnt <= 16'd0;
                preamble_word_skip       <= 2'd0;
            end
        end
    end

endmodule
