`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Export the reassembled Ethernet final-byte count.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : sda_decoder
Description  : Complete SDA OISL Receiver Grand Top Module.
               Integrates all 5 receiver stages:
               1. rx_gth_logic             (CDC 3: 312.5M 32b -> 200M 128b)
               2. core_rx                  (Demux 128, LPC Dec, Descrambler, 
                                            FEC_Demux, RS(32,16) & 8xRS(255,239))
               3. rx_logic_gth             (CDC 4: 200M -> 312.5M Hdr & Pld)
               4. fso_ethernet_deframer    (CRC-16/32 Check, Header Parser, 
                                            Selective Repeat ARQ & Frame Demux)
               5. ethernet_frame_reassembly(De-Segmenter, Padding Stripper, 
                                            eth_preamble_gen & mux_eth_32)

Module Function & Parameter Basis:
  - LOOPBACK_ARQ_DIRECT : 1 = Direct single-board loopback feedback; 0 = Dual
    terminal separate local CRC feedback and remote peer Header ACK outputs.
  - SIM_MODE            : Single-switch mode inherited from SDAOISL10Gto10G_top
    (1 = Standalone Simulation baseline bypass; 0 = Hardware / Recovery Mode)
    propagated hierarchically to all 5 receiver stages.
  - In SIM_MODE == 0, executes a deadlock-free 200 MHz RX recovery coordinator:
      1. Gates pipe_xfer_en & rx_pipe_xfer_ready immediately on physical link
         drop !(gth_rx_ready && rx_block_locked) and asserts abort_ingress to
         cancel unverified fragments while preserving verified 477-word drain,
         Reorder RAM, MGMT history, and Ethernet reassembly state.
      2. Waits for gth_rx_ready && rx_block_locked stability (confirming active
         rx0_clk), then executes a single 4-phase Req/Ack flush across CDC 3,
         core_rx, and CDC 4 (never gating release on rx_preamble_locked).
      3. Waits for 4-phase return-to-zero completion and any pre-fault verified
         payload drain (!pld_drain_busy) ONLY during recovery before releasing
         abort_ingress and re-opening rx_pipe_xfer_ready.

Revision History:
  - Rev 1.0 (Initial) : SDA Decoder top-level receiver integration.
  - Rev 2.5 (2026-10-29 16:42 KST) : [Audit Fix R05 - Peer vs. Local ARQ Feedback Routing]
    Connected 'peer_rxfn_out', 'peer_ack_out', and 'peer_ack_valid_out' on 
    u_fso_ethernet_deframer and added parameter 'LOOPBACK_ARQ_DIRECT'.
  - Rev 2.6 (2026-10-30 00:55 KST) : [Audit Fix N01 - Exact Child Port Name Alignment]
    Restored exact child port names '.link_locked(rx_preamble_locked)' on u_core_rx 
    and '.header(m_axis_hdr_tdata)', '.payload(m_axis_fso_tdata)' on u_cdc_rx_4.
  - Rev 2.7 (2026-10-30 01:55 KST) : [Audit Fix N05 - Dedicated Peer ACK Output Ports]
    Exported dedicated 'peer_fb_rxfn', 'peer_fb_ack', and 'peer_fb_ack_valid' outputs
    alongside 'arq_fb_*' so two-terminal deployments can route local CRC feedback to 
    outbound Header generation and peer Header ACK feedback to the local TX tracker 
    simultaneously without multiplexing loss.
  - Rev 2.8 (2026-11-11 KST) : [Batch 2 Tahap 2C - Deadlock-Free RX Recovery Coordinator & Egress Ledger Wiring]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.7 baseline)
       and physical/egress coordination ports ('gth_rx_ready', 'rx_block_locked',
       'rx_pipe_xfer_ready', 'm_axis_eth_tready', and egress Gray completion /
       epoch-closure handshake signals for ethernet_frame_reassembly).
    2. Implemented the 6-state 200 MHz RX recovery FSM driving 4-phase Req/Ack
       flushes across 'u_cdc_rx_3', 'u_core_rx', and 'u_cdc_rx_4' with proper
       2-FF ASYNC_REG domain crossings for 'abort_ingress', 'pld_drain_busy',
       and 'hdr_abort_busy'.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Add RX-domain session reset release for abort, deframer, and reassembly
    logic. Drive crossing transfer permissions from coordinator registers.
    Keep optical-link recovery separate from session reset and ARQ retention.
    Validation: local regression only; Vivado and hardware approval pending.
    [Rev S2.2 - 2026-11-14 KST - Candidate C Source-Registered Busy Telemetry]
    Register header-abort and payload-drain busy levels in clk_gth before their
    existing 200 MHz synchronizers. Preserve immediate local abort/drain control,
    all module interfaces, recovery constants, and the four-phase flush contract.
    Added telemetry latency is one clk_gth cycle; functional recovery is rechecked
    by the supplied local regression. Full vendor and physical validation remain pending.
    [Rev D.1 - 2026-11-14 KST - Local RX Reset Distribution]
    Retain the existing two-stage ASYNC_REG session synchronizer and add one
    same-clock distribution register for RX-local abort/busy logic, deframer,
    ARQ state, and reassembly. The hardware-only stage adds one clk_gth reset-
    release cycle; assertion remains asynchronous and simulation mode bypasses
    the stage. MAX_FANOUT applies only to the local distribution register, not
    to either metastability stage. Both recovery paths remain timed. The
    implementation benefit must be confirmed in Vivado; no CDC waiver is added.
===========================================================================
*/

module sda_decoder #(
    parameter         LOOPBACK_ARQ_DIRECT = 1,
    parameter integer SIM_MODE            = 1
)(
    input  wire        clk_gth,            // 312.5 / 322.265625 MHz RX Recovered Clock
    input  wire        clk_logic,          // 200.0 MHz Baseband Logic Clock
    input  wire        rst_n,              // Active-low session reset

    // Batch 2 Physical Link Status & Upstream Gate (SIM_MODE == 0)
    input  wire        gth_rx_ready,
    input  wire        rx_block_locked,
    output wire        rx_pipe_xfer_ready,

    // Input from gth64b66b_rx.v (312.5 MHz Domain, 3117 Bytes/frame)
    input  wire        rx_fso_valid_in,
    input  wire [31:0] rx_fso_data_in,

    // Reassembled Ethernet Frame Output & Handshake/Epoch Interface to eth_tx_back_end_top
    output wire [31:0] m_axis_eth_tdata,
    output wire        m_axis_eth_tvalid,
    output wire        m_axis_eth_tlast,
    output wire [1:0]  m_axis_eth_tkeep_rem,
    input  wire        m_axis_eth_tready,

    // Batch 2 Egress 6-Bit Gray Completion & Epoch-Closure Interface (Connected in Tahap 4)
    input  wire [5:0]  eg_clean_term_gray,
    input  wire        eg_fault_event,
    output wire        eg_epoch_freeze_req,
    input  wire        eg_epoch_freeze_ack,
    input  wire [5:0]  eg_epoch_final_bin,
    output wire        eg_transport_rst_req,
    input  wire        eg_transport_rst_ack,

    // Closed-Loop ARQ Feedback Output to sda_encoder (Local RX CRC Feedback)
    output wire [15:0] arq_fb_rxfn,
    output wire        arq_fb_ack,
    output wire        arq_fb_ack_valid,

    // [Rev 2.7 - Fix N05] Dedicated Remote Peer Header ACK Outputs to sda_encoder
    output wire [15:0] peer_fb_rxfn,
    output wire        peer_fb_ack,
    output wire        peer_fb_ack_valid,

    // Probing & Status Outputs
    output wire        m_axis_hdr_tvalid,
    output wire [7:0]  m_axis_hdr_tdata,
    output wire        m_axis_fso_tvalid,
    output wire [31:0] m_axis_fso_tdata,
    output wire        rx_preamble_locked,
    output wire        hdr_crc_ok,
    output wire        pld_crc_ok,
    output wire [3:0]  telemetry_crc_events
);
    // Session reset only: do not flush retained ARQ state on optical recovery.
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] gth_session_rst_n_sync = 2'b00;
    // [Rev S2.1] Session reset assertion is immediate; release is local to RX.
    always @(posedge clk_gth or negedge rst_n) begin
        if (!rst_n) begin
            gth_session_rst_n_sync <= 2'b00;
        end else begin
            gth_session_rst_n_sync <= {gth_session_rst_n_sync[0], 1'b1};
        end
    end
    wire gth_session_rst_n = (SIM_MODE != 0) ? rst_n : gth_session_rst_n_sync[1];

    // [Rev D.1] Distribute a qualified local release without replicating either
    // ASYNC_REG stage. A loss of the qualified reset clears this stage even if
    // clk_gth stops. All local consumers share the same extra release cycle.
    // 128 is an implementation fan-out objective, not a protocol parameter.
    // Verify the realized replica fan-out and recovery slack after routing.
    wire gth_datapath_rst_n;
    generate
        if (SIM_MODE == 0) begin : gen_hw_gth_reset_distribution
            (* MAX_FANOUT = 128 *) reg gth_datapath_rst_n_reg = 1'b0;
            always @(posedge clk_gth or negedge gth_session_rst_n) begin
                if (!gth_session_rst_n) gth_datapath_rst_n_reg <= 1'b0;
                else                   gth_datapath_rst_n_reg <= 1'b1;
            end
            assign gth_datapath_rst_n = gth_datapath_rst_n_reg;
        end else begin : gen_sim_gth_reset_distribution
            assign gth_datapath_rst_n = gth_session_rst_n;
        end
    endgenerate


    // 1. CDC 3 -> core_rx (200.0 MHz, 128-bit)
    wire         core_dv;
    wire [127:0] core_data;

    // 2. core_rx -> CDC 4 (200.0 MHz)
    wire         rs_head_dv;
    wire [7:0]   rs_head;
    wire         rs_load_dv;
    wire [63:0]  rs_load;

    // 3. fso_ethernet_deframer -> ethernet_frame_reassembly (312.5 MHz, 1908 Bytes)
    wire [31:0]  deframed_data_tdata;
    wire         deframed_data_tvalid;
    wire         deframed_data_tlast;
    wire         deframed_data_tready;

    // [Rev 2.5 & Rev 2.7 - Fix N05] Distinct wires for local CRC feedback and remote peer Header ACK
    wire [15:0]  local_fb_rxfn_w;
    wire         local_fb_ack_w;
    wire         local_fb_ack_valid_w;
    wire [15:0]  peer_rxfn_w;
    wire         peer_ack_w;
    wire         peer_ack_valid_w;

    assign arq_fb_rxfn       = LOOPBACK_ARQ_DIRECT ? local_fb_rxfn_w      : local_fb_rxfn_w;
    assign arq_fb_ack        = LOOPBACK_ARQ_DIRECT ? local_fb_ack_w       : local_fb_ack_w;
    assign arq_fb_ack_valid  = LOOPBACK_ARQ_DIRECT ? local_fb_ack_valid_w : local_fb_ack_valid_w;

    assign peer_fb_rxfn      = peer_rxfn_w;
    assign peer_fb_ack       = peer_ack_w;
    assign peer_fb_ack_valid = peer_ack_valid_w;

    // =========================================================================
    // [Rev 2.8] DEADLOCK-FREE 200 MHz RX PIPE RECOVERY COORDINATOR (SIM_MODE == 0)
    // =========================================================================
    wire pipe_xfer_en_w;
    wire cdc3_flush_req_w;
    wire cdc3_flush_ack_w;
    wire cdc3_busy_w;
    wire core_flush_req_w;
    wire core_flush_busy_w;
    wire cdc4_flush_req_w;
    wire cdc4_flush_ack_w;
    wire cdc4_busy_w;

    wire abort_ingress_gth_w;
    wire pld_drain_busy_gth_w;
    wire hdr_abort_busy_gth_w;
    wire eff_eth_tready_w;

    generate
        if (SIM_MODE != 0) begin : gen_sim_rx_coord_bypass
            assign pipe_xfer_en_w       = 1'b1;
            assign rx_pipe_xfer_ready   = 1'b1;
            assign cdc3_flush_req_w     = 1'b0;
            assign core_flush_req_w     = 1'b0;
            assign cdc4_flush_req_w     = 1'b0;
            assign abort_ingress_gth_w  = 1'b0;
            assign eff_eth_tready_w     = 1'b1;
        end else begin : gen_hw_rx_coord_fsm
            // 1. Synchronize physical link status & deframer busy flags into clk_logic (200 MHz)
            (* ASYNC_REG = "TRUE" *) reg [1:0] gth_rx_rdy_s   = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] blk_lock_s     = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] pld_drn_busy_s = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] hdr_abt_busy_s = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] abort_ack_s    = 2'b00;

            reg abort_req_logic     = 1'b1;
            reg abort_active_gth    = 1'b1;
            (* ASYNC_REG = "TRUE" *) reg [1:0] abort_req_gth_s = 2'b11;

            always @(posedge clk_gth or negedge gth_datapath_rst_n) begin
                if (!gth_datapath_rst_n) begin
                    abort_req_gth_s  <= 2'b11;
                    abort_active_gth <= 1'b1;
                end else begin
                    abort_req_gth_s  <= {abort_req_gth_s[0], abort_req_logic};
                    abort_active_gth <= abort_req_gth_s[1];
                end
            end

            // [Rev S2.2] The deframer busy outputs may contain combinational
            // predicates. Launch telemetry from local registers; do not replace
            // the immediate raw controls used by the deframer itself.
            reg pld_drain_busy_gth_r = 1'b1;
            reg hdr_abort_busy_gth_r = 1'b1;
            always @(posedge clk_gth or negedge gth_datapath_rst_n) begin
                if (!gth_datapath_rst_n) begin
                    pld_drain_busy_gth_r <= 1'b1;
                    hdr_abort_busy_gth_r <= 1'b1;
                end else begin
                    pld_drain_busy_gth_r <= pld_drain_busy_gth_w;
                    hdr_abort_busy_gth_r <= hdr_abort_busy_gth_w;
                end
            end

            always @(posedge clk_logic or negedge rst_n) begin
                if (!rst_n) begin
                    gth_rx_rdy_s   <= 2'b00;
                    blk_lock_s     <= 2'b00;
                    pld_drn_busy_s <= 2'b00;
                    hdr_abt_busy_s <= 2'b00;
                    abort_ack_s    <= 2'b11;
                end else begin
                    gth_rx_rdy_s   <= {gth_rx_rdy_s[0],   gth_rx_ready};
                    blk_lock_s     <= {blk_lock_s[0],     rx_block_locked};
                    pld_drn_busy_s <= {pld_drn_busy_s[0], pld_drain_busy_gth_r};
                    hdr_abt_busy_s <= {hdr_abt_busy_s[0], hdr_abort_busy_gth_r};
                    abort_ack_s    <= {abort_ack_s[0],    abort_active_gth};
                end
            end

            wire phy_link_up_sync    = gth_rx_rdy_s[1] && blk_lock_s[1];
            wire pld_drain_busy_sync = pld_drn_busy_s[1];
            wire hdr_abort_busy_sync = hdr_abt_busy_s[1];
            wire abort_ack_sync      = abort_ack_s[1];

            localparam [2:0] RXC_WAIT_LINK     = 3'd0;
            localparam [2:0] RXC_FLUSH_REQ     = 3'd1;
            localparam [2:0] RXC_FLUSH_RTZ     = 3'd2;
            localparam [2:0] RXC_WAIT_DRAIN    = 3'd3;
            localparam [2:0] RXC_RELEASE_ABORT = 3'd4;
            localparam [2:0] RXC_ACTIVE        = 3'd5;

            reg [2:0] rxc_state          = RXC_WAIT_LINK;
            reg [4:0] link_qual_cnt      = 5'd0;
            reg       flush_req_reg      = 1'b0;
            reg       core_flush_reg     = 1'b1;
            reg       pipe_xfer_en_reg   = 1'b0;
            reg       rx_pipe_rdy_reg    = 1'b0;
            reg       fault_rearm_needed = 1'b0;

            always @(posedge clk_logic or negedge rst_n) begin
                if (!rst_n) begin
                    rxc_state          <= RXC_WAIT_LINK;
                    link_qual_cnt      <= 5'd0;
                    flush_req_reg      <= 1'b0;
                    core_flush_reg     <= 1'b1;
                    abort_req_logic    <= 1'b1;
                    pipe_xfer_en_reg   <= 1'b0;
                    rx_pipe_rdy_reg    <= 1'b0;
                    fault_rearm_needed <= 1'b0;
                end else begin
                    case (rxc_state)
                        RXC_WAIT_LINK: begin
                            pipe_xfer_en_reg   <= 1'b0;
                            rx_pipe_rdy_reg    <= 1'b0;
                            flush_req_reg      <= 1'b0;
                            core_flush_reg     <= 1'b1;
                            abort_req_logic    <= 1'b1;
                            fault_rearm_needed <= 1'b0;

                            // Step 1 & 2: Wait for rx0_clk & 64B/66B lock to settle for 16 cycles
                            // AND ensure any prior 4-phase handshake acks are 0 before requesting flush
                            if (!phy_link_up_sync) begin
                                link_qual_cnt <= 5'd0;
                            end else if (!cdc3_flush_ack_w && !cdc4_flush_ack_w && abort_ack_sync) begin
                                if (link_qual_cnt >= 5'd15) begin
                                    link_qual_cnt  <= 5'd0;
                                    flush_req_reg  <= 1'b1;
                                    core_flush_reg <= 1'b1;
                                    rxc_state      <= RXC_FLUSH_REQ;
                                end else begin
                                    link_qual_cnt  <= link_qual_cnt + 5'd1;
                                end
                            end
                        end

                        RXC_FLUSH_REQ: begin
                            // Step 3: Hold flush_req until BOTH CDC3 and CDC4 acknowledge completion.
                            // Additional link drop during flush does NOT re-pulse reset mid-handshake;
                            // if link dropped, re-enter RXC_WAIT_LINK cleanly after RTZ completes.
                            pipe_xfer_en_reg <= 1'b0;
                            rx_pipe_rdy_reg  <= 1'b0;
                            abort_req_logic  <= 1'b1;
                            if (!phy_link_up_sync) begin
                                fault_rearm_needed <= 1'b1;
                                flush_req_reg      <= 1'b0;
                                rxc_state          <= RXC_WAIT_LINK;
                            end else if (cdc3_flush_ack_w && cdc4_flush_ack_w) begin
                                flush_req_reg  <= 1'b0;
                                core_flush_reg <= 1'b0;
                                rxc_state      <= RXC_FLUSH_RTZ;
                            end
                        end

                        RXC_FLUSH_RTZ: begin
                            // Step 4: Return-to-zero completion across all 3 flushed blocks
                            pipe_xfer_en_reg <= 1'b0;
                            rx_pipe_rdy_reg  <= 1'b0;
                            flush_req_reg    <= 1'b0;
                            core_flush_reg   <= 1'b0;
                            if (!phy_link_up_sync || fault_rearm_needed) begin
                                rxc_state <= RXC_WAIT_LINK;
                            end else if (!cdc3_flush_ack_w && !cdc4_flush_ack_w &&
                                         !cdc3_busy_w && !cdc4_busy_w && !core_flush_busy_w) begin
                                rxc_state <= RXC_WAIT_DRAIN;
                            end
                        end

                        RXC_WAIT_DRAIN: begin
                            // Step 5: Wait for any pre-fault verified 477-word payload drain to finish
                            // (gated strictly during recovery so normal overlap is never throttled)
                            if (!phy_link_up_sync) begin
                                rxc_state <= RXC_WAIT_LINK;
                            end else if (!pld_drain_busy_sync) begin
                                abort_req_logic <= 1'b0;
                                rxc_state       <= RXC_RELEASE_ABORT;
                            end
                        end

                        RXC_RELEASE_ABORT: begin
                            // Step 6: Confirm abort_ingress & hdr_abort_busy cleared in clk_gth, then open!
                            if (!phy_link_up_sync) begin
                                abort_req_logic <= 1'b1;
                                rxc_state       <= RXC_WAIT_LINK;
                            end else if (!abort_ack_sync && !hdr_abort_busy_sync) begin
                                pipe_xfer_en_reg <= 1'b1;
                                rx_pipe_rdy_reg  <= 1'b1;
                                rxc_state        <= RXC_ACTIVE;
                            end
                        end

                        RXC_ACTIVE: begin
                            // Active reception: never gate on rx_preamble_locked!
                            if (!phy_link_up_sync) begin
                                pipe_xfer_en_reg <= 1'b0;
                                rx_pipe_rdy_reg  <= 1'b0;
                                core_flush_reg   <= 1'b1;
                                abort_req_logic  <= 1'b1;
                                link_qual_cnt    <= 5'd0;
                                rxc_state        <= RXC_WAIT_LINK;
                            end else begin
                                pipe_xfer_en_reg <= 1'b1;
                                rx_pipe_rdy_reg  <= 1'b1;
                            end
                        end

                        default: rxc_state <= RXC_WAIT_LINK;
                    endcase
                end
            end

            // [Rev S2.1] Export only coordinator FF outputs across domains.
            // The ingress abort expression below remains local to clk_gth.
            assign pipe_xfer_en_w      = pipe_xfer_en_reg;
            assign rx_pipe_xfer_ready  = rx_pipe_rdy_reg;
            assign cdc3_flush_req_w    = flush_req_reg;
            assign core_flush_req_w    = core_flush_reg;
            assign cdc4_flush_req_w    = flush_req_reg;
            assign abort_ingress_gth_w = abort_active_gth || (!gth_rx_ready) || (!rx_block_locked);
            assign eff_eth_tready_w    = m_axis_eth_tready;
        end
    endgenerate

    // Stage 1: CDC 3 (312.5 MHz 32b -> 200.0 MHz 128b)
    rx_gth_logic #(
        .SIM_MODE     (SIM_MODE)
    ) u_cdc_rx_3 (
        .clk_gth      (clk_gth),
        .clk_logic    (clk_logic),
        .rst_n        (rst_n),
        .pipe_xfer_en (pipe_xfer_en_w),
        .flush_req    (cdc3_flush_req_w),
        .flush_ack    (cdc3_flush_ack_w),
        .cdc3_busy    (cdc3_busy_w),
        .en           (rx_fso_valid_in),
        .data_in      (rx_fso_data_in),
        .flag         (core_dv),
        .data_out     (core_data)
    );

    // Stage 2: Baseband FEC Reception Core (200.0 MHz)
    core_rx #(
        .SIM_MODE        (SIM_MODE)
    ) u_core_rx (
        .clk             (clk_logic),
        .rst_n           (rst_n),
        .pipe_flush_req  (core_flush_req_w),
        .core_flush_busy (core_flush_busy_w),
        .en              (core_dv),
        .data_in         (core_data),
        .header_dv       (rs_head_dv),
        .header          (rs_head),
        .payload_dv      (rs_load_dv),
        .payload         (rs_load),
        .link_locked     (rx_preamble_locked)
    );

    // Stage 3: CDC 4 (200.0 MHz 8b Hdr / 64b Pld -> 312.5 MHz 8b Hdr / 32b Pld)
    rx_logic_gth #(
        .SIM_MODE     (SIM_MODE)
    ) u_cdc_rx_4 (
        .clk_gth      (clk_gth),
        .clk_logic    (clk_logic),
        .rst_n        (rst_n),
        .pipe_xfer_en (pipe_xfer_en_w),
        .flush_req    (cdc4_flush_req_w),
        .flush_ack    (cdc4_flush_ack_w),
        .cdc4_busy    (cdc4_busy_w),
        .en_head      (rs_head_dv),
        .en_load      (rs_load_dv),
        .header_in    (rs_head),
        .payload_in   (rs_load),
        .header_dv    (m_axis_hdr_tvalid),
        .header       (m_axis_hdr_tdata),
        .payload_dv   (m_axis_fso_tvalid),
        .payload      (m_axis_fso_tdata)
    );

    // Stage 4: FSO-to-Ethernet Deframer, CRC-16/32 Verifier, ARQ RX Controller & Reorder Buffer
    fso_ethernet_deframer #(
        .SIM_MODE             (SIM_MODE)
    ) u_fso_ethernet_deframer (
        .clk                  (clk_gth),
        .rst_n                (gth_datapath_rst_n),
        .abort_ingress        (abort_ingress_gth_w),
        .pld_drain_busy       (pld_drain_busy_gth_w),
        .hdr_abort_busy       (hdr_abort_busy_gth_w),
        .s_axis_hdr_tvalid    (m_axis_hdr_tvalid),
        .s_axis_hdr_tdata     (m_axis_hdr_tdata),
        .s_axis_fso_tvalid    (m_axis_fso_tvalid),
        .s_axis_fso_tdata     (m_axis_fso_tdata),
        .m_axis_fso_tdata     (deframed_data_tdata),
        .m_axis_fso_tvalid    (deframed_data_tvalid),
        .m_axis_fso_tlast     (deframed_data_tlast),
        .m_axis_fso_tready    (deframed_data_tready),
        .local_fb_rxfn        (local_fb_rxfn_w),
        .local_fb_ack         (local_fb_ack_w),
        .local_fb_ack_valid   (local_fb_ack_valid_w),
        .peer_rxfn_out        (peer_rxfn_w),
        .peer_ack_out         (peer_ack_w),
        .peer_ack_valid_out   (peer_ack_valid_w),
        .hdr_crc_ok           (hdr_crc_ok),
        .pld_crc_ok           (pld_crc_ok),
        .telemetry_crc_events (telemetry_crc_events),
        .rx_txfn              (),
        .rx_frame_type        (),
        .rx_tx_ts             (),
        .rx_fcch_op           (),
        .rx_fcch_pl           (),
        .mgmt_range_meters    (),
        .mgmt_telemetry_valid (),
        .expected_txfn        ()
    );

    // Stage 5: Ethernet Frame Reassembly (Table 2-18) & 8-Byte Preamble Injector
    ethernet_frame_reassembly #(
        .SIM_MODE             (SIM_MODE)
    ) u_ethernet_frame_reassembly (
        .clk                  (clk_gth),
        .rst_n                (gth_datapath_rst_n),
        .s_axis_fso_tdata     (deframed_data_tdata),
        .s_axis_fso_tvalid    (deframed_data_tvalid),
        .s_axis_fso_tlast     (deframed_data_tlast),
        .s_axis_fso_tready    (deframed_data_tready),
        .m_axis_eth_tdata     (m_axis_eth_tdata),
        .m_axis_eth_tvalid    (m_axis_eth_tvalid),
        .m_axis_eth_tlast     (m_axis_eth_tlast),
        .m_axis_eth_tkeep_rem (m_axis_eth_tkeep_rem),
        .m_axis_eth_tready    (eff_eth_tready_w),
        .eg_clean_term_gray   (eg_clean_term_gray),
        .eg_fault_event       (eg_fault_event),
        .eg_epoch_freeze_req  (eg_epoch_freeze_req),
        .eg_epoch_freeze_ack  (eg_epoch_freeze_ack),
        .eg_epoch_final_bin   (eg_epoch_final_bin),
        .eg_transport_rst_req (eg_transport_rst_req),
        .eg_transport_rst_ack (eg_transport_rst_ack),
        .reassembled_pkt_bytes(),
        .reassembled_pkt_cnt  ()
    );

endmodule
