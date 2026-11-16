`timescale 1ns / 100ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : arq_rx_controller
Description  : Selective Repeat ARQ Receiver Controller (Control Plane).

               KEY OPERATIONS:
               1. Peer Feedback Forwarding (To Local arq_tx_controller):
                  When a valid FSO Header arrives (hdr_crc_ok == 1) with 
                  rx_ack_valid == 1, forwards (rx_rxfn, rx_ack, rx_ack_valid)
                  to the local transmitter so ACKed frames are deleted from 
                  TX DDR4 RAM and NAKed frames are immediately retransmitted.
               2. Local RX CRC-32 Decision & ACK/NAK Generation:
                  Upon completion of the 1912-Byte Payload CRC-32 check 
                  (pld_check_done == 1):
                  - For DATA frames (rx_frame_type == 2'b01):
                    Generates ACK (local_fb_ack = 1) if pld_crc_ok == 1 and
                    storage/duplicate status is confirmed, or NAK (local_fb_ack = 0)
                    if pld_crc_ok == 0, with local_fb_rxfn = rx_txfn.
                  - For IDLE (2'b00) or MGMT (2'b10) frames:
                    Asserts non_data_seq_adv so the Selective Repeat Reorder 
                    Buffer advances its expected sequence pointer past the 
                    non-data frame number without stalling.

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top single switch.
                 * SIM_MODE != 0 (Standalone Simulation Mode): Hard-bypasses
                   abort_ingress, atomic commit override, and reorder window
                   admission gating so cycle behavior and unit-test fallback
                   match Rev 3.1 identically.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Clears only
                   unverified transient ingress header context on abort_ingress
                   while retaining the 64-entry MGMT history table, sequence
                   anchor, and committed feedback; evaluates pld_check_done
                   using the atomic commit metadata bundle locked at word 478;
                   enforces the Reorder-ACK Data Safety Contract by emitting
                   DATA ACK(1) strictly when 'reorder_will_accept ||
                   reorder_is_dup' is true; and emits deferred NAK(0) via
                   'reorder_oow_nak_*' as soon as the 16-slot reorder window
                   opens for a previously held out-of-window DATA frame.

Revision History:
  - Rev K.3 (2026-11-16 KST) : [Independent Idle / Deferred-NAK Feedback]
    Select the complete idle/OOW outcome outside the DATA-ACK alternative
    selector. Payload-done retains priority, including invalid-header hold;
    all feedback/counters/history update on the same edge. No FF, interface,
    parameter or latency is added. Four-state procedural behavior is retained.
    Physical D/CE mapping and timing require the new Vivado build.
  - Rev 1.0 (Initial) : Selective Repeat ARQ Receiver Control Plane.
  - Rev 3.1 (2026-10-31 14:25 KST) : [Audit Fix OISL-MGMT-001 (D06) - MGMT ACK/NAK, Trusted Header Gating & Age Window]
    1. [Fix OISL-MGMT-001 Complete MGMT Feedback]: Extended local Payload CRC-32
       feedback generation to cover MGMT frames ('eff_ftype == 2'b10'). Verified
       MGMT frames with 'pld_crc_ok == 1'b1' emit ACK ('local_fb_ack = 1'b1',
       incrementing 'ack_sent_cnt') while asserting 'non_data_seq_adv = 1'b1'.
       MGMT frames with verified Header CRC-16 ('eff_hdr_ok == 1'b1') but failed
       Payload CRC-32 ('pld_crc_ok == 1'b0') emit NAK ('local_fb_ack = 1'b0',
       incrementing 'nak_sent_cnt') without advancing 'non_data_seq_adv'.
    2. [Fix OISL-MGMT-001 Trusted Header Identity]: Added internal header context
       registers ('hdr_ctx_valid', 'hdr_ok_latched', 'txfn_latched', 'ftype_latched')
       captured on 'hdr_check_done' (with transparent combinational fallback for
       single-cycle unit tests) so corrupted headers ('!eff_hdr_ok') with untrusted
       TXFN never trigger false NAKs or false sequence advancements.
    3. [Fix OISL-MGMT-001 64-Entry MGMT History & Out-of-Window Stale Protection]:
       Tracked the last 64 valid MGMT transactions ('mgmt_hist_txfn[0:63]') with
       modular 16-bit sequence age bounding ('MAX_MGMT_AGE_FRAMES = 16'd24576').
       Duplicate in-window MGMT retransmissions (e.g., A -> B -> A) re-emit ACK to
       free the transmitter tracker, whereas stale out-of-window MGMT frames are
       ignored without corrupting sequence tracking across 16-bit TXFN wrap-around.
  - Rev 3.2 (2026-11-11 KST) : [Batch 2 Tahap 1B - Transient Header Abort vs. Persistent MGMT State & Atomic Commit]
    1. Added parameter 'SIM_MODE' and inputs 'abort_ingress', 'commit_ctx_valid',
       'commit_hdr_ok', 'commit_txfn', and 'commit_ftype'.
    2. Separated Class-A transient frame header context ('hdr_ctx_valid',
       'hdr_ok_latched', 'txfn_latched', 'ftype_latched', cleared on 'abort_ingress')
       from Class-B persistent protocol state ('mgmt_hist_valid/txfn', 'mgmt_hist_wr_ptr',
       'seq_anchor_valid', 'highest_rx_txfn', 'ack_sent_cnt', 'nak_sent_cnt', retained
       strictly under session 'rst_n').
    3. Bound payload check evaluation ('eval_hdr_ok', 'eval_txfn', 'eval_ftype',
       including MGMT duplicate/stale window comparisons) to the atomic commit bundle
       when 'commit_ctx_valid == 1'b1' so an 'abort_ingress' arriving on the cycle
       after word-478 commit never strips metadata from an already-accepted frame.
  - Rev 3.3 (2026-11-12 KST) : [Batch 2 Tahap 5B - Reorder-Backed DATA ACK Gate & Deferred Window-Open NAK]
    1. Qualified verified DATA ('eval_ftype == 2'b01 && pld_crc_ok') ACK(1)
       generation in 'SIM_MODE == 0' with '(reorder_will_accept || reorder_is_dup)'
       so out-of-window DATA frames that cannot be buffered in reorder RAM never
       emit false ACK(1) or prematurely delete transmitter retransmission slots,
       while legitimate duplicates still re-emit ACK(1) cleanly.
    2. Added 'reorder_oow_nak_valid/txfn/accept' arbitration on idle feedback
       cycles ('!pld_check_done') so any out-of-window DATA transaction held
       behind a missing predecessor receives a clean NAK(0) immediately once
       the 16-slot reorder window advances to include it.
    3. Added diagnostic counter 'oow_ack_suppressed_cnt' tracking suppressed
       out-of-window DATA ACKs while preserving 100% baseline behavior when
       'SIM_MODE != 0'.
  - Rev F.1 (2026-11-14 KST) : [Candidate F - Committed Metadata Comparison Cone]
    1. Expressed MGMT staleness with the existing forward modular distance and
       the constant modular complement of MAX_MGMT_AGE_FRAMES. This removes a
       second subtract/compare chain without changing the inclusive age boundary.
    2. Made all 64 history equality checks explicitly parallel before the
       reduction OR. History capacity, entry ownership, duplicate handling,
       sequence advancement, ACK/NAK arbitration, and interface latency are
       unchanged. This is a structural timing candidate, not timing closure.
  - Rev G.1 (2026-11-15 KST) : [Candidate G - Forwarded History Payload Commit]
    1. Separated the qualified logical history insertion from its physical
       16-bit payload-array write. One pending record forwards the newest value
       to every duplicate/age lookup until the next edge stores it locally.
    2. Retained the original 64 logical entries, valid-bit eviction/insertion
       priority, write-pointer advancement, asynchronous reset and all external
       output cycles. The pending record duplicates one owned table entry and
       does not increase history capacity or accept another transaction.
    3. Replaced the late shared payload-array enable with constant-index local
       writes driven by registered metadata. Added 23 redundant control/data
       bits; no interface, parameter, protocol constant or latency was changed.
       Physical timing improvement remains subject to Vivado implementation.
  - Rev H.1 (2026-11-15 KST) : [Candidate H - Local Speculative History Validity]
    1. Precomputed each history valid bit for both possible DATA-admission
       outcomes. The late reorder acceptance selects completed local next-state
       values instead of entering the age-eviction and insertion-priority cone.
    2. Retained insertion-over-eviction priority, pending-payload forwarding,
       unknown-input procedural semantics, and every externally visible cycle.
       No clocked state, history entry, parameter, port or protocol value was added.
       Routed timing improvement requires a new Vivado implementation result.
  - Rev I.1 (2026-11-15 KST) : [Candidate I - Same-Cycle Modular Age Decomposition]
    1. Replaced each 16-bit modular history-age subtraction with a three-bit
       page difference and one shared ordering comparison on the lower 13 bits.
       The identity is exact for the frozen inclusive 16'h6000 age limit and
       preserves rollover, pending-entry forwarding and direct-commit behavior.
    2. Preserved the original unknown-input arithmetic semantics: an unknown
       TXFN produces an unknown age predicate, which the existing procedural
       qualification does not accept. No header preparation interval is assumed.
    3. Removed KEEP attributes from the combinational validity alternatives so
       synthesis may absorb and replicate their logic. Preserved insertion-over-
       eviction priority and every state/output update edge. No ports, parameters,
       history entries or clocked state were added. Physical timing is unverified
       until a new routed Vivado result is available.
  - Rev K.1 (2026-11-15 KST) : [Candidate K - Local Final Admission Selection]
    1. Factored each history update into a completed local base and a DATA-only
       kill condition. The late reorder ACK participates only in their final
       selection; insertion retains priority over expiry on the same edge.
    2. Completed both next values of highest_rx_txfn and seq_anchor_valid before
       selecting the late ACK outcome. Retained direct atomic commits without
       a header preparation pulse, pending-history forwarding and all counters.
    3. Applied narrow preservation only to completed local history/anchor
       results and disabled enable extraction on the anchor state. No global
       ACK/TXFN preservation, new clocked state, ports or latency was added.
       Physical mapping and timing remain subject to a new Vivado build.
===========================================================================
*/

module arq_rx_controller #(
    parameter integer SIM_MODE = 1
)(
    input  wire        clk,
    input  wire        rst_n,

    // Batch 2 Partial-Frame Ingress Abort & Atomic Commit Context (SIM_MODE == 0)
    input  wire        abort_ingress,
    input  wire        commit_ctx_valid,
    input  wire        commit_hdr_ok,
    input  wire [15:0] commit_txfn,
    input  wire [1:0]  commit_ftype,

    // Batch 2 Tahap 5B Reorder Admission & Deferred Window-Open NAK Interface (SIM_MODE == 0)
    input  wire        reorder_will_accept,
    input  wire        reorder_is_dup,
    input  wire        reorder_oow_nak_valid,
    input  wire [15:0] reorder_oow_nak_txfn,
    output wire        reorder_oow_nak_accept,

    // Inputs from deframer_header
    input  wire        hdr_check_done,
    input  wire        hdr_crc_ok,
    input  wire [15:0] rx_txfn,
    input  wire [15:0] rx_rxfn,
    input  wire        rx_ack,
    input  wire        rx_ack_valid,
    input  wire [1:0]  rx_frame_type,

    // Inputs from deframer_payload
    input  wire        pld_check_done,
    input  wire        pld_crc_ok,

    // Output 1: Peer ARQ Feedback (Forwarded to Local TX arq_tx_controller)
    output reg  [15:0] peer_rxfn_out,
    output reg         peer_ack_out,
    output reg         peer_ack_valid_out,

    // Output 2: Local RX ACK/NAK Feedback (To Local TX Header Generator)
    output reg  [15:0] local_fb_rxfn,
    output reg         local_fb_ack,
    output reg         local_fb_ack_valid,

    // Output 3: Control Commands to Selective Repeat Reorder Buffer
    output reg         non_data_seq_adv,
    output reg  [15:0] non_data_txfn,
    output reg  [15:0] ack_sent_cnt,
    output reg  [15:0] nak_sent_cnt
);

    // =======================================================
    // [Rev 3.1 - Fix OISL-MGMT-001] HEADER CONTEXT LATCH & 64-ENTRY MGMT WINDOW
    // Preserves Header CRC-16, TXFN, and Frame Type from hdr_check_done to
    // pld_check_done while remaining 100% compatible with direct pld_check_done tests.
    // =======================================================
    localparam [15:0] MAX_MGMT_AGE_FRAMES = 16'd24576; // Exceeds (5+1)*4080 = 24,480 max ARQ lifetime

    reg        hdr_ctx_valid;
    reg        hdr_ok_latched;
    reg [15:0] txfn_latched;
    reg [1:0]  ftype_latched;

    wire        eff_abort_ingress;
    wire        use_atomic_commit;
    wire        eff_data_ack_ok;
    wire        eff_oow_nak_fire;

    generate
        if (SIM_MODE != 0) begin : gen_sim_ctrl_passthru
            assign eff_abort_ingress      = 1'b0;
            assign use_atomic_commit      = 1'b0;
            assign eff_data_ack_ok        = 1'b1;
            assign eff_oow_nak_fire       = 1'b0;
            assign reorder_oow_nak_accept = 1'b0;
        end else begin : gen_hw_ctrl_atomic
            assign eff_abort_ingress = abort_ingress;
            assign use_atomic_commit = commit_ctx_valid;
`ifdef SYNTHESIS
            assign eff_data_ack_ok  = reorder_will_accept || reorder_is_dup;
            assign eff_oow_nak_fire = (!pld_check_done) && reorder_oow_nak_valid;
