`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Export registered CRC observations and qualify unique MGMT delivery.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : deframer
Description  : Sub-Top Deframer Module.
               Connects the 4 core pillars of the FSO Deframer:
               1. deframer_header    (CRC-16 Check & Header Parser)
               2. deframer_payload   (CRC-32 Check & Store-and-Verify FIFO)
               3. arq_rx_controller  (Control Plane: Selective Repeat ARQ)
               4. frame_demultiplexer(Data Plane: IDLE, MGMT & DATA Reorder)

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top single switch
                 and propagated automatically to deframer_header,
                 deframer_payload, arq_rx_controller, and frame_demultiplexer.
                 * SIM_MODE != 0: Preserves exact baseline Rev 3.1 context
                   forwarding with zero added latency.
                 * SIM_MODE == 0: Clears unverified ingress header latches on
                   abort_ingress (and upon payload consumption), routes atomic
                   commit metadata to arq_rx_controller, locks verified 477-word
                   drain metadata (drain_txfn/drain_ftype) to frame_demultiplexer,
                   couples atomic word-478 DATA commit admission and deferred
                   window-open NAK handshaking between arq_rx_controller and
                   frame_demultiplexer, and keeps u_frame_demultiplexer (Reorder
                   RAM & expected_txfn) strictly under session rst_n.

               Revision History:
               - Rev 1.0 (Initial) : 4-pillar FSO Deframer sub-top integration.
               - Rev 1.1 (2026-10-22 07:01 KST) :
                 1. Updated timescale to 1ns/1ps for project-wide consistency.
                 2. Added combinational bypass on hdr_check_done for ingress 
                    context (ing_hdr_ok, ing_txfn, ing_ftype) so u_arq_rx_controller 
                    and u_deframer_payload see the new frame's TXFN and FRAME_TYPE 
                    on the exact cycle hdr_check_done asserts (zero 1-cycle lag).
                 3. Added dedicated egress context registers (egr_txfn, egr_ftype) 
                    latched on pld_check_done so u_frame_demultiplexer retains 
                    the draining frame's metadata across all 477 words even if 
                    the next frame's header arrives early.
               - Rev 3.1 (2026-10-31 14:15 KST) : [Audit Fix OISL-MGMT-001 (D06) - Trusted-Header NAK, MGMT ACK/NAK & 64-Transaction Duplicate/Stale Window]
                 1. [Fix OISL-MGMT-001 Trusted Header for Feedback]: Enforced that local ARQ
                    feedback (ACK/NAK) and peer header ACK extraction are strictly gated by
                    verified Header CRC-16 ('active_ing_hdr_ok' and 'hdr_crc_ok'). Corrupted
                    headers with untrusted TXFN/RXFN never emit false NAKs or false peer ACKs.
                 2. [Fix OISL-MGMT-001 Complete MGMT Feedback]: Guaranteed that verified MGMT
                    frames ('active_ing_ftype == 2'b10' with 'active_ing_hdr_ok == 1'b1') emit
                    ACK ('local_fb_ack = 1'b1') when 'pld_crc_ok == 1'b1' and NAK ('local_fb_ack = 1'b0')
                    when 'pld_crc_ok == 1'b0', and advance 'non_data_seq_adv' when valid.
                 3. [Fix OISL-MGMT-001 64-Entry MGMT History & Out-of-Window Stale Suppression]:
                    Implemented a 64-transaction MGMT-only received TXFN history table
                    ('mgmt_hist_txfn[0:63]', 'mgmt_hist_valid[0:63]') with modular 16-bit
                    age bounding ('MAX_MGMT_AGE_FRAMES = 16'd24576') and automatic entry
                    aging across 16-bit TXFN wrap-around. Retransmitted duplicate MGMT frames
                    (such as A -> B -> A) re-emit ACK without re-delivering 'mgmt_telemetry_valid',
                    and out-of-window stale MGMT frames ('seq_behind_dist > MAX_MGMT_AGE_FRAMES')
                    are dropped and counted in 'mgmt_stale_drop_cnt'.
                4. Routed the latched ingress header CRC validity ('active_ing_hdr_ok')
                    directly to 'u_arq_rx_controller.hdr_crc_ok' so both 'hdr_check_done'
                    and 'pld_check_done' evaluations inside 'u_arq_rx_controller' always
                    observe the verified header CRC status across the entire 1912-Byte
                    frame duration.
               - Rev 3.2 (2026-11-11 KST) : [Batch 2 Tahap 1B - Atomic Commit Wiring & Verified Drain Metadata Retention]
                 1. Added parameter 'SIM_MODE', input 'abort_ingress', and outputs
                    'pld_drain_busy' and 'hdr_abort_busy', propagating 'SIM_MODE'
                    hierarchically to all modified sub-modules from Grand Top.
                 2. Cleared Class-A ingress header context ('latched_hdr_ok/txfn/ftype')
                    on 'abort_ingress' in 'SIM_MODE == 0' while binding egress
                    demultiplexer metadata ('active_egr_txfn', 'active_egr_ftype')
                    to 'drain_txfn' and 'drain_ftype' across all 477 verified words.
                 3. Added simulation invariant assertions confirming drain metadata
                    stability from Word 0 through 'verified_pld_tlast'.
               - Rev 3.3 (2026-11-12 KST) : [Batch 2 Tahap 5B - Reorder-ACK Data Safety & Deferred-NAK Interconnect]
                 1. Captured Word 0 ('{8'hAB, seq_num[9:0], len[13:0]}') of each
                    incoming unaborted payload burst synchronously with word-478
                    CRC completion ('commit_word0_reg') in 'SIM_MODE == 0'.
                 2. Propagated 'SIM_MODE' and atomic DATA commit metadata
                    ('data_commit_valid', 'data_commit_txfn', 'data_commit_has_ab',
                    'data_commit_seq') to 'u_frame_demultiplexer', and wired
                    'reorder_will_accept', 'reorder_is_dup', and deferred
                    window-open NAK signals ('reorder_oow_nak_*') back to
                    'u_arq_rx_controller' with zero added datapath cycles.
               - Rev F.1 (2026-11-14 KST) : [Candidate F - Static Hardware Commit Source]
                 1. Selected the registered atomic CRC completion bundle
                    permanently in the hardware ARQ receiver connection.
                    pld_check_done remains the sole payload evaluation strobe.
                    Removing the redundant strobe-controlled fallback mux keeps
                    live header/abort logic out of MGMT history comparisons.
                 2. Preserved SIM_MODE fallback, immediate capture abort,
                    committed late-abort behavior, reorder admission, ports,
                    all parameters, and every external transaction cycle.
  - Rev K9.1 (2026-11-18 KST) : [K9 Implementation Candidate]
    Add one coherent hardware ingress register stage using the existing 8-bit
    header and 32-bit payload interfaces. Preserve every port and parameter.
    Retain cycle-exact SIM_MODE bypass, immediate abort priority and registered
    abort-tail cancellation. Align the DATA Word-0 tracker with the CRC input.
    This adds one hardware ingress cycle; routed timing remains unverified.
===========================================================================
*/

module deframer #(
    parameter integer SIM_MODE = 1
)(
    input  wire        clk,
    input  wire        rst_n,

    // Batch 2 Partial-Frame Ingress Abort & Busy Telemetry (SIM_MODE == 0)
    input  wire        abort_ingress,
    output wire        pld_drain_busy,
    output wire        hdr_abort_busy,

    // Inputs from CDC 4 (rx_logic_gth @ 312.5 MHz)
    input  wire        header_dv,
    input  wire [7:0]  header_in,
    input  wire        payload_dv,
    input  wire [31:0] payload_in,

    // In-Order 1908-Byte DATA Output to ethernet_frame_reassembly
    output wire [31:0] m_axis_fso_tdata,
    output wire        m_axis_fso_tvalid,
    output wire        m_axis_fso_tlast,
    input  wire        m_axis_fso_tready,

    // ARQ Feedback Outputs (To Local TX Encoder / ARQ TX Controller)
    output wire [15:0] local_fb_rxfn,
    output wire        local_fb_ack,
    output wire        local_fb_ack_valid,
    output wire [15:0] peer_rxfn_out,
    output wire        peer_ack_out,
    output wire        peer_ack_valid_out,

    // Extracted Header & MGMT Telemetry Outputs
    output wire        hdr_crc_ok,
    output wire        pld_crc_ok,
    output reg  [3:0]  telemetry_crc_events,
    output wire [15:0] rx_txfn,
    output wire [1:0]  rx_frame_type,
    output wire [39:0] rx_tx_ts,
    output wire [3:0]  rx_fcch_op,
    output wire [15:0] rx_fcch_pl,
    output wire [63:0] mgmt_range_meters,
    output wire        mgmt_telemetry_valid,
    output wire [15:0] expected_txfn
);

    // [Rev K9.1] Register the complete ingress bundle in hardware only.
    // Header bytes, payload words and their valid strobes share one clock edge.
    // An immediate abort cancels pending ingress; its registered tail prevents
    // a queued pre-abort beat from resurfacing when the raw abort is released.
    wire [7:0] k9_header_in;
    wire [31:0] k9_payload_in;
    wire k9_header_dv, k9_payload_dv, k9_abort_tail;
    generate
        if (SIM_MODE != 0) begin : gen_k9_sim_ingress_bypass
            assign k9_header_in = header_in;
            assign k9_payload_in = payload_in;
            assign k9_header_dv = header_dv;
            assign k9_payload_dv = payload_dv;
            assign k9_abort_tail = 1'b0;
        end else begin : gen_k9_hw_ingress_boundary
            (* shreg_extract = "no" *) reg [7:0] header_q;
            (* shreg_extract = "no" *) reg [31:0] payload_q;
            (* shreg_extract = "no", max_fanout = 32 *) reg header_valid_q, payload_valid_q;
            reg abort_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    header_q <= 8'd0; payload_q <= 32'd0;
                    header_valid_q <= 1'b0; payload_valid_q <= 1'b0; abort_q <= 1'b0;
                end else begin
                    header_q <= header_in; payload_q <= payload_in;
                    header_valid_q <= header_dv && !abort_ingress;
                    payload_valid_q <= payload_dv && !abort_ingress;
                    abort_q <= abort_ingress;
                end
            end
            assign k9_header_in = header_q;
            assign k9_payload_in = payload_q;
            assign k9_header_dv = header_valid_q;
            assign k9_payload_dv = payload_valid_q;
            assign k9_abort_tail = abort_q;
        end
    endgenerate


    wire        hdr_check_done;
    wire [15:0] rx_rxfn;
    wire        rx_ack;
    wire        rx_ack_valid;
    wire [5:0]  rx_tod_sec;
    wire [2:0]  rx_ts_applies;
    wire [15:0] rx_hdr_crc16;

    wire        raw_pld_drain_busy;
    wire        pld_check_done;
    wire        commit_hdr_ok_w;
    wire [15:0] commit_txfn_w;
    wire [1:0]  commit_ftype_w;
    wire [15:0] drain_txfn_w;
    wire [1:0]  drain_ftype_w;
    wire [31:0] verified_pld_tdata;
    wire        verified_pld_tvalid;
    wire        verified_pld_tlast;

    wire        non_data_seq_adv;
    wire [15:0] non_data_txfn;

    // [Rev 3.3] Atomic DATA Commit Admission & Deferred Window-Open NAK Wires
    wire        data_commit_valid_w;
    wire [15:0] data_commit_txfn_w;
    wire        data_commit_has_ab_w;
    wire [9:0]  data_commit_seq_w;
    wire        reorder_will_accept_w;
    wire        reorder_is_dup_w;
    wire        reorder_oow_nak_valid_w;
    wire [15:0] reorder_oow_nak_txfn_w;
    wire        reorder_oow_nak_accept_w;

    wire        eff_abort_ingress = (SIM_MODE != 0) ? 1'b0 : (abort_ingress || k9_abort_tail);

    // 1. Ingress Header Context (Valid from hdr_check_done through pld_check_done)
    reg         latched_hdr_ok;
    reg  [15:0] latched_txfn;
    reg  [1:0]  latched_ftype;

    // 2. Egress Drain Context (Valid across the 477-word verified_pld_tvalid drain)
    reg  [15:0] egr_txfn;
    reg  [1:0]  egr_ftype;

    wire        active_ing_hdr_ok = hdr_check_done ? hdr_crc_ok    : latched_hdr_ok;
    wire [15:0] active_ing_txfn   = hdr_check_done ? rx_txfn       : latched_txfn;
    wire [1:0]  active_ing_ftype  = hdr_check_done ? rx_frame_type : latched_ftype;

    wire [15:0] active_egr_txfn;
    wire [1:0]  active_egr_ftype;
    wire        commit_ctx_valid_w;

    generate
        if (SIM_MODE != 0) begin : gen_sim_deframer_ctx
            assign active_egr_txfn      = pld_check_done ? active_ing_txfn  : egr_txfn;
            assign active_egr_ftype     = pld_check_done ? active_ing_ftype : egr_ftype;
            assign commit_ctx_valid_w   = 1'b0;
            assign data_commit_valid_w  = 1'b0;
            assign data_commit_txfn_w   = 16'd0;
            assign data_commit_has_ab_w = 1'b0;
            assign data_commit_seq_w    = 10'd0;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    latched_hdr_ok <= 1'b0;
                    latched_txfn   <= 16'd0;
                    latched_ftype  <= 2'd0;
                    egr_txfn       <= 16'd0;
                    egr_ftype      <= 2'd0;
                end else begin
                    if (hdr_check_done) begin
                        latched_hdr_ok <= hdr_crc_ok;
                        latched_txfn   <= rx_txfn;
                        latched_ftype  <= rx_frame_type;
                    end
                    if (pld_check_done) begin
                        egr_txfn  <= active_ing_txfn;
                        egr_ftype <= active_ing_ftype;
                    end
                end
            end
        end else begin : gen_hw_deframer_ctx
            // Isomorphic Word-0 tracker aligned 1-to-1 with fso_crc_32_checker.wr_idx (0..477)
            reg [8:0]  ing_pld_word_idx;
            reg [31:0] ing_word0_reg;
            reg [31:0] commit_word0_reg;
            wire       eff_ing_pld_dv = k9_payload_dv && !eff_abort_ingress;

            // Drive demultiplexer from drain_txfn/drain_ftype across all 477 valid beats
            assign active_egr_txfn      = verified_pld_tvalid ? drain_txfn_w :
                                          ((pld_check_done && pld_crc_ok) ? commit_txfn_w  : egr_txfn);
            assign active_egr_ftype     = verified_pld_tvalid ? drain_ftype_w :
                                          ((pld_check_done && pld_crc_ok) ? commit_ftype_w : egr_ftype);
            // [Rev F.1] This signal selects the metadata source; it does not
            // launch an evaluation. u_arq_rx_controller consumes this bundle
            // only when pld_check_done is asserted by the registered CRC checker.
            // Thus aborted captures still produce no decision, while a late
            // abort cannot replace a committed frame with live header context.
            assign commit_ctx_valid_w   = 1'b1;

            // Asserts on the exact cycle pld_check_done evaluates a CRC-verified DATA frame
            assign data_commit_valid_w  = pld_check_done && pld_crc_ok &&
                                          commit_hdr_ok_w && (commit_ftype_w == 2'b01);
            assign data_commit_txfn_w   = commit_txfn_w;
            assign data_commit_has_ab_w = (commit_word0_reg[31:24] == 8'hAB);
            assign data_commit_seq_w    = commit_word0_reg[23:14];

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    latched_hdr_ok   <= 1'b0;
                    latched_txfn     <= 16'd0;
                    latched_ftype    <= 2'd0;
                    egr_txfn         <= 16'd0;
                    egr_ftype        <= 2'd0;
                    ing_pld_word_idx <= 9'd0;
                    ing_word0_reg    <= 32'd0;
                    commit_word0_reg <= 32'd0;
                end else begin
                    if (eff_ing_pld_dv) begin
                        if (ing_pld_word_idx == 9'd0) begin
                            ing_word0_reg    <= k9_payload_in;
                            ing_pld_word_idx <= 9'd1;
                        end else if (ing_pld_word_idx < 9'd477) begin
                            ing_pld_word_idx <= ing_pld_word_idx + 9'd1;
                        end else begin
                            commit_word0_reg <= ing_word0_reg;
                            ing_pld_word_idx <= 9'd0;
                        end
                    end else begin
                        ing_pld_word_idx <= 9'd0;
                    end

                    if (eff_abort_ingress) begin
                        latched_hdr_ok <= 1'b0;
                        latched_txfn   <= 16'd0;
                        latched_ftype  <= 2'd0;
                    end else if (hdr_check_done) begin
                        latched_hdr_ok <= hdr_crc_ok;
                        latched_txfn   <= rx_txfn;
                        latched_ftype  <= rx_frame_type;
                    end else if (pld_check_done) begin
                        // Prevent stale header validity from validating a headerless burst
                        latched_hdr_ok <= 1'b0;
                    end

                    // Egress context is updated ONLY on verified commits (never cleared by abort)
                    if (pld_check_done && pld_crc_ok) begin
                        egr_txfn  <= commit_txfn_w;
                        egr_ftype <= commit_ftype_w;
                    end
                end
            end
        end
    endgenerate

    // 1. Header Deframer
    deframer_header #(
        .SIM_MODE       (SIM_MODE)
    ) u_deframer_header (
        .clk            (clk),
        .rst_n          (rst_n),
        .abort_ingress  (eff_abort_ingress),
        .header_dv      (k9_header_dv),
        .header_in      (k9_header_in),
        .hdr_abort_busy (hdr_abort_busy),
        .hdr_check_done (hdr_check_done),
        .hdr_crc_ok     (hdr_crc_ok),
        .rx_txfn        (rx_txfn),
        .rx_rxfn        (rx_rxfn),
        .rx_ack         (rx_ack),
        .rx_ack_valid   (rx_ack_valid),
        .rx_frame_type  (rx_frame_type),
        .rx_tx_ts       (rx_tx_ts),
        .rx_tod_sec     (rx_tod_sec),
        .rx_ts_applies  (rx_ts_applies),
        .rx_fcch_op     (rx_fcch_op),
        .rx_fcch_pl     (rx_fcch_pl),
        .rx_hdr_crc16   (rx_hdr_crc16)
    );

    // 2. Payload Deframer
    deframer_payload #(
        .SIM_MODE          (SIM_MODE)
    ) u_deframer_payload (
        .clk               (clk),
        .rst_n             (rst_n),
        .abort_capture     (eff_abort_ingress),
        .payload_dv        (k9_payload_dv),
        .payload_in        (k9_payload_in),
        .hdr_crc_ok        (active_ing_hdr_ok),
        .rx_txfn           (active_ing_txfn),
        .rx_frame_type     (active_ing_ftype),
        .pld_check_done    (pld_check_done),
        .pld_crc_ok        (pld_crc_ok),
        .commit_hdr_ok     (commit_hdr_ok_w),
        .commit_txfn       (commit_txfn_w),
        .commit_ftype      (commit_ftype_w),
        .drain_txfn        (drain_txfn_w),
        .drain_ftype       (drain_ftype_w),
        .pld_drain_busy    (raw_pld_drain_busy),
        .m_axis_pld_tdata  (verified_pld_tdata),
        .m_axis_pld_tvalid (verified_pld_tvalid),
        .m_axis_pld_tlast  (verified_pld_tlast)
    );

    // The controller samples acceptance/duplicate for this SAME completion.
    // Shift both its event stream and the verified drain, including its address.
    // The return NAK ready/valid and ordered stream ready remain local handshakes.
    wire rx2_abort;
    wire rx2_hdr_done;
    wire rx2_hdr_ok;
    wire [15:0] rx2_hdr_txfn;
    wire [1:0] rx2_hdr_ftype;
    wire [15:0] rx2_peer_rxfn;
    wire rx2_peer_ack;
    wire rx2_peer_valid;
    wire rx2_done;
    wire rx2_crc_ok;
    wire rx2_commit_hdr_ok;
    wire [1:0] rx2_commit_ftype;
    wire [15:0] rx2_commit_txfn;
    wire rx2_data_commit;
    wire rx2_has_ab;
    wire [9:0] rx2_sequence;
    wire rx2_valid;
    wire rx2_last;
    wire [31:0] rx2_data;
    wire [1:0] rx2_ftype;
    wire [15:0] rx2_txfn;
    generate
        if (SIM_MODE == 0) begin : gen_rx2_ingress
            (* shreg_extract = "no" *) reg [38:0] control_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) control_q <= 39'd0;
                else control_q <= {
                    eff_abort_ingress, hdr_check_done, active_ing_hdr_ok,
                    active_ing_txfn, active_ing_ftype, rx_rxfn,
                    rx_ack, rx_ack_valid};
            end
            assign {
                rx2_abort, rx2_hdr_done, rx2_hdr_ok,
                rx2_hdr_txfn, rx2_hdr_ftype, rx2_peer_rxfn,
                rx2_peer_ack, rx2_peer_valid} = control_q;
            (* shreg_extract = "no" *) reg [32:0] commit_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) commit_q <= 33'd0;
                else commit_q <= {
                    pld_check_done, pld_crc_ok, commit_hdr_ok_w,
                    commit_ftype_w, commit_txfn_w, data_commit_valid_w,
                    data_commit_has_ab_w, data_commit_seq_w};
            end
            assign {
                rx2_done, rx2_crc_ok, rx2_commit_hdr_ok,
                rx2_commit_ftype, rx2_commit_txfn, rx2_data_commit,
                rx2_has_ab, rx2_sequence} = commit_q;
            (* shreg_extract = "no" *) reg [51:0] drain_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) drain_q <= 52'd0;
                else drain_q <= {
                    verified_pld_tvalid, verified_pld_tlast, verified_pld_tdata,
                    active_egr_ftype, active_egr_txfn};
            end
            assign {
                rx2_valid, rx2_last, rx2_data,
                rx2_ftype, rx2_txfn} = drain_q;
            assign pld_drain_busy = raw_pld_drain_busy || rx2_valid;
        end else begin : gen_rx2_sim_bypass
            assign rx2_abort = eff_abort_ingress;
            assign rx2_hdr_done = hdr_check_done;
            assign rx2_hdr_ok = active_ing_hdr_ok;
            assign rx2_hdr_txfn = active_ing_txfn;
            assign rx2_hdr_ftype = active_ing_ftype;
            assign rx2_peer_rxfn = rx_rxfn;
            assign rx2_peer_ack = rx_ack;
            assign rx2_peer_valid = rx_ack_valid;
            assign rx2_done = pld_check_done;
            assign rx2_crc_ok = pld_crc_ok;
            assign rx2_commit_hdr_ok = commit_hdr_ok_w;
            assign rx2_commit_ftype = commit_ftype_w;
            assign rx2_commit_txfn = commit_txfn_w;
            assign rx2_data_commit = data_commit_valid_w;
            assign rx2_has_ab = data_commit_has_ab_w;
            assign rx2_sequence = data_commit_seq_w;
            assign rx2_valid = verified_pld_tvalid;
            assign rx2_last = verified_pld_tlast;
            assign rx2_data = verified_pld_tdata;
            assign rx2_ftype = active_egr_ftype;
            assign rx2_txfn = active_egr_txfn;
            assign pld_drain_busy = raw_pld_drain_busy;
        end
    endgenerate

    // The event qualifiers terminate in local observation registers.
    wire telemetry_data_crc = rx2_done && rx2_commit_hdr_ok && (rx2_commit_ftype == 2'b01);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            telemetry_crc_events <= 4'd0;
        else
            telemetry_crc_events <= {
                telemetry_data_crc && !rx2_crc_ok, telemetry_data_crc,
                rx2_hdr_done && !rx2_hdr_ok, rx2_hdr_done
            };
    end

    wire mgmt_extract_enable;

    // 3. Control Plane: Selective Repeat ARQ RX Controller
    arq_rx_controller #(
        .SIM_MODE               (SIM_MODE)
    ) u_arq_rx_controller (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .abort_ingress          (rx2_abort),
        .commit_ctx_valid       (commit_ctx_valid_w),
        .commit_hdr_ok          (rx2_commit_hdr_ok),
        .commit_txfn            (rx2_commit_txfn),
        .commit_ftype           (rx2_commit_ftype),
        .reorder_will_accept    (reorder_will_accept_w),
        .reorder_is_dup         (reorder_is_dup_w),
        .reorder_oow_nak_valid  (reorder_oow_nak_valid_w),
        .reorder_oow_nak_txfn   (reorder_oow_nak_txfn_w),
        .reorder_oow_nak_accept (reorder_oow_nak_accept_w),
        .hdr_check_done         (rx2_hdr_done),
        .hdr_crc_ok             (rx2_hdr_ok),
        .rx_txfn                (rx2_hdr_txfn),
        .rx_rxfn                (rx2_peer_rxfn),
        .rx_ack                 (rx2_peer_ack),
        .rx_ack_valid           (rx2_peer_valid),
        .rx_frame_type          (rx2_hdr_ftype),
        .pld_check_done         (rx2_done),
        .pld_crc_ok             (rx2_crc_ok),
        .peer_rxfn_out          (peer_rxfn_out),
        .peer_ack_out           (peer_ack_out),
        .peer_ack_valid_out     (peer_ack_valid_out),
        .local_fb_rxfn          (local_fb_rxfn),
        .local_fb_ack           (local_fb_ack),
        .local_fb_ack_valid     (local_fb_ack_valid),
        .non_data_seq_adv       (non_data_seq_adv),
        .non_data_txfn          (non_data_txfn),
        .ack_sent_cnt           (),
        .nak_sent_cnt           (),
        .mgmt_extract_enable    (mgmt_extract_enable)
    );

    // 4. Data Plane: Frame Demultiplexer & Selective Repeat Reorder Buffer
    //    Retained strictly under session rst_n (never flushed on optical link faults)
    frame_demultiplexer #(
        .SIM_MODE               (SIM_MODE),
        .FILTER_MGMT_DUPLICATES (1)
    ) u_frame_demultiplexer (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .s_axis_pld_tdata       (rx2_data),
        .s_axis_pld_tvalid      (rx2_valid),
        .s_axis_pld_tlast       (rx2_last),
        .rx_frame_type          (rx2_ftype),
        .rx_txfn                (rx2_txfn),
        .non_data_seq_adv       (non_data_seq_adv),
        .non_data_txfn          (non_data_txfn),
        .mgmt_extract_enable    (mgmt_extract_enable),
        .data_commit_valid      (rx2_data_commit),
        .data_commit_txfn       ((SIM_MODE == 0) ? rx2_commit_txfn : data_commit_txfn_w),
        .data_commit_has_ab     (rx2_has_ab),
        .data_commit_seq        (rx2_sequence),
        .reorder_will_accept    (reorder_will_accept_w),
        .reorder_is_dup         (reorder_is_dup_w),
        .reorder_oow_nak_valid  (reorder_oow_nak_valid_w),
        .reorder_oow_nak_txfn   (reorder_oow_nak_txfn_w),
        .reorder_oow_nak_accept (reorder_oow_nak_accept_w),
        .m_axis_data_tdata      (m_axis_fso_tdata),
        .m_axis_data_tvalid     (m_axis_fso_tvalid),
        .m_axis_data_tlast      (m_axis_fso_tlast),
        .m_axis_data_tready     (m_axis_fso_tready),
        .mgmt_rx_phy_ts_sec     (),
        .mgmt_rx_phy_ts_picosec (),
        .mgmt_tx_phy_ts_sec     (),
        .mgmt_tx_phy_ts_picosec (),
        .mgmt_range_meters      (mgmt_range_meters),
        .mgmt_range_ts_sec      (),
        .mgmt_range_ts_picosec  (),
        .mgmt_ts_valid          (),
        .mgmt_telemetry_valid   (mgmt_telemetry_valid),
        .expected_txfn          (expected_txfn),
        .idle_frame_cnt         (),
        .mgmt_frame_cnt         ()
    );

    // =======================================================
    // SIMULATION-ONLY VERIFIED DRAIN METADATA INVARIANT CHECK
    // Confirms active_egr_txfn/ftype never mutate mid-drain (words 0..476)
    // =======================================================
    // synthesis translate_off
    reg        sim_drain_in_prog = 1'b0;
    reg [15:0] sim_locked_txfn   = 16'd0;
    reg [1:0]  sim_locked_ftype  = 2'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sim_drain_in_prog <= 1'b0;
            sim_locked_txfn   <= 16'd0;
            sim_locked_ftype  <= 2'd0;
        end else if (verified_pld_tvalid === 1'b1) begin
            if (!sim_drain_in_prog) begin
                sim_locked_txfn   <= active_egr_txfn;
                sim_locked_ftype  <= active_egr_ftype;
                sim_drain_in_prog <= !verified_pld_tlast;
            end else begin
                if ((active_egr_txfn !== sim_locked_txfn) ||
                    (active_egr_ftype !== sim_locked_ftype)) begin
                    $fatal(1, "[DEFRAMER METADATA VIOLATION] Verified drain metadata mutated mid-burst! Expected TXFN=%0d/Type=%0d, got TXFN=%0d/Type=%0d",
                           sim_locked_txfn, sim_locked_ftype, active_egr_txfn, active_egr_ftype);
                end
                if (verified_pld_tlast)
                    sim_drain_in_prog <= 1'b0;
            end
        end
    end
    // synthesis translate_on

endmodule