`else
            assign eff_data_ack_ok  = (reorder_will_accept === 1'b1) || (reorder_is_dup === 1'b1);
            assign eff_oow_nak_fire = (!pld_check_done) && (reorder_oow_nak_valid === 1'b1);
`endif
            assign reorder_oow_nak_accept = eff_oow_nak_fire;
        end
    endgenerate

    wire        eff_hdr_check_done = hdr_check_done && !eff_abort_ingress;

    wire        eff_hdr_ok  = eff_hdr_check_done ? hdr_crc_ok    : (hdr_ctx_valid ? hdr_ok_latched : hdr_crc_ok);
    wire [15:0] eff_txfn    = eff_hdr_check_done ? rx_txfn       : (hdr_ctx_valid ? txfn_latched   : rx_txfn);
    wire [1:0]  eff_ftype   = eff_hdr_check_done ? rx_frame_type : (hdr_ctx_valid ? ftype_latched  : rx_frame_type);

    // [Rev 3.2] Atomic commit metadata takes precedence on pld_check_done in SIM_MODE == 0
    // so an abort_ingress asserting after word-478 commit cannot corrupt TXFN/ftype/hdr_ok.
    wire        eval_hdr_ok = use_atomic_commit ? commit_hdr_ok : eff_hdr_ok;
    wire [15:0] eval_txfn   = use_atomic_commit ? commit_txfn   : eff_txfn;
    wire [1:0]  eval_ftype  = use_atomic_commit ? commit_ftype  : eff_ftype;

    reg        mgmt_hist_valid [0:63];
    reg [15:0] mgmt_hist_txfn  [0:63];
    reg [5:0]  mgmt_hist_wr_ptr;
    // [Rev K.1] Keep the late admission choice on D, not a shared CE cone.
    (* extract_enable = "no" *) reg        seq_anchor_valid;
    (* extract_enable = "no" *) reg [15:0] highest_rx_txfn;
    reg [15:0] oow_ack_suppressed_cnt; // [Rev 3.3] Counts suppressed out-of-window DATA ACKs

    // [Rev G.1] A logical insertion is visible immediately through forwarding;
    // its physical table payload is written on the following edge. The valid
    // table and pointer remain governed by the original transaction process.
    // This record is a coherent duplicate, never a 65th history entry.
    reg        mgmt_hist_pending_valid;
    reg [5:0]  mgmt_hist_pending_index;
    reg [15:0] mgmt_hist_pending_txfn;
    wire [15:0] mgmt_hist_logical_txfn [0:63];
    reg        mgmt_hist_insert_event;
    // [Rev H.1] Declare associative results before their event consumers.
    wire       mgmt_is_stale;
    wire       mgmt_is_dup_hit;

    // Preserve the original nested procedural-if treatment of unknown inputs.
    // In particular, a DATA branch must not be mistaken for a MGMT insertion.
    always @(*) begin
        mgmt_hist_insert_event = 1'b0;
        if (pld_check_done) begin
            if (!eval_hdr_ok) begin
                mgmt_hist_insert_event = 1'b0;
            end else if (eval_ftype == 2'b01) begin
                mgmt_hist_insert_event = 1'b0;
            end else if (eval_ftype == 2'b10) begin
                if (!mgmt_is_stale) begin
                    if (pld_crc_ok) begin
                        if (!mgmt_is_dup_hit)
                            mgmt_hist_insert_event = 1'b1;
                    end
                end
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mgmt_hist_pending_valid <= 1'b0;
            mgmt_hist_pending_index <= 6'd0;
            mgmt_hist_pending_txfn  <= 16'd0;
        end else begin
            // Payload/address capture does not wait for the late associative
            // duplicate result. Only the one-bit logical ownership flag does.
            mgmt_hist_pending_valid <= mgmt_hist_insert_event;
            mgmt_hist_pending_index <= mgmt_hist_wr_ptr;
            mgmt_hist_pending_txfn  <= eval_txfn;
        end
    end

    genvar mh_store;
    generate
        for (mh_store = 0; mh_store < 64; mh_store = mh_store + 1) begin : gen_mgmt_history_store
            reg [15:0] logical_value;
            always @(*) begin
                logical_value = mgmt_hist_txfn[mh_store];
                if (mgmt_hist_pending_valid && (mgmt_hist_pending_index == mh_store))
                    logical_value = mgmt_hist_pending_txfn;
            end
            assign mgmt_hist_logical_txfn[mh_store] = logical_value;
            // A physical commit never changes validity: eviction may already
            // have invalidated this same entry on the current transaction.
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    mgmt_hist_txfn[mh_store] <= 16'd0;
                else if (mgmt_hist_pending_valid && (mgmt_hist_pending_index == mh_store))
                    mgmt_hist_txfn[mh_store] <= mgmt_hist_pending_txfn;
            end
        end
    endgenerate

    wire [15:0] seq_ahead_dist  = eval_txfn - highest_rx_txfn;
    wire [15:0] seq_behind_dist = highest_rx_txfn - eval_txfn;
    wire        is_forward_seq  = (!seq_anchor_valid) || (seq_ahead_dist < 16'h8000);
    wire        is_past_seq     = seq_anchor_valid && (seq_ahead_dist >= 16'h8000);
    // [Rev F.1] For a past sequence, behind = -ahead modulo 2^16.
    // The frozen age limit is below half the sequence space. Therefore
    // behind > MAX_MGMT_AGE_FRAMES is exactly ahead < -MAX_MGMT_AGE_FRAMES.
    // Equality remains admissible. Keep seq_behind_dist as a diagnostic alias;
    // the decision now shares seq_ahead_dist with the forward-sequence test.
    wire [15:0] mgmt_stale_ahead_limit = 16'd0 - MAX_MGMT_AGE_FRAMES;
    assign      mgmt_is_stale = is_past_seq &&
                               (seq_ahead_dist < mgmt_stale_ahead_limit);

    // [Rev F.1] A parallel equality bank and explicit reduction have no entry
    // priority. The table write pointer and eviction/write ordering are retained.
    reg  [63:0] mgmt_hist_match;
    assign      mgmt_is_dup_hit = |mgmt_hist_match;
    reg  [63:0] mgmt_hist_age_expired;
    // [Rev I.1] Let x-h = 8192*d_hi + (x_lo-h_lo), modulo 65536,
    // where d_hi is the three-bit difference before the low-part borrow.
    // For K = 16'h6000 = 3*8192, the age exceeds K exactly when:
    //   d_hi > 3, or d_hi == 3 with x_lo > h_lo,
    //   or d_hi == 0 with x_lo < h_lo (modular underflow).
    // The lower comparison is shared by the two boundary cases. This keeps
    // the decision on its original edge without 64 full-width subtractors.
    // The case statement preserves arithmetic X/Z propagation and becomes a
    // don't-care qualification for binary synthesis, not a timing exception.
    function mgmt_age_exceeds_limit;
        input [15:0] current_txfn;
        input [15:0] history_txfn;
        reg [2:0] page_delta;
        reg       low_equal;
        reg       low_less;
        begin
            page_delta = current_txfn[15:13] - history_txfn[15:13];
            low_equal = (current_txfn[12:0] == history_txfn[12:0]);
            low_less = (current_txfn[12:0] < history_txfn[12:0]);
            mgmt_age_exceeds_limit = 1'bx;
            case (^{current_txfn, history_txfn})
                1'b0, 1'b1: begin
                    mgmt_age_exceeds_limit =
                        (page_delta > MAX_MGMT_AGE_FRAMES[15:13]) ||
                        ((page_delta == MAX_MGMT_AGE_FRAMES[15:13]) && !low_less && !low_equal) ||
                        ((page_delta == 3'd0) && low_less);
                end
                default: mgmt_age_exceeds_limit = 1'bx;
            endcase
        end
    endfunction

    // [Rev G.1] Compare the pending value once, in parallel with physical
    // entry comparisons. Forward Boolean results after comparison, avoiding
    // a 16-bit payload mux in front of every associative/age comparator.
    wire pending_history_equal = (mgmt_hist_pending_txfn == eval_txfn);
    wire pending_history_old =
        mgmt_age_exceeds_limit(eval_txfn, mgmt_hist_pending_txfn);
    genvar      mh_match;
    generate
        for (mh_match = 0; mh_match < 64; mh_match = mh_match + 1) begin : gen_mgmt_history_match
            // Retain the original procedural-if behavior for an unknown
            // comparison in four-state simulation; hardware inputs are binary.
            always @(*) begin
                mgmt_hist_match[mh_match] = 1'b0;
                mgmt_hist_age_expired[mh_match] = 1'b0;
                if (mgmt_hist_pending_valid && (mgmt_hist_pending_index == mh_match)) begin
                    if (mgmt_hist_valid[mh_match] && pending_history_equal)
                        mgmt_hist_match[mh_match] = 1'b1;
                    if (pending_history_old)
                        mgmt_hist_age_expired[mh_match] = 1'b1;
                end else begin
                    if (mgmt_hist_valid[mh_match] &&
                        (mgmt_hist_txfn[mh_match] == eval_txfn))
                        mgmt_hist_match[mh_match] = 1'b1;
                    if (mgmt_age_exceeds_limit(eval_txfn, mgmt_hist_txfn[mh_match]))
                        mgmt_hist_age_expired[mh_match] = 1'b1;
                end
            end
        end
    endgenerate

    // [Rev H.1] Resolve all age and insertion work without waiting for the
    // reorder decision. The two completed local values differ only for an
    // accepted DATA transaction. This is same-cycle speculation, not a pipeline.
    // Preserve the original nested procedural-if treatment of unknown inputs.
    reg history_advance_without_data_ack;
    reg history_advance_with_data_ack;
    always @(*) begin
        history_advance_without_data_ack = 1'b0;
        history_advance_with_data_ack = 1'b0;
        if (pld_check_done) begin
            if (!eval_hdr_ok) begin
                history_advance_without_data_ack = 1'b0;
                history_advance_with_data_ack = 1'b0;
            end else if (pld_crc_ok && is_forward_seq) begin
                if (eval_ftype != 2'b01)
                    history_advance_without_data_ack = 1'b1;
                history_advance_with_data_ack = 1'b1;
            end
        end
    end

    genvar mh_valid;
    generate
        for (mh_valid = 0; mh_valid < 64; mh_valid = mh_valid + 1) begin : gen_mgmt_history_valid
            // [Rev K.1] Base is the complete no-DATA-ACK outcome. kill_data
            // identifies the only extra invalidation selected by a DATA ACK.
            // KEEP is local to these completed one-bit results: neither the
            // upstream TXFN/ACK buses nor the entire module is preserved.
            (* keep = "true" *) reg history_base_completed;
            (* keep = "true" *) reg history_kill_data_completed;
            reg history_valid_next;
            always @(*) begin
                history_base_completed = mgmt_hist_valid[mh_valid];
                history_kill_data_completed = 1'b0;
                if (mgmt_hist_valid[mh_valid] && mgmt_hist_age_expired[mh_valid]) begin
                    if (history_advance_without_data_ack)
                        history_base_completed = 1'b0;
                    if (history_advance_with_data_ack && !history_advance_without_data_ack)
                        history_kill_data_completed = 1'b1;
                end
                // Preserve the original nested-if semantics for X/Z controls.
                // A same-edge insertion overrides either possible eviction.
                if (mgmt_hist_insert_event && (mgmt_hist_wr_ptr == mh_valid)) begin
                    history_base_completed = 1'b1;
                    history_kill_data_completed = 1'b0;
                end
            end
            always @(*) begin
                history_valid_next = history_base_completed;
                if (eff_data_ack_ok && history_kill_data_completed)
                    history_valid_next = 1'b0;
            end
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    mgmt_hist_valid[mh_valid] <= 1'b0;
                else
                    mgmt_hist_valid[mh_valid] <= history_valid_next;
            end
        end
    endgenerate

    // [Rev K.1] These are combinational next values, not extra pipeline stages.
    // Both qualified update alternatives retain the baseline's procedural
    // treatment of unknown header/type/CRC controls. Selecting at the final
    // edge prevents a shared late ACK qualification from feeding history age
    // and anchor data/enable cones through one common update signal.
    (* keep = "true" *) reg [15:0] highest_without_data_ack;
    (* keep = "true" *) reg [15:0] highest_with_data_ack;
    (* keep = "true" *) reg anchor_without_data_ack;
    (* keep = "true" *) reg anchor_with_data_ack;
    always @(*) begin
        highest_without_data_ack = highest_rx_txfn;
        highest_with_data_ack = highest_rx_txfn;
        anchor_without_data_ack = seq_anchor_valid;
        anchor_with_data_ack = seq_anchor_valid;
        if (history_advance_without_data_ack) begin
            highest_without_data_ack = eval_txfn;
            anchor_without_data_ack = 1'b1;
        end
        if (history_advance_with_data_ack) begin
            highest_with_data_ack = eval_txfn;
            anchor_with_data_ack = 1'b1;
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            seq_anchor_valid <= 1'b0;
            highest_rx_txfn <= 16'd0;
        end else if (eff_data_ack_ok) begin
            seq_anchor_valid <= anchor_with_data_ack;
            highest_rx_txfn <= highest_with_data_ack;
        end else begin
            seq_anchor_valid <= anchor_without_data_ack;
            highest_rx_txfn <= highest_without_data_ack;
        end
    end

    // [Rev K.2] Complete the two feedback alternatives before the late
    // DATA admission result. These are combinational values, not pipeline FFs.
    // Keep the existing hold values and pld_done > deferred-NAK priority.
    (* extract_enable = "no" *) reg [17:0] k_fb_state_q;
    always @(*) begin
        {local_fb_ack_valid, local_fb_ack, local_fb_rxfn} = k_fb_state_q;
    end
    (* keep = "true" *) reg [17:0] k_fb_without_data_ack;
    (* keep = "true" *) reg [17:0] k_fb_with_data_ack;
    always @(*) begin
        k_fb_without_data_ack = {1'b0, local_fb_ack, local_fb_rxfn};
        k_fb_with_data_ack = {1'b0, local_fb_ack, local_fb_rxfn};
        if (pld_check_done) begin
            if (!eval_hdr_ok) begin
                k_fb_without_data_ack[17] = 1'b0;
                k_fb_with_data_ack[17] = 1'b0;
            end else begin
                if (eval_ftype == 2'b01) begin
                    if (!pld_crc_ok) begin
                        k_fb_without_data_ack = {1'b1, 1'b0, eval_txfn};
                        k_fb_with_data_ack = {1'b1, 1'b0, eval_txfn};
                    end else begin
                        k_fb_with_data_ack = {1'b1, 1'b1, eval_txfn};
                    end
                end else if (eval_ftype == 2'b10) begin
                    if (!mgmt_is_stale) begin
                        k_fb_without_data_ack = {1'b1, pld_crc_ok, eval_txfn};
                        k_fb_with_data_ack = {1'b1, pld_crc_ok, eval_txfn};
                    end
                end
            end
        end
    end
    // [Rev K.3] The two baseline alternatives are identical whenever the
    // procedural pld_check_done test is false. Resolve this local idle/OOW
    // branch without routing its payload through the late admission mux.
    reg [17:0] k3_fb_idle_oow;
    always @(*) begin
        k3_fb_idle_oow = {1'b0, local_fb_ack, local_fb_rxfn};
        if (eff_oow_nak_fire)
            k3_fb_idle_oow = {1'b1, 1'b0, reorder_oow_nak_txfn};
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            k_fb_state_q <= 18'd0;
        end else if (pld_check_done) begin
            if (eff_data_ack_ok)
                k_fb_state_q <= k_fb_with_data_ack;
            else
                k_fb_state_q <= k_fb_without_data_ack;
        end else begin
            k_fb_state_q <= k3_fb_idle_oow;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            peer_rxfn_out          <= 16'd0;
            peer_ack_out           <= 1'b0;
            peer_ack_valid_out     <= 1'b0;



            non_data_seq_adv       <= 1'b0;
            non_data_txfn          <= 16'd0;
            ack_sent_cnt           <= 16'd0;
            nak_sent_cnt           <= 16'd0;
            hdr_ctx_valid          <= 1'b0;
            hdr_ok_latched         <= 1'b0;
            txfn_latched           <= 16'd0;
            ftype_latched          <= 2'd0;
            mgmt_hist_wr_ptr       <= 6'd0;
            oow_ack_suppressed_cnt <= 16'd0;
        end else begin
            peer_ack_valid_out <= 1'b0;

            non_data_seq_adv   <= 1'b0;

            // Capture or clear Class-A transient Header context
            if (eff_abort_ingress) begin
                hdr_ctx_valid  <= 1'b0;
                hdr_ok_latched <= 1'b0;
                txfn_latched   <= 16'd0;
                ftype_latched  <= 2'd0;
            end else if (eff_hdr_check_done) begin
                hdr_ctx_valid  <= !pld_check_done;
                hdr_ok_latched <= hdr_crc_ok;
                txfn_latched   <= rx_txfn;
                ftype_latched  <= rx_frame_type;
            end else if (pld_check_done) begin
                hdr_ctx_valid  <= 1'b0;
            end

            // 1. Forward incoming peer ACK/NAK from verified Header to local TX Controller
            if (eff_hdr_check_done && hdr_crc_ok && rx_ack_valid) begin
                peer_rxfn_out      <= rx_rxfn;
                peer_ack_out       <= rx_ack;
                peer_ack_valid_out <= 1'b1;
            end

            // 2. Evaluate local Payload CRC-32 result & generate outgoing ACK/NAK
            //    Note: fso_crc_32_checker already suppresses pld_check_done if aborted
            //    prior to/at word 478; if pld_check_done == 1 here, the check committed!
            if (pld_check_done) begin
                if (!eval_hdr_ok) begin
                    // Header was corrupted: cannot trust rx_txfn (never emit false NAK/ACK)

                end else begin
                    // [Rev K.1] The local anchor/history processes above apply
                    // this transaction's accepted-anchor update on this same
                    // edge, after choosing the complete late-ACK alternative.

                    if (eval_ftype == 2'b01) begin
                        // [Rev 3.3] DATA Frame:
                        // - CRC-32 Fail -> Emit NAK (0)
                        // - CRC-32 Pass + Reorder Accepted / Verified Duplicate -> Emit ACK (1)
                        // - CRC-32 Pass + Out-of-Window Rejected -> Suppress ACK (1) so TX retains copy!
                        if (!pld_crc_ok) begin



                            nak_sent_cnt       <= nak_sent_cnt + 16'd1;
                        end else if (eff_data_ack_ok) begin



                            ack_sent_cnt       <= ack_sent_cnt + 16'd1;
                        end else begin

                            oow_ack_suppressed_cnt <= oow_ack_suppressed_cnt + 16'd1;
                        end
                    end else if (eval_ftype == 2'b10) begin
                        // [Rev 3.1 - Fix OISL-MGMT-001] MGMT Frame (2'b10):
                        // Generate ACK (1) on CRC-32 Pass, or NAK (0) on CRC-32 Fail (if within age window)
                        if (!mgmt_is_stale) begin




                            if (pld_crc_ok) begin
                                ack_sent_cnt <= ack_sent_cnt + 16'd1;
                                if (!mgmt_is_dup_hit) begin
                                    // [Rev H.1] The local valid-register process
                                    // applies this insertion with final priority.
                                    // [Rev G.1] Payload is immediately visible through
                                    // the pending-record forwarding view above.
                                    mgmt_hist_wr_ptr                  <= mgmt_hist_wr_ptr + 6'd1;
                                    non_data_seq_adv                  <= 1'b1;
                                    non_data_txfn                     <= eval_txfn;
                                end
                            end else begin
                                nak_sent_cnt <= nak_sent_cnt + 16'd1;
                            end
                        end
                    end else if (pld_crc_ok) begin
                        // Verified IDLE (2'b00) frame:
                        // Notify Reorder Buffer to advance expected_txfn if it matches rx_txfn
                        non_data_seq_adv <= 1'b1;
                        non_data_txfn    <= eval_txfn;
                    end
                end
            end else if (eff_oow_nak_fire) begin
                // 3. [Rev 3.3] Emit Deferred NAK(0) once the 16-slot reorder window opens
                //    for a previously rejected out-of-window DATA transaction.



                nak_sent_cnt       <= nak_sent_cnt + 16'd1;
            end
        end
    end

endmodule
