// Revision K7, 17 November 2026.
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Reserve the expected DATA head through word-zero ownership.
//   Stage 04 timing trial: Separate the expiry request from timer side effects.
// Flatten terminal realignment; use local OOW tag grants and D-side enables.
// Public ports, parameters, protocol and externally visible cycle counts are unchanged.
// [Rev K.6, 2026-11-17 KST] Grouped read-count comparison and same-edge
// admission-window cache. Preserve strict tag/reservation guard, priority,
// ARQ timing, BRAM shapes, public latency and four-state reference behavior.
`timescale 1ns / 1ps
// [Rev K.8 - 2026-11-17] Compact modular age/sign predicates, local OOW valid writes, and synchronous RAM read-enable isolation. Ports, priorities and cycles retained.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : arq_rx_reorder_ddr4_wrapper
Description  : Selective Repeat ARQ Receiver Reorder Buffer (Data Plane).
               
               SDA OISL TABLE 2-11 & SDA OCT COMPLIANCE:
               - Implements the Selective Repeat ARQ receiver sliding window
                 and in-order delivery buffer (inspired by SDA OCT) while 
                 strictly adhering to SDA OISL Table 2-11 parameters:
                 * ARQ_HOLDOFF_CFG        = 8'd255 (8-bit register: 1..255)
                 * ARQ_HOLDOFF_MULT       = 16     (Table 2-11 'times 16' step,
                                                    configurable to 32 or 64)
                 * ARQ_HOLDOFF_MAX_FRAMES = 4080   (255 x 16 frames = 10.174 ms)
                 * ARQ_MAX_RETX           = 3'd5   (Max retransmission retries)
               
               KEY OPERATIONS:
               1. Receives verified 1908-Byte (477-word) FSO DATA frames 
                  from frame_demultiplexer.v alongside rx_txfn_in.
               2. Maintains an expected sequence pointer (expected_txfn) 
                  that also advances across valid non-DATA (IDLE / MGMT) 
                  frames via non_data_seq_adv.
               3. If an incoming DATA frame arrives out-of-order (e.g., 
                  TXFN=3 arrives while TXFN=2 failed CRC-32), buffers the 
                  477 words into a 16-slot circular Block RAM array.
               4. Once TXFN=2 is received, drains TXFN=2 (1908 Bytes) followed 
                  immediately by TXFN=3 (1908 Bytes) in strict sequence order 
                  to ethernet_frame_reassembly.v.

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder
                 -> fso_ethernet_deframer -> deframer -> frame_demultiplexer.
                 * SIM_MODE != 0 (Standalone Simulation Mode, Default = 1):
                   Preserves 100% cycle-identical Rev 3.1 window and standalone
                   unit-test behavior.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Enforces both
                   Batch 2 Tahap 5B Reorder-ACK contracts with zero change to
                   NUM_SLOTS = 16, BRAM depth, or Table 2-4 streaming cadence:
                     (a) Data Safety & Duplicate Contract: Evaluates atomic
                         word-478 commit ('data_commit_valid') to assert
                         'reorder_will_accept' strictly when all 477 words are
                         guaranteed a free slot in reorder_ram, and asserts
                         'reorder_is_dup' (with zero redundant BRAM writes) when
                         the DATA transaction was already delivered or buffered.
                     (b) Forward Progress Contract: Tracks contiguous future
                         non-DATA runs beyond 16 slots ('nd_run_valid/start/end'
                         so IDLE(E0+16) never freezes expected_txfn), advances
                         'expected_txfn' across proven pure non-DATA outage gaps
                         ONLY when all reorder slots are empty and Table 2-18
                         10-bit DATA 'seq_num' ('0xAB' header) matches
                         'expected_data_seq' (never skipping missing DATA), and
                         queues rejected out-of-window DATA TXFNs in 'oow_pend'
                         to request a deferred NAK ('reorder_oow_nak_*') as soon
                         as missing predecessor DATA drains and the window opens.

Revision History:
  - Rev K.5 (2026-11-16 KST) : [Direct One-Hot Deferred-NAK Retirement]
    1. Clear the accepted deferred-NAK entry directly with its one-hot grant.
       Remove the grant-to-index-to-decoder round trip from oow_pend_valid/D.
    2. Preserve the same-edge retirement, accepted-NAK and new-enqueue order.
       The original grant, widened OOW window, payload selection and all
       four-state procedural known-one decisions remain unchanged.
    3. No port, parameter, array, state bit, clock/reset or latency is changed.
       RTL equivalence is checked locally; physical timing requires Vivado.
  - Rev K.4 (2026-11-16 KST) : [Non-DATA Borrow and Admission Lookahead]
    1. Replace the two non-DATA-run full subtraction/sign tests with parallel
       three-bit comparison groups and an explicit borrow lookahead. Preserve
       the original unknown-input arithmetic in four-state simulation.
    2. Evaluate the terminal-drain window directly as current delta in [1,16].
       For realignment, form a-b-1 with inclusive lower-part borrow and a
       grouped increment equality; no full expected-TXFN increment precedes
       those comparisons. The original generic and X/Z admission fallbacks
       remain intact, including the different-width OOW arithmetic.
    3. No port, parameter, array, state bit or external cycle is changed.
       Structural intent is verified separately from unmeasured routed timing.
  - Rev K.3 (2026-11-16 KST) : [Strict Writer, Local Terminal and OOW Tree]
    1. Strict writes precompute the 16-slot window from the admitted TXFN;
       incoming/admitted equality remains the final guard. Cache new-page
       comparisons use the same reserved tag only on the strict write branch.
    2. Complete local tag/terminal/sequence/sole-slot predicates before the
       expected-slot selector. Keep tag-versus-slot validation explicitly.
    3. Select deferred-NAK payload through a balanced 8-entry priority tree.
       Lowest index and the no-hit entry-zero payload are unchanged.
    4. No FF, port, parameter, storage shape or transfer latency is added.
       Non-16-slot paths and reference four-state diagnostics are preserved.
       Binary and four-state differential checks accompany this source;
       synthesis/routed timing remain to be measured in Vivado 2025.2.
  - Rev 1.0 (Initial) : 16-slot Selective Repeat ARQ RX reorder buffer.
  - Rev 2.3 (2026-10-29 12:39 KST) : [Back-to-Back Buffered Frame Release Fix]
    Preserved 100% of original module structure, ports, and parameters 
    (NUM_SLOTS = 16, WORDS_PER_FRAME = 477). Added immediate check for 
    'next_slot_is_ready' upon completing ST_PASS_IN so buffered out-of-order 
    frames (e.g., TXFN=3 after retransmitted TXFN=2) drain immediately 
    without waiting for an extra idle event.
  - Rev 2.5 (2026-10-29 15:19 KST) : [Audit Fix R02 & R09 - Caller Port Restoration & Exact 477-Word Drain]
    1. Restored all original caller ports required by frame_demultiplexer.v 
       (s_axis_data_*, m_axis_ord_*, non_data_seq_adv, non_data_txfn, 
       arq_holdoff_frames_out, in_order_drained_cnt, out_of_order_buffered_cnt)
       while retaining alias ports (s_axis_t*, m_axis_t*) so both full-system 
       elaboration (tb_fso_ethernet_deframer) and standalone unit tests 
       (reorder_data.sv) elaborate and run with zero port errors.
    2. Fixed BRAM read pointer advancement (bram_rd_idx) during ST_DRAIN_SLOT 
       so Word 0 is never duplicated and Word 476 (TLAST) is never truncated, 
       achieving 1,431 / 1,431 words, 3 / 3 TLASTs, and 0 mismatches on 1,3,2 reorder.
  - Rev 2.6 (2026-10-30 00:55 KST) : [Audit Fix N03 - Stall-Safe Input Handshake & Output Pipeline]
    Unified input acceptance (s_axis_tready) and output register advancement using
    'out_pipe_can_accept = (!m_axis_ord_tvalid) || out_ready' across ST_IDLE, 
    ST_PASS_IN, and ST_DRAIN_SLOT. When downstream 'out_ready' stalls (e.g. cyc % 7 < 4
    in reorder_stall_synthesis.sv), Word 0 and Word 1 are held losslessly without 
    premature acceptance, achieving 1,431 / 1,431 words, 3 TLASTs, and 0 mismatches.
  - Rev 2.8 (2026-10-30 11:45 KST) : [Audit Fix A06 & A08 - Decoupled Full-Speed Ingress Reservoir & Holdoff Recovery]
    1. [Fix A06]: Decoupled the Port-A ingress writer from the Port-B in-order drain 
       engine so every incoming DATA word from frame_demultiplexer.v (which lacks an 
       upstream ready port) is written at full wire speed into its circular BRAM slot 
       (s_axis_tready = 1'b1 continuously) while Port B drains the expected in-order 
       slot at the downstream 'out_ready' pace (cut-through or buffered).
    2. [Fix A08]: Added retry-exhaustion holdoff recovery ('missing_holdoff_cnt').
  - Rev 2.9 (2026-10-30 18:25 KST) : [Audit Fix B12 & B13 - Future Non-DATA Window Tracking & Autonomous Holdoff Timer]
    1. [Fix B12]: Added circular window tracking for future non-DATA (IDLE/MGMT) sequence
       numbers ('slot_nondata_valid[0:15]' and 'slot_nondata_txfn[0:15]') so if an IDLE 
       frame (e.g. TXFN=2 in reorder_future_idle_lost.sv) arrives while TXFN=1 is still 
       draining or stalled, TXFN=2 is remembered and immediately advances 'expected_txfn'
       to 3 once TXFN=1 finishes draining.
    2. [Fix B13]: Added an autonomous frame-duration cycle timer ('holdoff_cycle_cnt' 
       counting 0..WORDS_PER_FRAME-1) that increments 'missing_holdoff_cnt' once per 
       frame interval whenever out-of-order DATA frames are waiting behind a missing 
       sequence number ('any_ooo_buffered'), enabling deterministic recovery even when 
       no subsequent IDLE/MGMT frames arrive (reorder_timeout_without_idle.sv).
  - Rev 3.0 (2026-10-30 23:35 KST) : [Audit Fix B13 - Exact Fractional Frame-Duration Accumulator & Phase-Locked Credit]
    1. Implemented a 128-interval fractional cycle accumulator ('frame_frac_acc [6:0]')
       that generates the exact optical frame duration (T_frame = 24,936 bits / 10 Gbps =
       2,493.6 ns):
         * At CLK_FREQ_HZ = 322,265,625 Hz: 51 intervals of 803 cycles + 77 intervals of
           804 cycles per 128 intervals = 803.6015625 cycles/frame (exact 2,493.6 ns average).
         * At CLK_FREQ_HZ = 312,500,000 Hz: 96 intervals of 779 cycles + 32 intervals of
           780 cycles per 128 intervals = 779.25 cycles/frame (exact 2,493.6 ns average).
    2. Removed 'ram_wr_en' resetting of 'holdoff_cycle_cnt' so elapsed holdoff time is 
       independent of incoming out-of-order DATA traffic.
    3. Added phase-lock credit tracking ('auto_tick_credit') so if an autonomous timer
       tick fires just before a 'nd_seq_adv' pulse arrives in the same frame window,
       'nd_seq_adv' consumes the credit and re-aligns 'holdoff_cycle_cnt <= 0' without
       double-incrementing 'missing_holdoff_cnt'.
  - Rev 3.1 (2026-10-31 14:15 KST) : [Audit Fix OISL-TIM-001 (B13 / D04) & OISL-MGMT-001 Sequence Guard]
    1. [Fix OISL-TIM-001 Parameter Guard]: Added explicit elaboration check verifying that
       'CLK_FREQ_HZ' is configured strictly to one of the two verified frequencies
       (322,265,625 Hz or 312,500,000 Hz).
    2. [Fix OISL-MGMT-001 Past Non-DATA Guard]: Qualified 'nd_seq_adv' timer alignment
       with forward/current sequence checking ('!seq_synced || (nd_seq_delta < 16'h8000)')
       so a late/past non-DATA sequence event never resets 'holdoff_cycle_cnt' or
       corrupts 'auto_tick_credit'.
  - Rev 3.2 (2026-11-12 KST) : [Batch 2 Tahap 5B - Reorder-ACK Admission Reservation, Non-DATA Run Compression & Deferred Window-Open NAK]
    1. Added parameter 'SIM_MODE' (default 1 preserves 100% Rev 3.1 behavior) and
       atomic DATA commit / deferred-NAK handshake ports ('data_commit_*',
       'reorder_will_accept', 'reorder_is_dup', 'reorder_oow_nak_*').
    2. Bound 'ram_wr_en' in 'SIM_MODE == 0' to the atomic commit reservation
       ('admit_wr_en_q') so ACK(1) is emitted if and only if storage or prior
       duplicate acceptance is guaranteed, preventing slot overwrite on buffered
       duplicates and preventing unbacked ACKs on out-of-window arrivals.
    3. Added contiguous future non-DATA run tracking ('nd_run_valid/start/end')
       for 'nd_seq_delta >= NUM_SLOTS', pure non-DATA outage gap realignment
       verified by Table 2-18 10-bit DATA 'seq_num == expected_data_seq' when
       all slots are idle, and an 8-entry 'oow_pend' table that emits a deferred
       NAK via 'arq_rx_controller' as soon as the 16-slot window opens behind a
       recovered predecessor DATA frame.
  - Rev 3.3 (2026-11-14 KST) : [Candidate E - Cycle-Preserving Reorder Admission Cone]
    1. Added one terminal-word-available flag per existing reorder slot. Each
       flag follows the corresponding write-count update and retirement exactly,
       removing the wide write-count selection/comparison from final-beat
       admission without changing cut-through output timing or storage depth.
    2. Evaluated current-window and same-edge post-drain admission decisions in
       parallel. The final drain event selects completed Boolean predicates,
       rather than entering sequence subtraction and DATA-sequence arithmetic.
    3. Preserved atomic commit/duplicate decisions, final-drain slot reuse,
       deferred NAK behavior, all ports/parameters, and cycle-visible behavior.
       Physical timing closure remains subject to routed implementation.
  - Rev G.1 (2026-11-15 KST) : [Candidate G - Parallel Slot and OOW Qualification]
    1. Compared expected/commit tags in parallel at each constant slot instead
       of selecting a wide tag through the slot-address mux before comparison.
       Final-word readiness and post-drain DATA-sequence matching are reduced
       from local Boolean terms. No clocked state or interface cycle is added.
    2. Derived independent keep/drain out-of-window enqueue predicates from
       the existing forward age range. The late write enable no longer traverses
       the shared accept/duplicate result and a selected 16-bit distance.
    3. Preserved same-edge drain/commit priority, pure non-DATA realignment,
       duplicate suppression, pending-table capacity and all frozen parameters.
       Four-state simulation falls back to the original selector expressions
       when a slot index is unknown; other window-size overrides retain the
       legacy selector path. Physical timing is not yet verified.
  - Rev H.1 (2026-11-15 KST) : [Candidate H - Local Read and Realignment Predicates]
    1. Compared each slot write count before selection, reducing local Boolean
       readiness terms to drive the BRAM read enable. The selected nine-bit
       count mux is removed from the frozen 16-slot read-availability cone.
    2. Joined terminal readiness, post-drain DATA-sequence equality and sole-
       valid-slot qualification within each slot before global reduction.
       Admission selects completed keep/drain alternatives without passing the
       terminal event through the shared realignment comparison chain.
    3. Preserved same-edge output/commit timing, all storage and protocol values,
       non-16-slot overrides and four-state selector fallback. No clocked state
       was added; physical timing remains subject to routed verification.
  - Rev I.1 (2026-11-15 KST) : [Candidate I - Coherent Slot Qualification Cache]
    1. Registered current/next 12-bit page equality and modulo-1024 next DATA
       sequence at each slot. Every expected-sequence update and simultaneous
       slot write follows the original clocked priority, including page rollover,
       initial synchronization, non-DATA skips, expiry and commit realignment.
    2. Reused the terminal local predicate for OOW admission and evaluated OOW
       retirement for keep/drain alternatives before the late drain selection.
       Original state/output timing, asynchronous output reset, stall behavior,
       ports, parameters, array declarations and non-16-slot paths are retained.
    3. This revision changes internal derived state only. Routed timing and BRAM
       mapping remain implementation acceptance criteria; no timing is waived.
  - Rev J.1 (2026-11-15 KST) : [Candidate J - Parallel Admission and Cache Inputs]
    1. Qualified deferred-NAK entries in parallel with a width-aware page/nibble
       window test and unchanged lowest-entry priority. The original no-hit
       payload, typed parameter overrides and simulation X/Z behavior remain.
    2. Compared old and incoming slot tags before the late write decision. Cache
       expected-page updates use the equivalent local terminal-drain predicate.
    3. Removed provably redundant duplicate gates from the selected 16-slot
       admission alternatives. Port meanings, update ordering, all protocol
       values and every observable transfer edge are unchanged. Physical timing
       must be assessed from the mapped and routed Candidate J implementation.
  - Rev J.2 (2026-11-15 KST) : [Portable Verilog-2005 Width Qualification]
    1. Replaced the $bits-based generate condition with a constant relational
       width probe using the same unsigned subtraction context as the original
       OOW expression. Default widened arithmetic and explicitly narrow modular
       parameter overrides select the same implementations as Rev J.1.
    2. No port, parameter, storage declaration, sequential behavior or timing
       constraint is changed. Local elaboration and differential checks cover
       integral parameter widths and signedness; Vivado validation is pending.
  - Rev K.1 (2026-11-15 KST) : [Candidate K - Exact Realignment Age and Cache Mapping]
    1. Decomposed the two modular 16-bit realignment age predicates into a
       13-bit low-field borrow and a 3-bit high-field difference. The inclusive
       interval remains 1..24576 for keep and after-drain states, including wrap.
       Legacy parameter branches, duplicate checks and widened OOW arithmetic
       remain unchanged; the existing four-state fallback remains authoritative.
    2. Disabled enable extraction only on the current/next page-cache registers
       so their completed next values target D rather than a derived feedback CE.
       Reset polarity, initialization, state update priority and transfer cycles
       are unchanged. Actual D/CE mapping and timing require Vivado validation.
  - Rev K9.1 (2026-11-18 KST) : [K9 Implementation Candidate]
    Add a two-entry hardware output skid stage and preserve both output aliases.
    Keep the K8 synchronous BRAM read, all admission/sequence state and parameters.
    SIM_MODE retains its legacy transfer cycles. Hardware output gains one
    unstalled cycle; no bubble is introduced in a continuously ready burst.
    DOB_REG absorption is an implementation hypothesis checked at G2, not a claim.
  - Rev K9.R1 (2026-11-18 KST) : [Reviewed Structural Timing Candidate]
    Register a same-edge one-hot copy of expected_txfn slot selection.
    Use it for terminal DATA-sequence matching to remove binary slot decode
    from the late realignment/expected-TXFN update path. Preserve all original
    expected-TXFN update priorities, generic parameters and the K9 output skid.
  - Rev K9.R2 (2026-11-18 KST) : [Hardware reorder page match]
    Read the registered slot tag and expected sequence on the consumer side.
    Keep the simulation-mode cache, CRC/Word0 admission, reset TXFN and all
    transfer edges. No protocol parameter or output pipeline stage is changed.
  - Rev K10.1 (2026-11-22 KST) : [Cycle-Exact rx0_clk Critical-Path Factorization]
    1. Keep gen_slot_cache pruned in SIM_MODE == 0 (avoiding c_pure_idle_realign
       and ram_wr_en fanout) while shrinking per-slot page qualification from
       3 LUT levels to 2 LUT6 levels via k9r1_expected_slot_oh, registered
       slot_occupied_q, and grouped 3-bit page equality.
    2. Replace indexed 16:1 slot_nondata_txfn mux (MUXF7 + MUXF8 + 16-bit eq,
       9 levels, -0.361 ns) with parallel one-hot nondata_expected_hit.
    3. Factor expected_txfn / k9r1_expected_slot_oh increment via Shannon
       expansion around exp_slot_matches / exp_terminal_matches, decouple
       rd_word_idx < slot_wr_cnt from timer/expected_txfn cones, predecode
       rd_is_last_word_q / holdoff_cyc_end_q / holdoff_last_step_q, flatten
       rx2_clear_row, and apply extract_enable="no", max_fanout=16 on
       expected_txfn_r and k9r1_expected_slot_oh (eliminating fo=37 CE tree).
  - Rev K11.1 (2026-11-23 KST) : [Direct-Row OOW Table & Zero-Fanout-109 exp_inc Split]
    1. Remove the redundant rx2_oow_enqueue_q / rx2_oow_grant_q / rx2_oow_tag_q
       forwarding mux layer and commit OOW entries directly into oow_stored_valid
       and oow_stored_txfn via oow_free_grant, eliminating the -0.257 ns and
       -0.212 ns (MUXF7+MUXF8) paths while keeping 100% bit-exact OOW view.
    2. Replace indexed oow_pend_txfn[qk][3:0] 16:1 slot lookup in OOW ready and
       OOW retirement with slot_occupied_q and parallel per-slot match reduction.
    3. Replicate exp_inc_en (fo=109, -0.236 ns) via max_fanout=16, maintain
       coherent j_expected_page_next_q & exp_page_not_fff_q, decouple
       exp_slot_matches from slot_nondata_txfn[*]/CE (-0.210 ns), and apply
       extract_enable="no" on missing_holdoff_cnt (-0.210 ns).
  - Rev K11.1 integration fix (2026-11-23 KST): Preserve the original raw
    busy-slot predicate for deferred NAK readiness. A partial/tag-switch write
    can leave a busy row with a mismatched stored tag; slot_occupied_q is not
    equivalent to slot_valid || slot_receiving for that boundary.
  - Rev K12.1 (2026-11-23 KST): [1-FF OOW Staging + Shadow NAK Bus + Pre-Mux Page Next]
    1. Restore 1-FF OOW admission staging (rx2_oow_enqueue_q) with unconditional
       rx2_oow_grant_q / rx2_oow_tag_q capture so the 7-LUT admission cone drives
       1 FF instead of 136 /D pins (-0.525 ns / -0.522 ns), while evaluating
       in-flight duplicate directly on rx2_oow_tag_q without rx2_oow_grant_q mux.
    2. Add dedicated low-fanout oow_nak_txfn[0:7] shadow array driving only the
       deferred-NAK payload tree (-0.453 ns, cutting oow_stored_txfn fanout).
    3. Factor j_expected_page_next_q and exp_page_not_fff_q BEFORE exp_txfn_next
       muxing (0 post-mux CARRY8, closing -0.511 ns & -0.438 ns) and restore
       native CE extraction on missing_holdoff_cnt.
  - Rev K13.1 (2026-11-23 KST): [Parallel Stored/Forwarded OOW Predicates & Fanout Isolation]
    1. Evaluate forwarded OOW window, busy, duplicate, retire, and arrival predicates
       ONCE on rx2_oow_tag_q in parallel with per-row oow_stored_txfn[0:7], selecting
       1-bit Boolean outcomes at the final stage via rx2_oow_forward[qk] (cuts
       rx2_oow_enqueue_q fanout from 535 -> 16 and closes -0.194 ns WNS).
    2. Mark rx2_oow_tag_q with dont_touch="true" to prevent cross-module merging into
       u_arq_rx_controller/commit_txfn_q_reg (-0.116 ns), replace serial realignment
       terms in j_drain_realign_event with parallel (|drain_realign_slot_hit), and
       bound fanout on drain_beat_now and k13_realign_commit_en (-0.121 ns).
===========================================================================
*/

module arq_rx_reorder_ddr4_wrapper #(
    parameter integer SIM_MODE         = 1,             // 1 = Standalone Sim baseline; 0 = Hardware / Recovery Mode
    parameter [7:0]   ARQ_HOLDOFF_CFG  = 8'd255,        // SDA OISL Table 2-11 (1..255)
    parameter         ARQ_HOLDOFF_MULT = 16,            // Table 2-11: 16 (or 32 / 64 for extended range)
    parameter [2:0]   ARQ_MAX_RETX     = 3'd5,          // Table 2-11: Default 5 retries (range 0..7)
    parameter         NUM_SLOTS        = 16,            // Active circular window slots in BRAM
    parameter         WORDS_PER_FRAME  = 477,           // 477 words x 4 Bytes = 1908 Bytes
    parameter integer CLK_FREQ_HZ      = 322_265_625    // Default 322.265625 MHz GTH RX Clock (or 312,500,000 Hz)
)(
    input  wire        clk,                    // 322.265625 / 312.5 MHz Clock
    input  wire        rst_n,                  // Active-low reset

    // Primary Caller Interface (Used by frame_demultiplexer.v)
    input  wire [31:0] s_axis_data_tdata,
    input  wire        s_axis_data_tvalid,
    input  wire        s_axis_data_tlast,
    input  wire [15:0] rx_txfn_in,

    // Non-Data (IDLE / MGMT) sequence advancement from arq_rx_controller
    input  wire        non_data_seq_adv,
    input  wire [15:0] non_data_txfn,

    // Batch 2 Tahap 5B Atomic DATA Commit & Window-Open Deferred-NAK Interface (SIM_MODE == 0)
    input  wire        data_commit_valid,
    input  wire [15:0] data_commit_txfn,
    input  wire        data_commit_has_ab,
    input  wire [9:0]  data_commit_seq,
    output wire        reorder_will_accept,
    output wire        reorder_is_dup,
    output wire        reorder_oow_nak_valid,
    output wire [15:0] reorder_oow_nak_txfn,
    input  wire        reorder_oow_nak_accept,

    // In-Order 1908-Byte (477-word) DATA Stream Output to ethernet_frame_reassembly
    output reg  [31:0] m_axis_ord_tdata,
    output reg         m_axis_ord_tvalid,
    output reg         m_axis_ord_tlast,
    input  wire        m_axis_ord_tready,

    // Diagnostic & Table 2-11 Status Outputs
    output reg  [15:0] expected_txfn,
    output wire [15:0] arq_holdoff_frames_out, // Displays 4080 (for 255 x 16)
    output reg  [15:0] in_order_drained_cnt,
    output reg  [15:0] out_of_order_buffered_cnt,

    // Secondary Alias Interface (For standalone unit test compatibility)
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,
    output wire [31:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    output wire        m_axis_tlast,
    input  wire        m_axis_tready
);
    // [Rev K9.1] Preserve the primary and standalone alias output contracts.
    reg [31:0] k9_ord_data;
    reg k9_ord_valid, k9_ord_last;
    wire k9_ord_ready;
`ifdef SYNTHESIS
    wire k9_ord_out_ready = m_axis_ord_tready;
`else
    wire k9_ord_out_ready = (m_axis_ord_tready === 1'b0) ? 1'b0 :
                            ((m_axis_tready === 1'b0) ? 1'b0 : 1'b1);
`endif


    // =======================================================
    // 1. SDA OISL TABLE 2-11 PARAMETER & DUAL-INTERFACE MUX
    // =======================================================
    localparam [15:0] HOLDOFF_FRAMES_CALC  = ARQ_HOLDOFF_CFG * ARQ_HOLDOFF_MULT;
    localparam [19:0] HOLDOFF_EXPIRY_LIMIT = HOLDOFF_FRAMES_CALC * (ARQ_MAX_RETX + 1);
    localparam [15:0] MAX_ARQ_AGE_FRAMES   = 16'd24576; // Exceeds 6 * 4080 = 24,480 max ARQ lifetime
    assign arq_holdoff_frames_out = HOLDOFF_FRAMES_CALC;

`ifndef SYNTHESIS
    // [Rev 3.1 - Fix OISL-TIM-001]: Enforce strictly the two verified clock frequencies
    initial begin
        if ((CLK_FREQ_HZ != 322_265_625) && (CLK_FREQ_HZ != 312_500_000)) begin
            $display("ERROR [arq_rx_reorder_ddr4_wrapper]: Unsupported CLK_FREQ_HZ=%0d. Only 322265625 and 312500000 are supported.", CLK_FREQ_HZ);
            $finish;
        end
    end
`endif

`ifdef SYNTHESIS
    wire        in_valid              = s_axis_data_tvalid;
    wire [31:0] in_data               = s_axis_data_tdata;
    wire        in_last               = s_axis_data_tlast;
    wire        out_ready             = k9_ord_ready;
    wire        nd_seq_adv            = non_data_seq_adv;
    wire        commit_port_connected = 1'b1;
    wire        eff_commit_valid      = (SIM_MODE == 0) && data_commit_valid;
    wire        eff_commit_has_ab     = data_commit_has_ab;
    wire [9:0]  eff_commit_seq        = data_commit_seq;
    wire        eff_oow_nak_accept    = (SIM_MODE == 0) && reorder_oow_nak_accept;
`else
    wire        use_alt_in            = (s_axis_data_tvalid !== 1'b1) && (s_axis_tvalid === 1'b1);
    wire        in_valid              = (s_axis_data_tvalid === 1'b1) || (s_axis_tvalid === 1'b1);
    wire [31:0] in_data               = use_alt_in ? s_axis_tdata : s_axis_data_tdata;
    wire        in_last               = use_alt_in ? s_axis_tlast : s_axis_data_tlast;
    wire        out_ready             = k9_ord_ready;
    wire        nd_seq_adv            = (non_data_seq_adv === 1'b1);
    wire        commit_port_connected = (data_commit_valid === 1'b0) || (data_commit_valid === 1'b1);
    wire        eff_commit_valid      = (SIM_MODE == 0) && (data_commit_valid === 1'b1);
    wire        eff_commit_has_ab     = (data_commit_has_ab === 1'b1);
    wire [9:0]  eff_commit_seq        = (^data_commit_seq === 1'bx) ? 10'd0 : data_commit_seq;
    wire        eff_oow_nak_accept    = (SIM_MODE == 0) && (reorder_oow_nak_accept === 1'b1);
`endif

    assign m_axis_tdata  = m_axis_ord_tdata;
    assign m_axis_tvalid = m_axis_ord_tvalid;
    assign m_axis_tlast  = m_axis_ord_tlast;

    // =======================================================
    // 2. DUAL-PORT BLOCK RAM STORAGE (16 Slots x 512 Words = 8192 Words)
    // =======================================================
    (* ram_style = "block" *) reg [31:0] reorder_ram [0:8191];

    /*
    ===========================================================================
    [NOTE FOR HARDWARE DDR4 MIG EXPANSION ON ALINX AXKU062 (BANK 44/45/46)]
    When expanding to 5,000 km LEO S2S window (~25.6 MB RX Reorder Buffer):
      - Physical DDR4 Base Address : 32'h0800_0000
      - 2KB Slot Byte Address      : 32'h0800_0000 + {5'd0, rx_txfn_in[15:0], 11'd0}
    ===========================================================================
    */

    // Per-slot tracking for decoupled cut-through, out-of-order DATA, & future non-DATA
    reg [NUM_SLOTS-1:0] slot_valid;                 // 1 when complete 477-word DATA frame is buffered
    reg [NUM_SLOTS-1:0] slot_receiving;             // 1 while DATA frame is actively being written
    reg [NUM_SLOTS-1:0] slot_occupied_q;            // Occupied row with low TXFN bits matching its physical row.
    wire [NUM_SLOTS-1:0] row_tag_matches;
    genvar tag_row;
    reg [15:0]          slot_txfn         [0:NUM_SLOTS-1];
    reg [8:0]           slot_wr_cnt       [0:NUM_SLOTS-1];
    // [Rev 3.3] Registered predecode of slot_wr_cnt > WORDS_PER_FRAME-1.
    // This is redundant control state, not an additional payload buffer.
    reg [NUM_SLOTS-1:0] slot_terminal_word_ready;
    reg [9:0]           slot_data_seq     [0:NUM_SLOTS-1]; // [Rev 3.2] Table 2-18 10-bit DATA sequence tag
    // [Rev I.1] Packed redundant state preserves the original memory shapes.
    // Cur[k] and Next[k] describe the POST-edge tag and expected page exactly;
    // neither cache requires a repair cycle after a jump or simultaneous write.
    // [Rev K.1] Preserve the asynchronous reset and same-edge cache update;
    // prevent synthesis from extracting the late realignment into a shared CE.
    (* extract_enable = "no" *) reg [NUM_SLOTS-1:0] slot_eq_curr_page_q;
    (* extract_enable = "no" *) reg [NUM_SLOTS-1:0] slot_eq_next_page_q;
    reg [10*NUM_SLOTS-1:0] slot_next_dseq_q;
    reg [NUM_SLOTS-1:0] slot_nondata_valid;         // [Rev 2.9 - Fix B12] Future IDLE/MGMT tracker
    reg [15:0]          slot_nondata_txfn [0:NUM_SLOTS-1];
    reg                 seq_synced;

    reg [8:0]           wr_word_idx;
    reg [8:0]           rd_word_idx;
    (* extract_enable = "no" *) reg [19:0] missing_holdoff_cnt;
    reg [11:0]          holdoff_cycle_cnt;          // [Rev 3.0 - Fix B13] Optical frame-duration cycle timer
    reg [6:0]           frame_frac_acc;             // 128-interval fractional accumulator (77/128 or 32/128)
    reg                 auto_tick_credit;           // Prevents double-count when nd_seq_adv follows auto_frame_tick
    reg                 rd_is_last_word_q;          // [Rev K10.1] Coherent registered (rd_word_idx == WORDS_PER_FRAME - 1)
    reg                 holdoff_cyc_end_q;          // [Rev K10.1] Coherent registered (holdoff_cycle_cnt == cur_frame_limit_cycles - 1)
    reg                 holdoff_last_step_q;        // [Rev K10.1] Coherent registered ((missing_holdoff_cnt + 1) >= HOLDOFF_EXPIRY_LIMIT)

    // [Rev 3.2] Atomic DATA Admission Reservation, Non-DATA Run Compression & Deferred-NAK State
    (* extract_enable = "no" *) reg [9:0] expected_data_seq;
    (* extract_enable = "no" *) reg admit_wr_en_q;
    reg [15:0]          admit_wr_txfn_q;
    reg                 nd_run_valid;
    (* extract_enable = "no" *) reg [15:0] nd_run_start;
    reg [15:0]          nd_run_end;
    // [Rev K12.1] 1-FF OOW Enqueue Stage + Dedicated Low-Fanout NAK Shadow Array
    (* extract_enable = "no" *) reg [7:0] oow_stored_valid;
    (* max_fanout = 8 *) reg [15:0] oow_stored_txfn [0:7];
    (* max_fanout = 8, extract_enable = "no" *) reg [15:0] oow_nak_txfn [0:7];
    (* shreg_extract = "no" *) reg        rx2_oow_enqueue_q;
    (* shreg_extract = "no" *) reg [7:0]  rx2_oow_grant_q;
    (* keep = "true", max_fanout = 8, shreg_extract = "no" *) reg [15:0] rx2_oow_tag_q;
    (* keep = "true", max_fanout = 8, shreg_extract = "no" *) reg [15:0] rx2_oow_nak_tag_q;
    wire [7:0]  rx2_oow_forward = rx2_oow_enqueue_q ? rx2_oow_grant_q : 8'd0;
    wire [7:0]  oow_pend_valid  = oow_stored_valid | rx2_oow_forward;
    wire [15:0] oow_pend_txfn     [0:7];
    wire [15:0] oow_nak_pend_txfn [0:7];
    genvar rx2_row;
    generate for (rx2_row=0; rx2_row<8; rx2_row=rx2_row+1) begin : gen_rx2_oow_view
        assign oow_pend_txfn[rx2_row]     = rx2_oow_forward[rx2_row] ? rx2_oow_tag_q     : oow_stored_txfn[rx2_row];
        assign oow_nak_pend_txfn[rx2_row] = rx2_oow_forward[rx2_row] ? rx2_oow_nak_tag_q : oow_nak_txfn[rx2_row];
    end endgenerate
    (* extract_enable = "no", max_fanout = 16 *) reg [11:0] j_expected_page_next_q;
    (* extract_enable = "no" *) reg exp_page_not_fff_q;

    wire [3:0]  in_slot_idx          = rx_txfn_in[3:0];
    wire [3:0]  nd_slot_idx          = non_data_txfn[3:0];
    // [Rev K9.R1] A coherent one-hot copy moves expected-slot decode to
    // the state-update edge. Every expected_txfn assignment below has the same
    // priority and also updates this copy; no protocol state is delayed.
    (* extract_enable = "no", max_fanout = 16 *) reg [NUM_SLOTS-1:0] k9r1_expected_slot_oh;
    (* extract_enable = "no", max_fanout = 12 *) reg [15:0] expected_txfn_r;
    // [Rev K29] 0-LUT registered page-match flags + 1-FF wr_is_word0_q predecode
    (* extract_enable = "no", shreg_extract = "no" *) reg [NUM_SLOTS-1:0] k29_data_page_eq_q;
    (* extract_enable = "no", shreg_extract = "no" *) reg [NUM_SLOTS-1:0] k29_nd_page_eq_q;
    (* extract_enable = "no", shreg_extract = "no" *) reg                 k29_wr_is_word0_q;
    always @(*) expected_txfn = expected_txfn_r;
    function [NUM_SLOTS-1:0] k9r1_decode_expected_slot;
        input [15:0] value;
        begin
            k9r1_decode_expected_slot = {{(NUM_SLOTS-1){1'b0}},1'b1} << value[3:0];
        end
    endfunction
    wire [3:0]  exp_slot_idx         = expected_txfn[3:0];
    wire [15:0] seq_delta            = rx_txfn_in - expected_txfn;
    wire [15:0] nd_seq_delta         = non_data_txfn - expected_txfn;
    wire        nd_is_forward_or_cur = (!seq_synced) || (nd_seq_delta < 16'h8000);
    wire        eff_nd_seq_adv       = nd_seq_adv && nd_is_forward_or_cur;
    wire        is_expected_in_order = (!seq_synced) || (rx_txfn_in == expected_txfn);
    wire        is_within_window     = is_expected_in_order || (seq_delta < NUM_SLOTS);

    // [Rev 2.8 - Fix A06] Ingress port is always ready to absorb incoming frames into BRAM
    assign s_axis_tready = 1'b1;

    // Each row compares only its own stored low nibble with a constant.
    // An initial RAM word writes its row's tag. A terminal write without
    // an initial word for this row must preserve the existing tag identity.
    generate
        for (tag_row=0; tag_row<NUM_SLOTS; tag_row=tag_row+1) begin : gen_k10_row_identity
            assign row_tag_matches[tag_row] = (slot_txfn[tag_row][3:0] == tag_row[3:0]);
        end
    endgenerate

    function [3:0] k10_page_eq_groups;
        input [11:0] a;
        input [11:0] b;
        begin
            k10_page_eq_groups = {(a[11:9] == b[11:9]), (a[8:6] == b[8:6]),
                                  (a[5:3]  == b[5:3]),  (a[2:0] == b[2:0])};
        end
    endfunction

    function k6_lt9;
        input [8:0] a;
        input [8:0] b;
        reg [2:0] lt, eq;
        begin
            lt = {a[8:6] < b[8:6], a[5:3] < b[5:3], a[2:0] < b[2:0]};
            eq = {a[8:6] == b[8:6], a[5:3] == b[5:3], a[2:0] == b[2:0]};
            k6_lt9 = lt[2] | (eq[2] & lt[1]) | (eq[2] & eq[1] & lt[0]);
        end
    endfunction

    // [Rev G.1] Resolve narrow local predicates before selecting a slot.
    // [Rev K.2] Permit absorption of intermediate one-bit predicates. KEEP
    // on each serial boundary forced additional LUT levels in K.1. Retain
    // all tag checks, arrays and ownership state, including simulation semantics.
    wire [NUM_SLOTS-1:0] expected_slot_hit;
    wire [NUM_SLOTS-1:0] expected_terminal_hit;
    // [Rev H.1] Select completed local predicates, not wide counter/tag buses.
    wire [NUM_SLOTS-1:0] expected_word_hit;
    wire [NUM_SLOTS-1:0] drain_realign_slot_hit;
    wire [9:0] c_dseq_after_drain;
    wire [NUM_SLOTS-1:0] commit_slot_hit;
    wire [NUM_SLOTS-1:0] drained_sequence_hit;
    genvar slot_cmp;
    generate
        for (slot_cmp = 0; slot_cmp < NUM_SLOTS; slot_cmp = slot_cmp + 1) begin : gen_slot_qualification
            // [Rev K.3] Keep the constant-slot predicates independent of
            // expected_txfn[3:0] until the final one-bit selection. Do not
            // assume slot_txfn[3:0] equals the physical slot: validate it.
            wire [3:0] local_slot_number = slot_cmp;
            wire [3:0] hw_page_eq_g = k10_page_eq_groups(slot_txfn[slot_cmp][15:4], expected_txfn[15:4]);
            wire k9r2_current_page_hit;
            if (SIM_MODE == 0) begin : gen_hw_registered_tag_match
                assign k9r2_current_page_hit = (NUM_SLOTS == 16) ? k29_data_page_eq_q[slot_cmp] : (&hw_page_eq_g);
            end else begin : gen_sim_page_cache
                assign k9r2_current_page_hit = slot_eq_curr_page_q[slot_cmp];
            end
            wire local_tag_present =
                ((SIM_MODE == 0 && NUM_SLOTS == 16) ?
                 (slot_occupied_q[slot_cmp] && k29_data_page_eq_q[slot_cmp]) :
                 ((slot_valid[slot_cmp] || slot_receiving[slot_cmp]) &&
                  k9r2_current_page_hit &&
                  (slot_txfn[slot_cmp][3:0] == local_slot_number)));
            wire local_terminal_ready = local_tag_present &&
                slot_terminal_word_ready[slot_cmp];
            wire k6_word_count_ready;
`ifdef SYNTHESIS
            assign k6_word_count_ready = k6_lt9(rd_word_idx, slot_wr_cnt[slot_cmp]);
`else
            assign k6_word_count_ready = ((^{rd_word_idx, slot_wr_cnt[slot_cmp]}) === 1'bx) ?
                (rd_word_idx < slot_wr_cnt[slot_cmp]) : k6_lt9(rd_word_idx, slot_wr_cnt[slot_cmp]);
`endif
            wire local_word_ready = local_tag_present && k6_word_count_ready;
            if (NUM_SLOTS == 16) begin : gen_cached_expected_tag
`ifdef SYNTHESIS
                // [Rev K10.1] Strictly 2 LUT6 levels from slot_txfn_reg to expected_*_hit!
                assign expected_slot_hit[slot_cmp] = (SIM_MODE == 0 && NUM_SLOTS == 16) ?
                    (k29_data_page_eq_q[slot_cmp] && slot_occupied_q[slot_cmp] && k9r1_expected_slot_oh[slot_cmp]) :
                    ((SIM_MODE == 0) ?
                     ((&hw_page_eq_g) && slot_occupied_q[slot_cmp] && k9r1_expected_slot_oh[slot_cmp]) :
                     (k9r1_expected_slot_oh[slot_cmp] && local_tag_present));
                assign expected_terminal_hit[slot_cmp] = (SIM_MODE == 0 && NUM_SLOTS == 16) ?
                    (k29_data_page_eq_q[slot_cmp] && slot_terminal_word_ready[slot_cmp] && slot_occupied_q[slot_cmp] && k9r1_expected_slot_oh[slot_cmp]) :
                    ((SIM_MODE == 0) ?
                     ((&hw_page_eq_g) && slot_terminal_word_ready[slot_cmp] && slot_occupied_q[slot_cmp] && k9r1_expected_slot_oh[slot_cmp]) :
                     (k9r1_expected_slot_oh[slot_cmp] && local_terminal_ready));
                assign expected_word_hit[slot_cmp] =
                    k9r1_expected_slot_oh[slot_cmp] && local_word_ready;
`else
                wire selector_unknown =
                    (^{exp_slot_idx, slot_txfn[slot_cmp][3:0]}) === 1'bx;
                wire original_slot_hit = (exp_slot_idx == slot_cmp) &&
                    (slot_valid[slot_cmp] || slot_receiving[slot_cmp]) &&
                    k9r2_current_page_hit &&
                    (slot_txfn[slot_cmp][3:0] == expected_txfn[3:0]);
                assign expected_slot_hit[slot_cmp] = selector_unknown ?
                    original_slot_hit : (k9r1_expected_slot_oh[slot_cmp] && local_tag_present);
                assign expected_terminal_hit[slot_cmp] = selector_unknown ?
                    (original_slot_hit && slot_terminal_word_ready[slot_cmp]) :
                    (k9r1_expected_slot_oh[slot_cmp] && local_terminal_ready);
                assign expected_word_hit[slot_cmp] = selector_unknown ?
                    (original_slot_hit && (rd_word_idx < slot_wr_cnt[slot_cmp])) :
                    (k9r1_expected_slot_oh[slot_cmp] && local_word_ready);
`endif
            end else begin : gen_original_expected_tag
                assign expected_slot_hit[slot_cmp] =
                    (exp_slot_idx == slot_cmp) &&
                    (slot_valid[slot_cmp] || slot_receiving[slot_cmp]) &&
                    (slot_txfn[slot_cmp] == expected_txfn);
                assign expected_terminal_hit[slot_cmp] =
                    expected_slot_hit[slot_cmp] && slot_terminal_word_ready[slot_cmp];
                assign expected_word_hit[slot_cmp] = expected_slot_hit[slot_cmp] &&
                    (rd_word_idx < slot_wr_cnt[slot_cmp]);
            end
            assign commit_slot_hit[slot_cmp] =
                (data_commit_txfn[3:0] == slot_cmp) &&
                (slot_valid[slot_cmp] || slot_receiving[slot_cmp]) &&
                (slot_txfn[slot_cmp] == data_commit_txfn);
            wire [9:0] next_data_sequence = (NUM_SLOTS == 16) ?
                slot_next_dseq_q[10*slot_cmp +: 10] : (slot_data_seq[slot_cmp] + 10'd1);
            assign drained_sequence_hit[slot_cmp] =
                ((NUM_SLOTS == 16) ? k9r1_expected_slot_oh[slot_cmp] : (exp_slot_idx == slot_cmp)) &&
                (eff_commit_seq == next_data_sequence);
            // [Rev H.1] During a terminal drain, this slot is necessarily valid
            // or receiving. Realignment additionally requires no receiving slot;
            // therefore its idle-after-drain test is exactly no OTHER valid slot.
            wire k6_realign_slot_prepared = local_terminal_ready &&
                ((slot_valid & ~({{(NUM_SLOTS-1){1'b0}}, 1'b1} << slot_cmp)) ==
                 {NUM_SLOTS{1'b0}});
            wire local_realign_ready = k6_realign_slot_prepared &&
                (eff_commit_seq == next_data_sequence);
            if (NUM_SLOTS == 16) begin : gen_local_realign_selection
`ifdef SYNTHESIS
                assign drain_realign_slot_hit[slot_cmp] =
                    k9r1_expected_slot_oh[slot_cmp] && local_realign_ready;
`else
                assign drain_realign_slot_hit[slot_cmp] =
                    ((^{exp_slot_idx, slot_txfn[slot_cmp][3:0]}) === 1'bx) ?
                    (expected_terminal_hit[slot_cmp] &&
                     (eff_commit_seq == next_data_sequence) &&
                     ((slot_valid & ~({{(NUM_SLOTS-1){1'b0}}, 1'b1} << slot_cmp)) ==
                      {NUM_SLOTS{1'b0}})) :
                    ((exp_slot_idx == slot_cmp) && local_realign_ready);
`endif
            end else begin : gen_original_realign_selection
                assign drain_realign_slot_hit[slot_cmp] =
                    expected_terminal_hit[slot_cmp] &&
                    (eff_commit_seq == next_data_sequence) &&
                    ((slot_valid & ~({{(NUM_SLOTS-1){1'b0}}, 1'b1} << slot_cmp)) ==
                     {NUM_SLOTS{1'b0}});
            end
        end
    endgenerate

    // Check whether expected_txfn slot has DATA available to drain (cut-through or complete).
    wire exp_slot_matches;
    wire exp_terminal_matches;
    wire commit_slot_matches;
    wire drained_data_sequence_matches;
    generate
        if (NUM_SLOTS != 16) begin : gen_legacy_slot_selection
            // [Rev G.1] Retain the exact legacy selector for other parameter
            // overrides, including known out-of-range index behavior. The
            // frozen 16-slot hardware uses the parallel branch below.
            assign exp_slot_matches = seq_synced &&
                (slot_valid[exp_slot_idx] || slot_receiving[exp_slot_idx]) &&
                (slot_txfn[exp_slot_idx] == expected_txfn);
            assign exp_terminal_matches = exp_slot_matches && slot_terminal_word_ready[exp_slot_idx];
            assign commit_slot_matches = seq_synced &&
                (slot_valid[data_commit_txfn[3:0]] || slot_receiving[data_commit_txfn[3:0]]) &&
                (slot_txfn[data_commit_txfn[3:0]] == data_commit_txfn);
            assign drained_data_sequence_matches = (eff_commit_seq == c_dseq_after_drain);
        end else begin : gen_parallel_slot_selection
`ifdef SYNTHESIS
    assign exp_slot_matches = seq_synced && (|expected_slot_hit);
    assign exp_terminal_matches = seq_synced && (|expected_terminal_hit);
    assign commit_slot_matches = seq_synced && (|commit_slot_hit);
    assign drained_data_sequence_matches = |drained_sequence_hit;
`else
    // Unknown variable indices in the reference array return X. Retain that
    // simulation contract instead of turning an unknown index into no match.
    assign exp_slot_matches = ((^exp_slot_idx) === 1'bx) ?
        (seq_synced && (slot_valid[exp_slot_idx] || slot_receiving[exp_slot_idx]) &&
         (slot_txfn[exp_slot_idx] == expected_txfn)) :
        (seq_synced && (|expected_slot_hit));
    assign exp_terminal_matches = ((^exp_slot_idx) === 1'bx) ?
        (exp_slot_matches && slot_terminal_word_ready[exp_slot_idx]) :
        (seq_synced && (|expected_terminal_hit));
    assign commit_slot_matches = ((^data_commit_txfn[3:0]) === 1'bx) ?
        (seq_synced && (slot_valid[data_commit_txfn[3:0]] || slot_receiving[data_commit_txfn[3:0]]) &&
         (slot_txfn[data_commit_txfn[3:0]] == data_commit_txfn)) :
        (seq_synced && (|commit_slot_hit));
    assign drained_data_sequence_matches = ((^exp_slot_idx) === 1'bx) ?
        (eff_commit_seq == c_dseq_after_drain) : (|drained_sequence_hit);
`endif
        end
    endgenerate
    wire exp_word_avail;
    generate
        if (NUM_SLOTS != 16) begin : gen_legacy_word_availability
            assign exp_word_avail = exp_slot_matches && (rd_word_idx < slot_wr_cnt[exp_slot_idx]);
        end else begin : gen_parallel_word_availability
`ifdef SYNTHESIS
            assign exp_word_avail = seq_synced && (|expected_word_hit);
`else
            assign exp_word_avail = ((^exp_slot_idx) === 1'bx) ?
                (exp_slot_matches && (rd_word_idx < slot_wr_cnt[exp_slot_idx])) :
                (seq_synced && (|expected_word_hit));
`endif
        end
    endgenerate

    // [Rev K.4, 2026-11-16 KST] Borrow lookahead for modular predicates.
    // A three-bit comparison fits one six-input Boolean decision. Form the
    // lower-part borrow from five parallel groups instead of subtracting a
    // complete 16-bit word only to inspect its sign. These are combinational
    // functions: no protocol state, parameter, pipeline or latency is added.
    function k4_lt15_grouped;
        input [14:0] a;
        input [14:0] b;
        reg [4:0] lt;
        reg [4:0] eq;
        begin
            lt = {a[14:12] < b[14:12], a[11:9] < b[11:9],
                  a[8:6] < b[8:6], a[5:3] < b[5:3], a[2:0] < b[2:0]};
            eq = {a[14:12] == b[14:12], a[11:9] == b[11:9],
                  a[8:6] == b[8:6], a[5:3] == b[5:3], a[2:0] == b[2:0]};
            k4_lt15_grouped = lt[4] | (eq[4] & lt[3]) |
                (eq[4] & eq[3] & lt[2]) |
                (eq[4] & eq[3] & eq[2] & lt[1]) |
                (eq[4] & eq[3] & eq[2] & eq[1] & lt[0]);
        end
    endfunction
    function k4_lt13_grouped;
        input [12:0] a;
        input [12:0] b;
        reg [4:0] lt;
        reg [4:0] eq;
        begin
            lt = {(!a[12] & b[12]), a[11:9] < b[11:9],
                  a[8:6] < b[8:6], a[5:3] < b[5:3], a[2:0] < b[2:0]};
            eq = {(a[12] == b[12]), a[11:9] == b[11:9],
                  a[8:6] == b[8:6], a[5:3] == b[5:3], a[2:0] == b[2:0]};
            k4_lt13_grouped = lt[4] | (eq[4] & lt[3]) |
                (eq[4] & eq[3] & lt[2]) |
                (eq[4] & eq[3] & eq[2] & lt[1]) |
                (eq[4] & eq[3] & eq[2] & eq[1] & lt[0]);
        end
    endfunction
    function k4_eq13_increment;
        input [12:0] a;
        input [12:0] b;
        reg [12:0] incremented;
        begin
            incremented[2:0] = b[2:0] + 3'd1;
            incremented[5:3] = b[5:3] + {2'b00, (&b[2:0])};
            incremented[8:6] = b[8:6] + {2'b00, (&b[5:0])};
            incremented[11:9] = b[11:9] + {2'b00, (&b[8:0])};
            incremented[12] = b[12] ^ (&b[11:0]);
            k4_eq13_increment = (a == incremented);
        end
    endfunction
    wire k4_nd_from_start_binary = !(expected_txfn[15] ^ nd_run_start[15] ^
        k4_lt15_grouped(expected_txfn[14:0], nd_run_start[14:0]));
    wire k4_nd_to_end_binary = !(nd_run_end[15] ^ expected_txfn[15] ^
        k4_lt15_grouped(nd_run_end[14:0], expected_txfn[14:0]));
    wire k4_nd_from_start;
    wire k4_nd_to_end;
`ifdef SYNTHESIS
    assign k4_nd_from_start = k4_nd_from_start_binary;
    assign k4_nd_to_end = k4_nd_to_end_binary;
`else
    // Subtraction makes the complete result unknown if any operand bit is
    // unknown. A lexicographic comparison can resolve earlier; keep exactly
    // the original simulation contract on those inputs.
    assign k4_nd_from_start = ((^{expected_txfn, nd_run_start}) === 1'bx) ?
        ((expected_txfn - nd_run_start) < 16'h8000) : k4_nd_from_start_binary;
    assign k4_nd_to_end = ((^{nd_run_end, expected_txfn}) === 1'bx) ?
        ((nd_run_end - expected_txfn) < 16'h8000) : k4_nd_to_end_binary;
`endif

    // [Rev K10.1] Parallel one-hot non-DATA slot qualification (eliminates 16:1 MUXF7/MUXF8!)
    wire [NUM_SLOTS-1:0] nondata_expected_hit;
    genvar nd_s;
    generate
        for (nd_s = 0; nd_s < NUM_SLOTS; nd_s = nd_s + 1) begin : gen_nd_slot_hit
            wire [3:0] nd_page_eq_g = k10_page_eq_groups(slot_nondata_txfn[nd_s][15:4], expected_txfn[15:4]);
            wire nd_page_hit = (SIM_MODE == 0 && NUM_SLOTS == 16) ? k29_nd_page_eq_q[nd_s] : (&nd_page_eq_g);
            assign nondata_expected_hit[nd_s] =
                ((NUM_SLOTS == 16) ? k9r1_expected_slot_oh[nd_s] : (exp_slot_idx == nd_s)) &&
                slot_nondata_valid[nd_s] && nd_page_hit &&
                ((SIM_MODE == 0 && NUM_SLOTS == 16) ? 1'b1 : (slot_nondata_txfn[nd_s][3:0] == expected_txfn[3:0]));
        end
    endgenerate

    wire exp_is_nondata_hit;
    generate
        if (NUM_SLOTS == 16) begin : gen_parallel_nd_hit
`ifdef SYNTHESIS
            assign exp_is_nondata_hit = seq_synced && (!exp_slot_matches) && (|nondata_expected_hit);
`else
            assign exp_is_nondata_hit = ((^exp_slot_idx) === 1'bx) ?
                (seq_synced && (!exp_slot_matches) && slot_nondata_valid[exp_slot_idx] &&
                 (slot_nondata_txfn[exp_slot_idx] == expected_txfn)) :
                (seq_synced && (!exp_slot_matches) && (|nondata_expected_hit));
`endif
        end else begin : gen_legacy_nd_hit
            assign exp_is_nondata_hit = seq_synced && (!exp_slot_matches) &&
                                        slot_nondata_valid[exp_slot_idx] &&
                                        (slot_nondata_txfn[exp_slot_idx] == expected_txfn);
        end
    endgenerate

    wire exp_in_nd_run      = (SIM_MODE == 0) && seq_synced && (!exp_slot_matches) &&
                              nd_run_valid &&
                              k4_nd_from_start && k4_nd_to_end;

    wire eff_rd_is_last_word   = (SIM_MODE == 0) ? rd_is_last_word_q : (rd_word_idx == WORDS_PER_FRAME - 1);
    wire eff_holdoff_last_step = (SIM_MODE == 0) ? holdoff_last_step_q :
                                 ((missing_holdoff_cnt + 20'd1) >= HOLDOFF_EXPIRY_LIMIT);

    wire out_pipe_can_accept = (!k9_ord_valid) || out_ready;
    (* max_fanout = 16 *) wire drain_beat_now = exp_word_avail && out_pipe_can_accept;
    wire drain_finishing_now = out_pipe_can_accept && exp_terminal_matches && eff_rd_is_last_word;

    // [Rev K10.1] Direct per-slot clear removes 4-slot OR + AND round-trip on slot_wr_cnt/CE
    wire rx2_bank_mode;
    wire [NUM_SLOTS-1:0] rx2_clear_row;
    genvar rx2_slot;
    generate
        if (SIM_MODE == 0 && NUM_SLOTS == 16 && WORDS_PER_FRAME == 477) begin : gen_rx2_banked_clear
`ifdef SYNTHESIS
            assign rx2_bank_mode = 1'b1;
`else
            assign rx2_bank_mode = (^{rd_word_idx, exp_slot_idx, expected_word_hit,
                expected_terminal_hit, k9r1_expected_slot_oh, seq_synced, out_pipe_can_accept}) !== 1'bx;
`endif
            for (rx2_slot = 0; rx2_slot < NUM_SLOTS; rx2_slot = rx2_slot + 1) begin : gen_clr
                assign rx2_clear_row[rx2_slot] = out_pipe_can_accept && seq_synced &&
                    eff_rd_is_last_word && expected_terminal_hit[rx2_slot];
            end
        end else begin : gen_rx2_original_clear
            assign rx2_bank_mode = 1'b0;
            assign rx2_clear_row = {NUM_SLOTS{1'b0}};
        end
    endgenerate

    // 3. [Rev 3.2] ATOMIC WORD-478 COMMIT ADMISSION & DEFERRED-NAK ENGINE
    // =======================================================
    wire [15:0]      eff_exp_txfn_c      = drain_finishing_now ? (expected_txfn + 16'd1) : expected_txfn;
    wire [NUM_SLOTS-1:0] drain_clr_mask  = ({{(NUM_SLOTS-1){1'b0}}, 1'b1} << exp_slot_idx);

    // [Rev 3.3] Speculate both legal sequence states in parallel. All arithmetic
    // precedes selection by drain_finishing_now. In particular, a commit on the
    // final output-load edge must see the next TXFN and the newly released slot.
    wire [3:0]  c_slot              = data_commit_txfn[3:0];
    wire        c_slot_already_same = commit_slot_matches;
    wire        c_slot_free_keep    = !(slot_valid[c_slot] || slot_receiving[c_slot]);
    wire        c_slot_free_drain   = c_slot_free_keep || (c_slot == exp_slot_idx);
    wire [15:0] c_ahead_keep        = data_commit_txfn - expected_txfn;
    wire [15:0] c_ahead_drain       = data_commit_txfn - (expected_txfn + 16'd1);
    wire [15:0] c_behind_keep       = expected_txfn - data_commit_txfn;
    wire [15:0] c_behind_drain      = (expected_txfn + 16'd1) - data_commit_txfn;
    wire c_dup_keep, c_dup_drain;
    generate if (MAX_ARQ_AGE_FRAMES == 24576) begin : gen_k8_duplicate_age
        // -(a-b) mod 65536 is in [1,24576] iff (a-b) is in [40960,65535].
        wire keep_binary = c_slot_already_same || (seq_synced && (k_age_keep_high >= 3'd5));
        wire drain_binary = c_slot_already_same || (seq_synced && (k_age_drain_high >= 3'd5));
`ifdef SYNTHESIS
        assign c_dup_keep = keep_binary;
        assign c_dup_drain = drain_binary;
`else
        wire unknown_age = (^{data_commit_txfn,expected_txfn,seq_synced,c_slot_already_same}) === 1'bx;
        assign c_dup_keep = unknown_age ? (c_slot_already_same || (seq_synced &&
            (c_behind_keep != 16'd0) && (c_behind_keep <= MAX_ARQ_AGE_FRAMES))) : keep_binary;
        assign c_dup_drain = unknown_age ? (c_slot_already_same || (seq_synced &&
            (c_behind_drain != 16'd0) && (c_behind_drain <= MAX_ARQ_AGE_FRAMES))) : drain_binary;
`endif
    end else begin : gen_k8_duplicate_generic
        assign c_dup_keep = c_slot_already_same || (seq_synced &&
            (c_behind_keep != 16'd0) && (c_behind_keep <= MAX_ARQ_AGE_FRAMES));
        assign c_dup_drain = c_slot_already_same || (seq_synced &&
            (c_behind_drain != 16'd0) && (c_behind_drain <= MAX_ARQ_AGE_FRAMES));
    end endgenerate
    wire        c_in_win_keep      = (!seq_synced) ||
                                      ((c_ahead_keep < NUM_SLOTS) && c_slot_free_keep && !c_dup_keep);
    wire        c_in_win_drain     = (!seq_synced) ||
                                      ((c_ahead_drain < NUM_SLOTS) && c_slot_free_drain && !c_dup_drain);
    wire        c_no_receiving     = (slot_receiving == {NUM_SLOTS{1'b0}});
    wire        c_idle_keep        = c_no_receiving && (slot_valid == {NUM_SLOTS{1'b0}});
    wire        c_idle_drain       = c_no_receiving &&
                                      ((slot_valid == {NUM_SLOTS{1'b0}}) || (slot_valid == drain_clr_mask));
    assign c_dseq_after_drain = (NUM_SLOTS == 16) ?
        slot_next_dseq_q[10*exp_slot_idx +: 10] : (slot_data_seq[exp_slot_idx] + 10'd1);

    // A pure non-DATA gap may be crossed only when no predecessor DATA remains
    // and the incoming Table 2-18 sequence is the exact expected DATA sequence.
    wire c_realign_keep = seq_synced && !c_dup_keep && c_idle_keep &&
                           eff_commit_has_ab && (eff_commit_seq == expected_data_seq) &&
                           (c_ahead_keep != 16'd0) && (c_ahead_keep <= MAX_ARQ_AGE_FRAMES);
    wire c_realign_drain = seq_synced && !c_dup_drain && c_idle_drain &&
                            eff_commit_has_ab && drained_data_sequence_matches &&
                            (c_ahead_drain != 16'd0) && (c_ahead_drain <= MAX_ARQ_AGE_FRAMES);
    // [Rev J.1] Admission uses an explicitly 16-bit modular delta. Its next
    // page therefore wraps at FFF, unlike the widened OOW scan below. The
    // free-slot/idle conditions make the duplicate gate redundant on a selected
    // legal branch. A terminal drain proves the released slot owns expected_txfn.
    wire [15:0] j_expected_after_drain = expected_txfn + 16'd1;
    wire [11:0] j_expected_page_next = (SIM_MODE == 0) ? j_expected_page_next_q : (expected_txfn[15:4] + 12'd1);
    wire [11:0] j_drain_page_next = j_expected_after_drain[15:4] + 12'd1;
    wire j_window_keep =
        ((data_commit_txfn[15:4] == expected_txfn[15:4]) &&
         (data_commit_txfn[3:0] >= expected_txfn[3:0])) ||
        ((data_commit_txfn[15:4] == j_expected_page_next) &&
         (data_commit_txfn[3:0] < expected_txfn[3:0]));
    // [Rev K.4] After a terminal drain, delta_keep must be in [1,16].
    // This is the same modulo-16-bit window as delta_drain in [0,15],
    // evaluated directly from the current page/nibble without expected+1.
    wire j_window_drain =
        ((data_commit_txfn[15:4] == expected_txfn[15:4]) &&
         (data_commit_txfn[3:0] > expected_txfn[3:0])) ||
        ((data_commit_txfn[15:4] == j_expected_page_next) &&
         (data_commit_txfn[3:0] <= expected_txfn[3:0]));
    wire j_in_win_keep = (!seq_synced) || (j_window_keep && c_slot_free_keep);
    wire j_in_win_drain = (!seq_synced) || (j_window_drain && c_slot_free_drain);
    // [Rev K.1] For delta=(a-b) mod 65536, split delta at bit 13. The
    // low subtraction is needed only for its borrow/equality; the three high
    // bits distinguish delta < 0x6000 from the inclusive endpoint 0x6000.
    // All widths are explicit. These helpers belong ONLY to the 16-bit modular
    // realignment cone, not the context-widened OOW comparisons below.
    // [Rev K23.1] Strictly 3-LUT6 half-borrow age decode (0 CARRY8 / 0 extra subtractors)
    wire [2:0] k23_d_hi   = data_commit_txfn[15:13] - expected_txfn[15:13];
    wire       k23_lt4    = (!data_commit_txfn[12]) & expected_txfn[12];
    wire       k23_eq4    = (data_commit_txfn[12] == expected_txfn[12]);
    wire       k23_lt3    = (data_commit_txfn[11:9] <  expected_txfn[11:9]);
    wire       k23_eq3    = (data_commit_txfn[11:9] == expected_txfn[11:9]);
    wire       k23_lt2    = (data_commit_txfn[8:6]  <  expected_txfn[8:6]);
    wire       k23_eq2    = (data_commit_txfn[8:6]  == expected_txfn[8:6]);
    wire       k23_lt1    = (data_commit_txfn[5:3]  <  expected_txfn[5:3]);
    wire       k23_eq1    = (data_commit_txfn[5:3]  == expected_txfn[5:3]);
    wire       k23_lt0    = (data_commit_txfn[2:0]  <  expected_txfn[2:0]);
    wire       k23_eq0    = (data_commit_txfn[2:0]  == expected_txfn[2:0]);
    wire       k23_le0    = (data_commit_txfn[2:0]  <= expected_txfn[2:0]);
    wire       k23_lt_hi3 = k23_lt4 | (k23_eq4 & k23_lt3) | (k23_eq4 & k23_eq3 & k23_lt2);
    wire       k23_lt_lo2 = k23_eq4 & k23_eq3 & k23_eq2 & (k23_lt1 | (k23_eq1 & k23_lt0));
    wire       k23_le_lo2 = k23_eq4 & k23_eq3 & k23_eq2 & (k23_lt1 | (k23_eq1 & k23_le0));
    wire       k23_low_eq = k23_eq4 & k23_eq3 & k23_eq2 & k23_eq1 & k23_eq0;
    wire [2:0] k_age_keep_high  = k23_d_hi - {2'b00, (k23_lt_hi3 | k23_lt_lo2)};
    wire [2:0] k_age_drain_high = k23_d_hi - {2'b00, (k23_lt_hi3 | k23_le_lo2)};
    wire k_realign_age_keep =
        (k_age_keep_high == 3'd0) ? (!k23_low_eq) :
        ((k_age_keep_high < 3'd3) ? 1'b1 :
        ((k_age_keep_high == 3'd3) ? k23_low_eq : 1'b0));
    wire k4_age_drain_low_zero =
        k4_eq13_increment(data_commit_txfn[12:0], expected_txfn[12:0]);
    wire k_realign_age_drain =
        (k_age_drain_high == 3'd0) ? (!k4_age_drain_low_zero) :
        ((k_age_drain_high < 3'd3) ? 1'b1 :
        ((k_age_drain_high == 3'd3) ? k4_age_drain_low_zero : 1'b0));
    wire j_realign_keep_fast_g = (!drain_finishing_now) && seq_synced && c_idle_keep &&
        eff_commit_has_ab && (eff_commit_seq == expected_data_seq);
    wire j_realign_drain_fast_g = drain_finishing_now && c_no_receiving &&
        eff_commit_has_ab && drained_data_sequence_matches && c_idle_drain;
    wire j_realign_keep = seq_synced && c_idle_keep && eff_commit_has_ab &&
        (eff_commit_seq == expected_data_seq) && k_realign_age_keep;
    wire j_drain_realign_event = j_realign_drain_fast_g && k_realign_age_drain;
    wire j_realign_local = (j_realign_keep_fast_g && k_realign_age_keep) ||
                           (j_realign_drain_fast_g && k_realign_age_drain);
    wire j_accept_local = ((!drain_finishing_now) ? j_in_win_keep : j_in_win_drain) || j_realign_local;
    wire        c_is_dup            = drain_finishing_now ? c_dup_drain : c_dup_keep;
    // [Rev H.1] This post-drain realignment event already includes the terminal
    // drain. Local tag/sequence/sole-slot tests precede one reduction boundary.
    wire c_drain_realign_event = seq_synced &&
        out_pipe_can_accept && eff_rd_is_last_word &&
        c_no_receiving && eff_commit_has_ab && !c_dup_drain &&
        (c_ahead_drain != 16'd0) && (c_ahead_drain <= MAX_ARQ_AGE_FRAMES) &&
        (|drain_realign_slot_hit);
    wire c_accept_keep = c_in_win_keep || c_realign_keep;
    wire c_accept_local = (!drain_finishing_now && c_accept_keep) ||
                          (drain_finishing_now && c_in_win_drain) || c_drain_realign_event;
    wire c_realign_local = (!drain_finishing_now && c_realign_keep) || c_drain_realign_event;
    wire c_pure_idle_realign;
    wire c_will_accept;
    generate
        if (NUM_SLOTS != 16) begin : gen_legacy_admission_selection
            assign c_pure_idle_realign = drain_finishing_now ? c_realign_drain : c_realign_keep;
            assign c_will_accept = drain_finishing_now ? (c_in_win_drain || c_realign_drain) :
                                                       (c_in_win_keep || c_realign_keep);
        end else begin : gen_local_admission_selection
`ifdef SYNTHESIS
            assign c_pure_idle_realign = j_realign_local;
            assign c_will_accept = j_accept_local;
`else
            // Do not strengthen an unknown reference condition through a
            // two-state Boolean identity. Retain its exact four-state result.
            wire admission_unknown = (^{drain_finishing_now, c_in_win_keep,
                c_in_win_drain, c_realign_keep, c_realign_drain,
                c_drain_realign_event, seq_synced, data_commit_txfn,
                expected_txfn, slot_valid, slot_receiving, c_slot_already_same,
                expected_data_seq, eff_commit_seq, eff_commit_has_ab}) === 1'bx;
            assign c_pure_idle_realign = admission_unknown ?
                (drain_finishing_now ? c_realign_drain : c_realign_keep) : j_realign_local;
            assign c_will_accept = admission_unknown ?
                (drain_finishing_now ? (c_in_win_drain || c_realign_drain) :
                                      (c_in_win_keep || c_realign_keep)) : j_accept_local;
`endif
        end
    endgenerate
    wire [15:0] c_ahead_delta       = drain_finishing_now ? c_ahead_drain : c_ahead_keep;

    // [Rev G.1] For the frozen age limit below half the 16-bit sequence space,
    // a distance in [NUM_SLOTS, MAX_ARQ_AGE_FRAMES] cannot also be a past-age
    // duplicate. In this band, in-window acceptance is false for a synchronized
    // receiver; only slot-identity duplication or pure-IDLE realignment blocks
    // OOW insertion. Speculate both bands before the late final-drain select.
    wire k8_oow_band_keep, k8_oow_band_drain;
    generate if ((NUM_SLOTS == 16) && (MAX_ARQ_AGE_FRAMES == 24576)) begin : gen_k8_oow_band
        // Delta >=16 excludes the exact modular sixteen-word window.
        // Its upper bound includes 0x6000, including after-drain wrap.
        wire keep_binary = !j_window_keep && ((k_age_keep_high < 3'd3) ||
            ((k_age_keep_high == 3'd3) && k23_low_eq));
        wire drain_binary = !j_window_drain && ((k_age_drain_high < 3'd3) ||
            ((k_age_drain_high == 3'd3) && k4_age_drain_low_zero));
`ifdef SYNTHESIS
        assign k8_oow_band_keep = keep_binary;
        assign k8_oow_band_drain = drain_binary;
`else
        wire unknown_band = (^{data_commit_txfn,expected_txfn}) === 1'bx;
        assign k8_oow_band_keep = unknown_band ?
            ((c_ahead_keep >= NUM_SLOTS) && (c_ahead_keep <= MAX_ARQ_AGE_FRAMES)) : keep_binary;
        assign k8_oow_band_drain = unknown_band ?
            ((c_ahead_drain >= NUM_SLOTS) && (c_ahead_drain <= MAX_ARQ_AGE_FRAMES)) : drain_binary;
`endif
    end else begin : gen_k8_oow_band_generic
        assign k8_oow_band_keep = (c_ahead_keep >= NUM_SLOTS) && (c_ahead_keep <= MAX_ARQ_AGE_FRAMES);
        assign k8_oow_band_drain = (c_ahead_drain >= NUM_SLOTS) && (c_ahead_drain <= MAX_ARQ_AGE_FRAMES);
    end endgenerate
    wire c_oow_keep = seq_synced && !c_slot_already_same &&
                       k8_oow_band_keep &&
                       !(c_idle_keep && eff_commit_has_ab &&
                         (eff_commit_seq == expected_data_seq));
    wire c_oow_drain = seq_synced && !c_slot_already_same &&
                        k8_oow_band_drain &&
                        // [Rev I.1] This alternative is selected only for a
                        // terminal drain. Under that condition the local term
                        // already proves tag, terminal count and sole-valid slot.
                        !((NUM_SLOTS == 16) ?
                          (c_idle_drain && eff_commit_has_ab && drained_data_sequence_matches) :
                          (c_idle_drain && eff_commit_has_ab && drained_data_sequence_matches));
    wire c_oow_eligible;
    generate
        if (NUM_SLOTS != 16) begin : gen_legacy_oow_qualification
            assign c_oow_eligible = !c_pure_idle_realign && !c_will_accept && !c_is_dup &&
                (c_ahead_delta >= NUM_SLOTS) && (c_ahead_delta <= MAX_ARQ_AGE_FRAMES);
        end else begin : gen_parallel_oow_qualification
`ifdef SYNTHESIS
            assign c_oow_eligible = drain_finishing_now ? c_oow_drain : c_oow_keep;
`else
            // [Rev G.1] Speculative Boolean equality is a two-state identity.
            // An unknown final-drain selector can otherwise resolve two equal
            // predicates while the legacy selected arithmetic remains X. Use
            // the reference expression whenever its relevant inputs are not
            // known. This simulation guard adds no production hardware.
            wire qualification_unknown = (^{drain_finishing_now, seq_synced,
                c_slot_already_same, c_ahead_keep, c_ahead_drain, c_idle_keep,
                c_idle_drain, eff_commit_has_ab, eff_commit_seq,
                expected_data_seq, drained_data_sequence_matches}) === 1'bx;
            assign c_oow_eligible = qualification_unknown ?
                (!c_pure_idle_realign && !c_will_accept && !c_is_dup &&
                 (c_ahead_delta >= NUM_SLOTS) && (c_ahead_delta <= MAX_ARQ_AGE_FRAMES)) :
                (drain_finishing_now ? c_oow_drain : c_oow_keep);
`endif
        end
    endgenerate

    assign reorder_will_accept = (SIM_MODE != 0) ? 1'b1 : (eff_commit_valid && c_will_accept);
    reg skipped_head_valid_q;
    reg [15:0] skipped_head_tag_q;
    // The age test treats old tags as replays. A known expiry is different:
    // the skipped tag never entered storage and must not receive a positive ACK.
    assign reorder_is_dup = (SIM_MODE != 0) ? 1'b0 :
        (eff_commit_valid && c_is_dup &&
         !(skipped_head_valid_q && data_commit_txfn == skipped_head_tag_q));

    wire use_strict_admit_wr = (SIM_MODE == 0) && commit_port_connected;
    // [Rev K.3] Under the final equality guard, F(rx_txfn_in) equals
    // F(admit_wr_txfn_q). Compute the expensive window before the late input
    // metadata selection; do not remove equality or admission reservation.
    wire [15:0] k3_admit_delta = admit_wr_txfn_q - expected_txfn;
    wire [11:0] k3_admit_next_page = expected_txfn[15:4] + 12'd1;
    wire k6_admit_window_reference;
    generate
        if (NUM_SLOTS == 16) begin : gen_k6_admit_window_reference_16
            assign k6_admit_window_reference = (!seq_synced) ||
                ((admit_wr_txfn_q[15:4] == expected_txfn[15:4]) &&
                 (admit_wr_txfn_q[3:0] >= expected_txfn[3:0])) ||
                ((admit_wr_txfn_q[15:4] == k3_admit_next_page) &&
                 (admit_wr_txfn_q[3:0] < expected_txfn[3:0]));
        end else begin : gen_k6_admit_window_reference_generic
            assign k6_admit_window_reference = (!seq_synced) ||
                (admit_wr_txfn_q == expected_txfn) || (k3_admit_delta < NUM_SLOTS);
        end
    endgenerate
    (* extract_enable = "no" *) reg k6_admit_window_q;
    wire k3_admit_window;
    generate if (NUM_SLOTS == 16) begin : gen_k6_admit_cached
`ifdef SYNTHESIS
        assign k3_admit_window = k6_admit_window_q;
`else
        assign k3_admit_window = ((^{seq_synced, admit_wr_txfn_q, expected_txfn}) === 1'bx) ?
            k6_admit_window_reference : k6_admit_window_q;
`endif
    end else begin : gen_k6_admit_generic
        assign k3_admit_window = k6_admit_window_reference;
    end endgenerate
    wire k3_strict_write = in_valid && admit_wr_en_q &&
        (rx_txfn_in == admit_wr_txfn_q) && k3_admit_window;
    wire ram_wr_en;
`ifdef SYNTHESIS
    assign ram_wr_en = use_strict_admit_wr ? k3_strict_write :
        (in_valid && is_within_window);
`else
    // Substitution under equality must not strengthen an unknown match.
    wire k3_writer_unknown =
        (^{rx_txfn_in, admit_wr_txfn_q, expected_txfn, seq_synced}) === 1'bx;
    assign ram_wr_en = use_strict_admit_wr ?
        (k3_writer_unknown ?
         (in_valid && admit_wr_en_q && (rx_txfn_in == admit_wr_txfn_q) && is_within_window) :
         k3_strict_write) : (in_valid && is_within_window);
`endif
    wire [12:0] ram_wr_addr  = {in_slot_idx, wr_word_idx};
    // Match the original nine-bit counter arithmetic, including truncation.
    wire [8:0] terminal_count_next = wr_word_idx + 9'd1;

    // [Rev J.1] Parallel OOW eligibility precedes lowest-index arbitration.
    // Keep the unsized parameter's widened subtraction semantics. Numeric value
    // alone is insufficient: NUM_SLOTS=16'd16 intentionally retains the generic
    // 16-bit modular expression instead of the non-wrapping default shortcut.
    reg        oow_nak_rdy_found;
    reg [2:0]  oow_nak_rdy_idx;
    reg        oow_already_queued;
    reg        oow_free_found;
    reg [2:0]  oow_free_idx;
    wire [7:0] oow_ready_hit;
    wire [7:0] oow_duplicate_hit;
    wire [7:0] oow_free_hit;
    wire [7:0] oow_ready_grant;
    wire [7:0] oow_free_grant;
    // [Rev K13.1] Shared forwarded-tag predicates evaluated ONCE on rx2_oow_tag_q
    wire [3:0] k13_fwd_same_g    = k10_page_eq_groups(rx2_oow_tag_q[15:4], expected_txfn[15:4]);
    wire [3:0] k13_fwd_next_g    = k10_page_eq_groups(rx2_oow_tag_q[15:4], j_expected_page_next);
    wire       k13_fwd_same_page = (&k13_fwd_same_g) && (rx2_oow_tag_q[3:0] >= expected_txfn[3:0]);
    wire       k13_fwd_next_page = ((SIM_MODE == 0) ? exp_page_not_fff_q : (expected_txfn[15:4] != 12'hfff)) &&
                                   (&k13_fwd_next_g) && (rx2_oow_tag_q[3:0] < expected_txfn[3:0]);
    wire       k13_fwd_in_win    = ((NUM_SLOTS == 16) && (((16'h0000 - 16'hffff) < NUM_SLOTS) == 1'b0)) ?
                                   (k13_fwd_same_page || k13_fwd_next_page) :
                                   ((rx2_oow_tag_q - expected_txfn) < NUM_SLOTS);
    wire       k13_fwd_busy      = slot_valid[rx2_oow_tag_q[3:0]] || slot_receiving[rx2_oow_tag_q[3:0]];
    wire       k13_fwd_ready     = seq_synced && k13_fwd_in_win && !k13_fwd_busy;
    wire       k13_fwd_dup       = (rx2_oow_tag_q == data_commit_txfn);
    wire       k13_fwd_low_lt    = k4_lt15_grouped(rx2_oow_tag_q[14:0], expected_txfn[14:0]);
    wire       k13_fwd_low_eq    = (rx2_oow_tag_q[14:0] == expected_txfn[14:0]);
    wire       k13_fwd_retire_p  = (rx2_oow_tag_q[15] ^ expected_txfn[15]) ^
                                   (k13_fwd_low_lt || (drain_finishing_now && k13_fwd_low_eq));
    wire       k13_fwd_arrived   = k13_fwd_busy && (slot_txfn[rx2_oow_tag_q[3:0]] == rx2_oow_tag_q);

    genvar oow_entry;
    generate
        for (oow_entry = 0; oow_entry < 8; oow_entry = oow_entry + 1) begin : gen_oow_ready
            wire stored_in_window;
            if ((NUM_SLOTS == 16) &&
                (((16'h0000 - 16'hffff) < NUM_SLOTS) == 1'b0)) begin : gen_widened_window
                wire [3:0] oow_same_g = k10_page_eq_groups(oow_stored_txfn[oow_entry][15:4], expected_txfn[15:4]);
                wire [3:0] oow_next_g = k10_page_eq_groups(oow_stored_txfn[oow_entry][15:4], j_expected_page_next);
                wire same_page = (&oow_same_g) &&
                    (oow_stored_txfn[oow_entry][3:0] >= expected_txfn[3:0]);
                wire next_page = ((SIM_MODE == 0) ? exp_page_not_fff_q : (expected_txfn[15:4] != 12'hfff)) &&
                    (&oow_next_g) &&
                    (oow_stored_txfn[oow_entry][3:0] < expected_txfn[3:0]);
                assign stored_in_window = same_page || next_page;
            end else begin : gen_original_window
                assign stored_in_window = ((oow_stored_txfn[oow_entry] - expected_txfn) < NUM_SLOTS);
            end
            wire stored_slot_busy =
                slot_valid[oow_stored_txfn[oow_entry][3:0]] ||
                slot_receiving[oow_stored_txfn[oow_entry][3:0]];
            (* keep = "true" *) wire k23_stored_elig = oow_stored_valid[oow_entry] && seq_synced &&
                                                       (!stored_slot_busy) && (!rx2_oow_forward[oow_entry]);
            wire k23_fwd_elig = rx2_oow_forward[oow_entry] && k13_fwd_ready;
            wire stored_ready = oow_stored_valid[oow_entry] && seq_synced &&
                                stored_in_window && !stored_slot_busy;
            wire stored_dup   = oow_stored_valid[oow_entry] &&
                                (oow_stored_txfn[oow_entry] == data_commit_txfn);
            reg ready_local, duplicate_local, free_local;
            always @(*) begin
`ifdef SYNTHESIS
                ready_local     = k23_fwd_elig || (k23_stored_elig && stored_in_window);
                duplicate_local = rx2_oow_forward[oow_entry] ? k13_fwd_dup   : stored_dup;
                free_local      = !oow_pend_valid[oow_entry];
`else
                ready_local = 1'b0;
                duplicate_local = 1'b0;
                free_local = 1'b0;
                if (oow_pend_valid[oow_entry]) begin
                    if (oow_pend_txfn[oow_entry] == data_commit_txfn)
                        duplicate_local = 1'b1;
                    if (seq_synced && ((oow_pend_txfn[oow_entry] - expected_txfn) < NUM_SLOTS) &&
                        !slot_valid[oow_pend_txfn[oow_entry][3:0]] &&
                        !slot_receiving[oow_pend_txfn[oow_entry][3:0]])
                        ready_local = 1'b1;
                end else begin
                    free_local = 1'b1;
                end
`endif
            end
            assign oow_ready_hit[oow_entry] = ready_local;
            assign oow_duplicate_hit[oow_entry] = duplicate_local;
            assign oow_free_hit[oow_entry] = free_local;
            if (oow_entry == 0) begin : gen_first_entry
                assign oow_ready_grant[oow_entry] = oow_ready_hit[oow_entry];
                assign oow_free_grant[oow_entry] = oow_free_hit[oow_entry];
            end else begin : gen_later_entry
                assign oow_ready_grant[oow_entry] = oow_ready_hit[oow_entry] &&
                    !(|oow_ready_hit[oow_entry-1:0]);
                assign oow_free_grant[oow_entry] = oow_free_hit[oow_entry] &&
                    !(|oow_free_hit[oow_entry-1:0]);
            end
        end
    endgenerate
    always @(*) begin
        oow_nak_rdy_found = |oow_ready_hit;
        oow_already_queued = |oow_duplicate_hit;
        oow_free_found = |oow_free_hit;
        oow_nak_rdy_idx = {|(oow_ready_grant & 8'hf0),
                           |(oow_ready_grant & 8'hcc),
                           |(oow_ready_grant & 8'haa)};
        oow_free_idx = {|(oow_free_grant & 8'hf0),
                       |(oow_free_grant & 8'hcc),
                       |(oow_free_grant & 8'haa)};
    end
    assign reorder_oow_nak_valid = (SIM_MODE == 0) && oow_nak_rdy_found;
    // [Rev K.3] Balanced 8 -> 4 -> 2 -> 1 selection carries validity and
    // payload together. A lower-numbered ready entry always wins. Invalid
    // intermediate payloads are irrelevant; the no-hit result is entry zero.
    wire [3:0] k3_oow_pair_valid;
    wire [63:0] k3_oow_pair_payload;
    wire [1:0] k3_oow_half_valid;
    wire [31:0] k3_oow_half_payload;
    genvar k3_pair;
    generate
        for (k3_pair = 0; k3_pair < 4; k3_pair = k3_pair + 1) begin : gen_k3_oow_pair
            assign k3_oow_pair_valid[k3_pair] =
                oow_ready_hit[2*k3_pair] || oow_ready_hit[2*k3_pair+1];
            assign k3_oow_pair_payload[16*k3_pair +: 16] =
                oow_ready_hit[2*k3_pair] ? oow_nak_pend_txfn[2*k3_pair] :
                                         oow_nak_pend_txfn[2*k3_pair+1];
        end
        for (k3_pair = 0; k3_pair < 2; k3_pair = k3_pair + 1) begin : gen_k3_oow_half
            assign k3_oow_half_valid[k3_pair] =
                k3_oow_pair_valid[2*k3_pair] || k3_oow_pair_valid[2*k3_pair+1];
            assign k3_oow_half_payload[16*k3_pair +: 16] =
                k3_oow_pair_valid[2*k3_pair] ? k3_oow_pair_payload[32*k3_pair +: 16] :
                                             k3_oow_pair_payload[32*k3_pair+16 +: 16];
        end
    endgenerate
    wire [15:0] oow_nak_payload = !oow_nak_rdy_found ? oow_nak_pend_txfn[0] :
        (k3_oow_half_valid[0] ? k3_oow_half_payload[15:0] : k3_oow_half_payload[31:16]);
`ifdef SYNTHESIS
    assign reorder_oow_nak_txfn = oow_nak_payload;
`else
    // Preserve a selected high-impedance payload in diagnostic simulation.
    // Bitwise one-hot masking resolves Z to X; indexed reference selection does
    // not. This guard is absent from production hardware.
    assign reorder_oow_nak_txfn = ((^oow_pend_txfn[oow_nak_rdy_idx]) === 1'bx) ?
        oow_pend_txfn[oow_nak_rdy_idx] : oow_nak_payload;
`endif

    // Synchronous Block RAM Write Port
    always @(posedge clk) begin
        if (ram_wr_en) begin
            reorder_ram[ram_wr_addr] <= in_data;
        end
    end

    // [Rev K.8] Late tag/availability/ready decisions do not gate RAM ENB.
    // The RAM reads the original address at every edge. A fabric hold register
    // preserves data on every non-drain edge, including asynchronous reset.
    reg [31:0] k8_ram_read_q;
    reg [31:0] k8_output_hold_q;
    reg k8_output_hold_sel;
    always @(posedge clk) begin
        k8_ram_read_q <= reorder_ram[{exp_slot_idx, rd_word_idx}];
    end
    // [Rev K14.1] Cycle-exact 1-FF CE on k8_output_hold_q (!k8_output_hold_sel):
    // When drain_beat_now==1, next cycle selects k8_ram_read_q directly (k8_output_hold_sel=0).
    // When drain_beat_now==0, k8_output_hold_q only needs to latch k8_ram_read_q if k8_output_hold_sel==0!
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            k8_output_hold_q   <= 32'd0;
            k8_output_hold_sel <= 1'b1;
        end else begin
            k8_output_hold_sel <= !drain_beat_now;
            if (!k8_output_hold_sel) begin
                k8_output_hold_q <= k8_ram_read_q;
            end
        end
    end
    always @(*) k9_ord_data = k8_output_hold_sel ? k8_output_hold_q : k8_ram_read_q;

    // [Rev 3.0 - Fix B13] Exact 128-interval Fractional Accumulator for 2,493.6 ns Frame Duration:
    // - 322.265625 MHz: 803 + 77/128 cycles (51 x 803 + 77 x 804)
    // - 312.500000 MHz: 779 + 32/128 cycles (96 x 779 + 32 x 780)
    wire [6:0]  frac_step_num          = (CLK_FREQ_HZ == 312_500_000) ? 7'd32  : 7'd77;
    wire [11:0] base_frame_cycles      = (CLK_FREQ_HZ == 312_500_000) ? 12'd779 : 12'd803;
    wire [7:0]  next_frac_sum          = {1'b0, frame_frac_acc} + {1'b0, frac_step_num};
    wire [11:0] cur_frame_limit_cycles = base_frame_cycles + {11'd0, next_frac_sum[7]};

    wire eff_holdoff_cyc_end = (SIM_MODE == 0) ? holdoff_cyc_end_q :
                               (holdoff_cycle_cnt == (cur_frame_limit_cycles - 12'd1));
    wire any_ooo_buffered   = (slot_valid != {NUM_SLOTS{1'b0}}) &&
                              !exp_slot_matches && !exp_is_nondata_hit && !exp_in_nd_run;
    wire auto_frame_tick    = any_ooo_buffered && !eff_nd_seq_adv && eff_holdoff_cyc_end;
    wire nd_effective_step  = any_ooo_buffered && eff_nd_seq_adv && !auto_tick_credit;
    wire holdoff_step_pulse = auto_frame_tick || nd_effective_step;

    // [Rev K10.1] Shannon-factored expected_txfn increment predicate:
    // Computes all non-DATA & timeout increment causes in parallel WITHOUT slot_txfn or rd_word_idx!
    reg expiry_pending_q;
    reg head_claim_q;
    // Keep the fast head-selection cone independent of the late expected-slot
    // and non-DATA ownership lookups. Those lookups also qualify the timer's
    // side effects below. Either non-DATA hit already selects the same increment.
    wire expiry_tick = eff_holdoff_last_step &&
        ((eff_nd_seq_adv && !auto_tick_credit) || (!eff_nd_seq_adv && eff_holdoff_cyc_end));
    wire expiry_due = any_ooo_buffered && expiry_tick;
    wire expiry_head_request = (slot_valid != {NUM_SLOTS{1'b0}}) &&
         (expiry_pending_q || expiry_tick) && !eff_commit_valid && !head_claim_q;
    wire expiry_serve = any_ooo_buffered && expiry_head_request;
    wire nd_or_ooo_inc_cause =
        (seq_synced && eff_nd_seq_adv && (non_data_txfn == expected_txfn) && !ram_wr_en) ||
        (seq_synced && ((NUM_SLOTS == 16) ? (|nondata_expected_hit) :
                        (slot_nondata_valid[exp_slot_idx] && (slot_nondata_txfn[exp_slot_idx] == expected_txfn)))) ||
        ((SIM_MODE == 0) && seq_synced && nd_run_valid && k4_nd_from_start && k4_nd_to_end) ||
        expiry_head_request;

    wire exp_inc_en;
`ifdef SYNTHESIS
    assign exp_inc_en = (out_pipe_can_accept && eff_rd_is_last_word && exp_terminal_matches) ||
                        ((!exp_slot_matches) && nd_or_ooo_inc_cause);
`else
    wire exp_inc_unknown = (^{out_pipe_can_accept, drain_beat_now, drain_finishing_now,
        exp_slot_matches, exp_terminal_matches, exp_is_nondata_hit, exp_in_nd_run,
        any_ooo_buffered, holdoff_step_pulse, eff_holdoff_last_step}) === 1'bx;
    assign exp_inc_en = exp_inc_unknown ?
        ((seq_synced && eff_nd_seq_adv && (non_data_txfn == expected_txfn) && !exp_slot_matches && !ram_wr_en) ||
         (drain_beat_now && (rd_word_idx == WORDS_PER_FRAME - 1)) ||
         (!drain_beat_now && exp_is_nondata_hit) ||
         (!drain_beat_now && !exp_is_nondata_hit && exp_in_nd_run) ||
         (!drain_beat_now && !exp_is_nondata_hit && !exp_in_nd_run &&
          any_ooo_buffered && !eff_commit_valid && !head_claim_q &&
          (expiry_pending_q || (holdoff_step_pulse && ((missing_holdoff_cnt + 20'd1) >= HOLDOFF_EXPIRY_LIMIT))))) :
        ((out_pipe_can_accept && eff_rd_is_last_word && exp_terminal_matches) ||
         ((!exp_slot_matches) && nd_or_ooo_inc_cause));
`endif

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expiry_pending_q    <= 1'b0;
            head_claim_q        <= 1'b0;
            skipped_head_valid_q <= 1'b0;
            skipped_head_tag_q   <= 16'd0;
        end else if (SIM_MODE == 0) begin
            // The controller guarantees one outstanding verified drain on this port.
            if (exp_inc_en || !any_ooo_buffered || (eff_commit_valid && c_pure_idle_realign))
                expiry_pending_q <= 1'b0;
            else if (expiry_due && eff_commit_valid && !head_claim_q)
                expiry_pending_q <= 1'b1;

            if (ram_wr_en && k29_wr_is_word0_q && (rx_txfn_in == admit_wr_txfn_q))
                head_claim_q <= 1'b0;
            if (eff_commit_valid && c_will_accept && (data_commit_txfn == expected_txfn))
                head_claim_q <= 1'b1;

            if (expiry_serve) begin
                skipped_head_valid_q <= 1'b1;
                skipped_head_tag_q   <= expected_txfn;
            end else if (eff_commit_valid && c_will_accept &&
                         data_commit_txfn == skipped_head_tag_q) begin
                skipped_head_valid_q <= 1'b0;
            end
        end
    end

    // [Rev I.1] OOW retirement arithmetic is independent of the final-drain
    // enable. The selected result retains the original same-edge retirement.
    wire [7:0] oow_retire_past;
    wire [7:0] oow_slot_arrived;
    wire [7:0] k23_oow_valid_next;
    wire       k23_fwd_survive  = (!k13_fwd_retire_p) && (!k13_fwd_arrived);
    (* keep = "true" *) wire k23_any_low4_rdy = |oow_ready_hit[3:0];
    genvar retire_idx, ret_s;
    generate
        for (retire_idx = 0; retire_idx < 8; retire_idx = retire_idx + 1) begin : gen_oow_retirement
            wire [15:0] keep_delta = oow_pend_txfn[retire_idx] - expected_txfn;
            wire [15:0] drain_delta = oow_pend_txfn[retire_idx] - (expected_txfn + 16'd1);
            wire low_lt = k4_lt15_grouped(oow_stored_txfn[retire_idx][14:0], expected_txfn[14:0]);
            wire low_eq = (oow_stored_txfn[retire_idx][14:0] == expected_txfn[14:0]);
            wire high_xor = oow_stored_txfn[retire_idx][15] ^ expected_txfn[15];
            wire [NUM_SLOTS-1:0] slot_match_terms;
            for (ret_s = 0; ret_s < NUM_SLOTS; ret_s = ret_s + 1) begin : gen_arrived_slot
                wire [3:0] eq_g = k10_page_eq_groups(slot_txfn[ret_s][15:4], oow_stored_txfn[retire_idx][15:4]);
                assign slot_match_terms[ret_s] =
                    (oow_stored_txfn[retire_idx][3:0] == ret_s[3:0]) &&
                    ((SIM_MODE == 0 && NUM_SLOTS == 16) ? slot_occupied_q[ret_s] :
                     ((slot_valid[ret_s] || slot_receiving[ret_s]) && (slot_txfn[ret_s][3:0] == ret_s[3:0]))) &&
                    (&eq_g);
            end
            wire stored_retire_p = high_xor ^ (low_lt || (drain_finishing_now && low_eq));
            if (NUM_SLOTS == 16) begin : gen_k23_fast_survive
                (* keep = "true" *) wire arr_g0 = |slot_match_terms[3:0];
                (* keep = "true" *) wire arr_g1 = |slot_match_terms[7:4];
                (* keep = "true" *) wire arr_g2 = |slot_match_terms[11:8];
                (* keep = "true" *) wire arr_g3 = |slot_match_terms[15:12];
                (* keep = "true" *) wire st_survive = oow_stored_valid[retire_idx] && (!stored_retire_p) &&
                                                      (!arr_g0) && (!arr_g1) && (!arr_g2) && (!arr_g3);
                wire nak_clr_now;
                if (retire_idx == 0) begin : gen_nc0
                    assign nak_clr_now = eff_oow_nak_accept && oow_ready_hit[0];
                end else if (retire_idx < 4) begin : gen_nc13
                    assign nak_clr_now = eff_oow_nak_accept && oow_ready_hit[retire_idx] && !(|oow_ready_hit[retire_idx-1:0]);
                end else if (retire_idx == 4) begin : gen_nc4
                    assign nak_clr_now = eff_oow_nak_accept && oow_ready_hit[4] && !k23_any_low4_rdy;
                end else begin : gen_nc57
                    assign nak_clr_now = eff_oow_nak_accept && oow_ready_hit[retire_idx] && !k23_any_low4_rdy && !(|oow_ready_hit[retire_idx-1:4]);
                end
                assign k23_oow_valid_next[retire_idx] = (!nak_clr_now) &&
                    (rx2_oow_forward[retire_idx] ? k23_fwd_survive : st_survive);
            end else begin : gen_k23_generic_survive
                assign k23_oow_valid_next[retire_idx] = 1'b0;
            end
            wire stored_arrived  = (NUM_SLOTS == 16) ? (|slot_match_terms) :
                ((slot_valid[oow_stored_txfn[retire_idx][3:0]] || slot_receiving[oow_stored_txfn[retire_idx][3:0]]) &&
                 (slot_txfn[oow_stored_txfn[retire_idx][3:0]] == oow_stored_txfn[retire_idx]));
`ifdef SYNTHESIS
            assign oow_retire_past[retire_idx]  = rx2_oow_forward[retire_idx] ? k13_fwd_retire_p : stored_retire_p;
            assign oow_slot_arrived[retire_idx] = rx2_oow_forward[retire_idx] ? k13_fwd_arrived  : stored_arrived;
`else
            assign oow_retire_past[retire_idx] = ((^drain_finishing_now) === 1'bx) ?
                ((oow_pend_txfn[retire_idx] - eff_exp_txfn_c) >= 16'h8000) :
                (drain_finishing_now ? (drain_delta >= 16'h8000) : (keep_delta >= 16'h8000));
            assign oow_slot_arrived[retire_idx] =
                ((slot_valid[oow_pend_txfn[retire_idx][3:0]] || slot_receiving[oow_pend_txfn[retire_idx][3:0]]) &&
                 (slot_txfn[oow_pend_txfn[retire_idx][3:0]] == oow_pend_txfn[retire_idx]));
`endif
        end
    endgenerate

    // [Rev I.1] Source alternatives are compared locally before event priority
    // selects one-bit cache values. This duplicates the procedural priority of
    // expected_txfn below, rather than comparing a late selected 16-bit bus.
    wire [15:0] cache_expected_inc = expected_txfn + 16'd1;
    wire [15:0] cache_nd_initial = non_data_txfn + 16'd1;
    wire [11:0] cache_page_next = expected_txfn[15:4] + 12'd1;
    wire [11:0] cache_page_after_next = expected_txfn[15:4] + 12'd2;
    genvar cache_slot;
    generate
        for (cache_slot = 0; cache_slot < NUM_SLOTS; cache_slot = cache_slot + 1) begin : gen_slot_cache
            reg tag_written_now;
            reg curr_d, next_d;
            reg inc_curr, inc_next;
            // [Rev J.1] Every equality is computed before the late write
            // qualification. Only one-bit completed results cross its mux.
            wire [11:0] old_page = slot_txfn[cache_slot][15:4];
            // [Rev K.3] tag_written_now can be true on a strict write only
            // after incoming==reserved. Move these tag comparisons before that
            // late guard without changing the actual array writer or priority.
`ifdef SYNTHESIS
            wire [11:0] new_page = use_strict_admit_wr ?
                admit_wr_txfn_q[15:4] : rx_txfn_in[15:4];
`else
            wire [11:0] new_page = (use_strict_admit_wr && !k3_writer_unknown) ?
                admit_wr_txfn_q[15:4] : rx_txfn_in[15:4];
`endif
            wire nd_curr_old = (old_page == cache_nd_initial[15:4]);
            wire nd_curr_new = (new_page == cache_nd_initial[15:4]);
            wire nd_curr = tag_written_now ? nd_curr_new : nd_curr_old;
            wire nd_next_old = (old_page == (cache_nd_initial[15:4] + 12'd1));
            wire nd_next_new = (new_page == (cache_nd_initial[15:4] + 12'd1));
            wire nd_next = tag_written_now ? nd_next_new : nd_next_old;
            wire rx_curr_old = (old_page == rx_txfn_in[15:4]);
            wire rx_curr_new = (new_page == rx_txfn_in[15:4]);
            wire rx_curr = tag_written_now ? rx_curr_new : rx_curr_old;
            wire rx_next_old = (old_page == (rx_txfn_in[15:4] + 12'd1));
            wire rx_next_new = (new_page == (rx_txfn_in[15:4] + 12'd1));
            wire rx_next = tag_written_now ? rx_next_new : rx_next_old;
            wire commit_curr_old = (old_page == data_commit_txfn[15:4]);
            wire commit_curr_new = (new_page == data_commit_txfn[15:4]);
            wire commit_curr = tag_written_now ? commit_curr_new : commit_curr_old;
            wire commit_next_old = (old_page == (data_commit_txfn[15:4] + 12'd1));
            wire commit_next_new = (new_page == (data_commit_txfn[15:4] + 12'd1));
            wire commit_next = tag_written_now ? commit_next_new : commit_next_old;
            wire inc_page_curr_old = (old_page == cache_expected_inc[15:4]);
            wire inc_page_curr_new = (new_page == cache_expected_inc[15:4]);
            wire inc_page_curr = tag_written_now ? inc_page_curr_new : inc_page_curr_old;
            wire inc_page_next_old = (old_page == (cache_expected_inc[15:4] + 12'd1));
            wire inc_page_next_new = (new_page == (cache_expected_inc[15:4] + 12'd1));
            wire inc_page_next = tag_written_now ? inc_page_next_new : inc_page_next_old;
            wire after_next_old = (old_page == cache_page_after_next);
            wire after_next_new = (new_page == cache_page_after_next);
            wire after_next = tag_written_now ? after_next_new : after_next_old;


            always @(*) begin
                // A procedural test deliberately treats an unknown write
                // index/control exactly as the original clocked array writer.
                tag_written_now = 1'b0;
                if (ram_wr_en) begin
                    if (wr_word_idx == 9'd0) begin
                        if (in_slot_idx == cache_slot) begin
                            tag_written_now = 1'b1;
                        end
                    end
                end
            end

            always @(*) begin
                curr_d = slot_eq_curr_page_q[cache_slot];
                next_d = slot_eq_next_page_q[cache_slot];
                if (tag_written_now) begin
                    curr_d = (new_page == expected_txfn[15:4]);
                    next_d = (new_page == cache_page_next);
                end
                // Page carry promotes Next to Cur. Next itself is refreshed
                // for P+2 on the same edge, including FFFF -> 0000 rollover.
                inc_curr = (expected_txfn[3:0] == 4'hf) ?
                    slot_eq_next_page_q[cache_slot] : slot_eq_curr_page_q[cache_slot];
                inc_next = (expected_txfn[3:0] == 4'hf) ?
                    after_next : slot_eq_next_page_q[cache_slot];
                if (tag_written_now) begin
                    inc_curr = inc_page_curr;
                    inc_next = inc_page_next;
                end
`ifndef SYNTHESIS
                // Addition in the original state register propagates any X
                // through the whole vector, including an unknown low nibble.
                if ((^expected_txfn) === 1'bx) begin
                    inc_curr = inc_page_curr;
                    inc_next = inc_page_next;
                end
`endif
                if (eff_nd_seq_adv) begin
                    if (!seq_synced) begin
                        curr_d = nd_curr;
                        next_d = nd_next;
                    end else if ((non_data_txfn == expected_txfn) && !exp_slot_matches && !ram_wr_en) begin
                        curr_d = inc_curr;
                        next_d = inc_next;
                    end
                end
                if (ram_wr_en) begin
                    if (wr_word_idx == 9'd0) begin
                        if (!seq_synced) begin
                            curr_d = rx_curr;
                            next_d = rx_next;
                        end
                    end
                end
                // [Rev J.1] Non-DATA/expiry alternatives require no matching
                // DATA slot, so they cannot coincide with a nonterminal drain.
                // Use the registered terminal predicate, not generic word count.
`ifndef SYNTHESIS
                if ((^{drain_beat_now, drain_finishing_now, exp_is_nondata_hit,
                       exp_in_nd_run, any_ooo_buffered}) === 1'bx) begin
                    if (drain_beat_now) begin
                        if (rd_word_idx == WORDS_PER_FRAME - 1) begin
                            curr_d = inc_curr;
                            next_d = inc_next;
                        end
                    end else if (exp_is_nondata_hit) begin
                        curr_d = inc_curr;
                        next_d = inc_next;
                    end else if (exp_in_nd_run) begin
                        curr_d = inc_curr;
                        next_d = inc_next;
                    end else if (expiry_serve) begin
                        curr_d = inc_curr;
                        next_d = inc_next;
                    end
                end else
`endif
                if (drain_finishing_now) begin
                    curr_d = inc_curr;
                    next_d = inc_next;
                end else if (exp_is_nondata_hit) begin
                    curr_d = inc_curr;
                    next_d = inc_next;
                end else if (exp_in_nd_run) begin
                    curr_d = inc_curr;
                    next_d = inc_next;
                end else if (expiry_serve) begin
                    curr_d = inc_curr;
                    next_d = inc_next;
                end
                if (SIM_MODE == 0) begin
                    if (eff_commit_valid) begin
                        if (c_pure_idle_realign) begin
                            curr_d = commit_curr;
                            next_d = commit_next;
                        end
                    end
                end
            end

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    slot_eq_curr_page_q[cache_slot] <= 1'b1;
                    slot_eq_next_page_q[cache_slot] <= 1'b0;
                    slot_next_dseq_q[10*cache_slot +: 10] <= 10'd1;
                end else begin
                    slot_eq_curr_page_q[cache_slot] <= curr_d;
                    slot_eq_next_page_q[cache_slot] <= next_d;
                    if (tag_written_now) begin
                        slot_next_dseq_q[10*cache_slot +: 10] <=
                            ((in_data[31:24] == 8'hAB) ? in_data[23:14] : expected_data_seq) + 10'd1;
                    end
                end
            end
        end
    endgenerate

    // [Rev K.6] Compare each possible architectural successor in parallel.
    // Lane 0 retains the reservation; lane 1 is selected on a new commit.
    // Later decisions below reproduce the original nonblocking assignment order.
    function k6_window;
        input [15:0] w, e;
        reg [11:0] page_next;
        begin
            page_next = e[15:4] + 12'd1;
            k6_window = ((w[15:4] == e[15:4]) && (w[3:0] >= e[3:0])) ||
                        ((w[15:4] == page_next) && (w[3:0] < e[3:0]));
        end
    endfunction
    function k6_window_inc;
        input [15:0] w, e;
        reg [11:0] page_next;
        begin
            page_next = e[15:4] + 12'd1;
            k6_window_inc = ((w[15:4] == e[15:4]) && (w[3:0] > e[3:0])) ||
                            ((w[15:4] == page_next) && (w[3:0] <= e[3:0]));
        end
    endfunction
    wire [1:0] k6_admit_successor;
    genvar k6_lane;
    generate for (k6_lane=0; k6_lane<2; k6_lane=k6_lane+1) begin : gen_k6_admit_next
        wire [15:0] w = (k6_lane == 0) ? admit_wr_txfn_q : data_commit_txfn;
        wire hold_window = !seq_synced || k6_window(w, expected_txfn);
        wire inc_window = !seq_synced || k6_window_inc(w, expected_txfn);
        wire nd_window = k6_window(w, cache_nd_initial);
        wire rx_window = k6_window(w, rx_txfn_in);
        reg d;
        always @(*) begin
            d = hold_window;
            if (eff_nd_seq_adv && !seq_synced) d = nd_window;
            if (ram_wr_en && ((SIM_MODE == 0) ? k29_wr_is_word0_q : (wr_word_idx == 9'd0)) && !seq_synced) d = rx_window;
            if (exp_inc_en) d = inc_window;
        end
        assign k6_admit_successor[k6_lane] = d;
    end endgenerate
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) k6_admit_window_q <= 1'b1;
        else if ((SIM_MODE == 0) && eff_commit_valid) begin
            if (c_pure_idle_realign) k6_admit_window_q <= 1'b1;
            else k6_admit_window_q <= k6_admit_successor[1];
        end else k6_admit_window_q <= k6_admit_successor[0];
    end

    // [Rev K10.1] Direct-D next-state mux for expected_txfn_r & k9r1_expected_slot_oh (no fo=37 CE!)
    wire [15:0] exp_txfn_plus_one = expected_txfn + 16'd1;
    wire [15:0] nd_txfn_plus_one  = non_data_txfn + 16'd1;
    reg  [15:0] exp_txfn_next;
    reg  [NUM_SLOTS-1:0] exp_slot_oh_next;
    always @(*) begin
        exp_txfn_next    = expected_txfn;
        exp_slot_oh_next = k9r1_expected_slot_oh;
        if (eff_nd_seq_adv && !seq_synced) begin
            exp_txfn_next    = nd_txfn_plus_one;
            exp_slot_oh_next = k9r1_decode_expected_slot(nd_txfn_plus_one);
        end
        if (ram_wr_en && ((SIM_MODE == 0) ? k29_wr_is_word0_q : (wr_word_idx == 9'd0)) && !seq_synced) begin
            exp_txfn_next    = rx_txfn_in;
            exp_slot_oh_next = k9r1_decode_expected_slot(rx_txfn_in);
        end
        if (exp_inc_en) begin
            exp_txfn_next    = exp_txfn_plus_one;
            exp_slot_oh_next = (NUM_SLOTS == 16) ?
                {k9r1_expected_slot_oh[NUM_SLOTS-2:0], k9r1_expected_slot_oh[NUM_SLOTS-1]} :
                k9r1_decode_expected_slot(exp_txfn_plus_one);
        end
        if ((SIM_MODE == 0) && eff_commit_valid && c_pure_idle_realign) begin
            exp_txfn_next    = data_commit_txfn;
            exp_slot_oh_next = k9r1_decode_expected_slot(data_commit_txfn);
        end
    end

    // [Rev K12.1] Pre-mux Shannon factorization for j_expected_page_next_q & exp_page_not_fff_q:
    // All +1 increments and !=12'hfff checks occur BEFORE exp_inc_en / realign muxing!
    wire        k12_exp_low_all1      = (&expected_txfn[3:0]);
    wire [11:0] k12_page_inc_val      = j_expected_page_next_q + 12'd1;
    wire [11:0] k12_page_after_inc    = k12_exp_low_all1 ? k12_page_inc_val : j_expected_page_next_q;
    wire        k12_not_fff_after_inc = k12_exp_low_all1 ? (expected_txfn[15:4] != 12'hffe) : exp_page_not_fff_q;
    wire [11:0] k12_nd_page_next      = nd_txfn_plus_one[15:4] + 12'd1;
    wire [11:0] k12_rx_page_next      = rx_txfn_in[15:4] + 12'd1;
    wire [11:0] k12_commit_page_next  = data_commit_txfn[15:4] + 12'd1;
    reg  [11:0] k12_page_next_d;
    reg         k12_not_fff_d;
    always @(*) begin
        k12_page_next_d = j_expected_page_next_q;
        k12_not_fff_d   = exp_page_not_fff_q;
        if (eff_nd_seq_adv && !seq_synced) begin
            k12_page_next_d = k12_nd_page_next;
            k12_not_fff_d   = (nd_txfn_plus_one[15:4] != 12'hfff);
        end
        if (ram_wr_en && ((SIM_MODE == 0) ? k29_wr_is_word0_q : (wr_word_idx == 9'd0)) && !seq_synced) begin
            k12_page_next_d = k12_rx_page_next;
            k12_not_fff_d   = (rx_txfn_in[15:4] != 12'hfff);
        end
        if (exp_inc_en) begin
            k12_page_next_d = k12_page_after_inc;
            k12_not_fff_d   = k12_not_fff_after_inc;
        end
        if ((SIM_MODE == 0) && eff_commit_valid && c_pure_idle_realign) begin
            k12_page_next_d = k12_commit_page_next;
            k12_not_fff_d   = (data_commit_txfn[15:4] != 12'hfff);
        end
    end

    // [Rev K29] Direct FF-to-FF 12-bit pre-comparisons + 1-LUT late eff_nd_seq_adv isolation
    // Zero logic in front of 12-bit comparators, zero 9-bit wr_word_idx decode!
    wire [NUM_SLOTS-1:0] k29_data_page_eq_d;
    wire [NUM_SLOTS-1:0] k29_nd_page_eq_d;
    generate
        if (SIM_MODE == 0 && NUM_SLOTS == 16) begin : gen_k29_fast_page_eq
            wire k29_ram_w0     = ram_wr_en && k29_wr_is_word0_q;
            wire k29_do_realign = eff_commit_valid && c_pure_idle_realign;

            // Pure FF-to-FF scalar 12-bit comparisons (finished in 2 LUT6s right after clock edge!)
            wire k29_rx_eq_exp    = (&k10_page_eq_groups(rx_txfn_in[15:4], expected_txfn_r[15:4]));
            wire k29_rx_eq_jnxt   = (&k10_page_eq_groups(rx_txfn_in[15:4], j_expected_page_next_q));
            wire k29_rx_eq_cmt    = (&k10_page_eq_groups(rx_txfn_in[15:4], data_commit_txfn[15:4]));
            wire k29_rx_eq_inc    = k12_exp_low_all1 ? k29_rx_eq_jnxt : k29_rx_eq_exp;

            wire k29_nd_eq_exp    = (&k10_page_eq_groups(non_data_txfn[15:4], expected_txfn_r[15:4]));
            wire k29_nd_eq_jnxt   = (&k10_page_eq_groups(non_data_txfn[15:4], j_expected_page_next_q));
            wire k29_nd_eq_cmt    = (&k10_page_eq_groups(non_data_txfn[15:4], data_commit_txfn[15:4]));
            wire k29_nd_eq_inc    = k12_exp_low_all1 ? k29_nd_eq_jnxt : k29_nd_eq_exp;

            // Pre-evaluate non-DATA window WITHOUT waiting for late eff_nd_seq_adv!
            wire k29_nd_in_win    = seq_synced && k6_window(non_data_txfn, expected_txfn);

            genvar ks;
            for (ks = 0; ks < 16; ks = ks + 1) begin : gen_k29_slot
                // --- DATA slot: all 4 comparisons are pure FF-to-FF (2 LUT6s)! ---
                wire d_wr_this      = k29_ram_w0 && (in_slot_idx == ks[3:0]);
                wire d_old_eq_rx    = (&k10_page_eq_groups(slot_txfn[ks][15:4], rx_txfn_in[15:4]));
                wire d_old_eq_ndp1  = (&k10_page_eq_groups(slot_txfn[ks][15:4], nd_txfn_plus_one[15:4]));
                wire d_old_eq_jnxt  = (&k10_page_eq_groups(slot_txfn[ks][15:4], j_expected_page_next_q));
                wire d_old_eq_cmt   = (&k10_page_eq_groups(slot_txfn[ks][15:4], data_commit_txfn[15:4]));

                wire d_eq_inc       = d_wr_this ? k29_rx_eq_inc :
                                      (k12_exp_low_all1 ? d_old_eq_jnxt : k29_data_page_eq_q[ks]);
                wire d_eq_cmt       = d_wr_this ? k29_rx_eq_cmt : d_old_eq_cmt;

                // Pre-compute `!seq_synced && !d_wr_this` branches ahead of late eff_nd_seq_adv
                wire d_base_nd0     = d_wr_this ? (seq_synced ? k29_rx_eq_exp : 1'b1) :
                                      ((!seq_synced && k29_ram_w0) ? d_old_eq_rx : k29_data_page_eq_q[ks]);
                wire d_base_nd1     = d_wr_this ? (seq_synced ? k29_rx_eq_exp : 1'b1) :
                                      (seq_synced ? k29_data_page_eq_q[ks] :
                                       (k29_ram_w0 ? d_old_eq_rx : d_old_eq_ndp1));
                wire d_eq_base      = eff_nd_seq_adv ? d_base_nd1 : d_base_nd0;

                assign k29_data_page_eq_d[ks] = k29_do_realign ? d_eq_cmt :
                                                (exp_inc_en    ? d_eq_inc : d_eq_base);

                // --- Non-DATA slot: all 4 comparisons are pure FF-to-FF (2 LUT6s)! ---
                wire n_win_this     = k29_nd_in_win && (nd_slot_idx == ks[3:0]);
                wire n_old_eq_rx    = (&k10_page_eq_groups(slot_nondata_txfn[ks][15:4], rx_txfn_in[15:4]));
                wire n_old_eq_ndp1  = (&k10_page_eq_groups(slot_nondata_txfn[ks][15:4], nd_txfn_plus_one[15:4]));
                wire n_old_eq_jnxt  = (&k10_page_eq_groups(slot_nondata_txfn[ks][15:4], j_expected_page_next_q));
                wire n_old_eq_cmt   = (&k10_page_eq_groups(slot_nondata_txfn[ks][15:4], data_commit_txfn[15:4]));

                wire n_old_inc      = k12_exp_low_all1 ? n_old_eq_jnxt : k29_nd_page_eq_q[ks];

                // Pre-mux `n_win_this` BEFORE `eff_nd_seq_adv` arrives!
                wire n_base_if_nd0  = (!seq_synced && k29_ram_w0) ? n_old_eq_rx : k29_nd_page_eq_q[ks];
                wire n_base_if_nd1  = n_win_this ? k29_nd_eq_exp :
                                      (seq_synced ? k29_nd_page_eq_q[ks] :
                                       (k29_ram_w0 ? n_old_eq_rx : n_old_eq_ndp1));
                wire n_inc_if_nd1   = n_win_this ? k29_nd_eq_inc : n_old_inc;
                wire n_cmt_if_nd1   = n_win_this ? k29_nd_eq_cmt : n_old_eq_cmt;

                wire n_eq_base      = eff_nd_seq_adv ? n_base_if_nd1 : n_base_if_nd0;
                wire n_eq_inc       = eff_nd_seq_adv ? n_inc_if_nd1  : n_old_inc;
                wire n_eq_cmt       = eff_nd_seq_adv ? n_cmt_if_nd1  : n_old_eq_cmt;

                assign k29_nd_page_eq_d[ks] = k29_do_realign ? n_eq_cmt :
                                              (exp_inc_en    ? n_eq_inc : n_eq_base);
            end
        end else begin : gen_k29_unused_page_eq
            assign k29_data_page_eq_d = {NUM_SLOTS{1'b1}};
            assign k29_nd_page_eq_d   = {NUM_SLOTS{1'b1}};
        end
    endgenerate

    integer k, qk;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            seq_synced                <= 1'b0;
            expected_txfn_r           <= 16'd1;
            k29_data_page_eq_q        <= {NUM_SLOTS{1'b1}};
            k29_nd_page_eq_q          <= {NUM_SLOTS{1'b1}};
            k9r1_expected_slot_oh     <= k9r1_decode_expected_slot(16'd1);
            slot_valid                <= {NUM_SLOTS{1'b0}};
            slot_receiving            <= {NUM_SLOTS{1'b0}};
            slot_occupied_q           <= {NUM_SLOTS{1'b0}};
            slot_terminal_word_ready <= {NUM_SLOTS{1'b0}};
            slot_nondata_valid        <= {NUM_SLOTS{1'b0}};
            for (k = 0; k < NUM_SLOTS; k = k + 1) begin
                slot_txfn[k]          <= 16'd0;
                slot_wr_cnt[k]        <= 9'd0;
                slot_data_seq[k]      <= 10'd0;
                slot_nondata_txfn[k]  <= 16'd0;
            end
            begin wr_word_idx               <= 9'd0; k29_wr_is_word0_q <= 1'b1; end
            rd_word_idx               <= 9'd0;
            missing_holdoff_cnt       <= 20'd0;
            holdoff_cycle_cnt         <= 12'd0;
            frame_frac_acc            <= 7'd0;
            auto_tick_credit          <= 1'b0;
            rd_is_last_word_q         <= (WORDS_PER_FRAME == 1);
            holdoff_cyc_end_q         <= 1'b0;
            holdoff_last_step_q       <= (20'd1 >= HOLDOFF_EXPIRY_LIMIT);
            expected_data_seq         <= 10'd0;
            admit_wr_en_q             <= 1'b0;
            admit_wr_txfn_q           <= 16'd0;
            nd_run_valid              <= 1'b0;
            nd_run_start              <= 16'd0;
            nd_run_end                <= 16'd0;
            oow_stored_valid          <= 8'd0;
            rx2_oow_enqueue_q         <= 1'b0;
            rx2_oow_grant_q           <= 8'd0;
            rx2_oow_tag_q             <= 16'd0;
            rx2_oow_nak_tag_q         <= 16'd0;
            j_expected_page_next_q    <= 12'd1;
            exp_page_not_fff_q        <= 1'b1;
            for (qk = 0; qk < 8; qk = qk + 1) begin
                oow_stored_txfn[qk]   <= 16'd0;
                oow_nak_txfn[qk]      <= 16'd0;
            end
            k9_ord_valid         <= 1'b0;
            k9_ord_last          <= 1'b0;
            in_order_drained_cnt      <= 16'd0;
            out_of_order_buffered_cnt <= 16'd0;
        end else begin
            // [Rev K12.1] Commit previous cycle's 1-FF OOW enqueue into physical & NAK shadow rows
`ifdef SYNTHESIS
            if (SIM_MODE == 0 && NUM_SLOTS == 16)
                oow_stored_valid <= k23_oow_valid_next;
            else
                oow_stored_valid <= oow_pend_valid;
`else
            oow_stored_valid <= oow_pend_valid;
`endif
            for (qk = 0; qk < 8; qk = qk + 1) begin
                if (rx2_oow_forward[qk]) begin
                    oow_stored_txfn[qk] <= rx2_oow_tag_q;
                    oow_nak_txfn[qk]    <= rx2_oow_nak_tag_q;
                end
            end
            rx2_oow_enqueue_q      <= 1'b0;
            rx2_oow_grant_q        <= oow_free_grant;
            rx2_oow_tag_q          <= data_commit_txfn;
            rx2_oow_nak_tag_q      <= data_commit_txfn;
            j_expected_page_next_q <= k12_page_next_d;
            exp_page_not_fff_q     <= k12_not_fff_d;
            // 1. Clear output valid when downstream accepts the current beat and no new beat replaces it
            if (out_ready && k9_ord_valid && !drain_beat_now) begin
                k9_ord_valid <= 1'b0;
                k9_ord_last  <= 1'b0;
            end

            // Unconditional Direct-D update for expected_txfn_r & k9r1_expected_slot_oh
            expected_txfn_r       <= exp_txfn_next;
            k9r1_expected_slot_oh <= exp_slot_oh_next;
            k29_data_page_eq_q    <= k29_data_page_eq_d;
            k29_nd_page_eq_q      <= k29_nd_page_eq_d;

            // 2. [Rev 2.9 - Fix B12 & Rev K11.1] Record incoming Non-Data (IDLE/MGMT) sequence events
            //    Decouple slot_nondata_txfn[*]/CE from exp_slot_matches (-0.210 ns) using k6_window!
            if (eff_nd_seq_adv) begin
                if (seq_synced && ((NUM_SLOTS == 16) ? k6_window(non_data_txfn, expected_txfn) : (nd_seq_delta < NUM_SLOTS))) begin
                    slot_nondata_txfn[nd_slot_idx] <= non_data_txfn;
                end
                if (!seq_synced) begin
                    seq_synced <= 1'b1;
                end else if ((non_data_txfn == expected_txfn) && !exp_slot_matches && !ram_wr_en) begin
                    missing_holdoff_cnt <= 20'd0;
                    holdoff_last_step_q <= (20'd1 >= HOLDOFF_EXPIRY_LIMIT);
                    holdoff_cycle_cnt   <= 12'd0;
                    holdoff_cyc_end_q   <= 1'b0;
                    auto_tick_credit    <= 1'b0;
                end else if ((NUM_SLOTS == 16) ? k6_window(non_data_txfn, expected_txfn) : (nd_seq_delta < NUM_SLOTS)) begin
                    slot_nondata_valid[nd_slot_idx] <= 1'b1;
                end else if ((SIM_MODE == 0) && (nd_seq_delta <= MAX_ARQ_AGE_FRAMES)) begin
                    if (!nd_run_valid) begin
                        nd_run_valid <= 1'b1;
                        nd_run_start <= non_data_txfn;
                        nd_run_end   <= non_data_txfn;
                    end else if (non_data_txfn == (nd_run_end + 16'd1)) begin
                        nd_run_end   <= non_data_txfn;
                    end
                end
            end

            // 3. Port-A Ingress DATA Frame Writer (Full-Speed Absorption into Circular Slot BRAM)
            if (ram_wr_en) begin
                if (wr_word_idx == 9'd0) begin
                    if (!seq_synced) begin
                        seq_synced <= 1'b1;
                    end
                    slot_txfn[in_slot_idx]          <= rx_txfn_in;
                    slot_receiving[in_slot_idx]     <= 1'b1;
                    slot_valid[in_slot_idx]         <= 1'b0;
                    slot_occupied_q[in_slot_idx]    <= (rx_txfn_in[3:0] == in_slot_idx);
                    slot_nondata_valid[in_slot_idx] <= 1'b0;
                    slot_wr_cnt[in_slot_idx]        <= 9'd1;
                    slot_terminal_word_ready[in_slot_idx] <= (9'd1 > (WORDS_PER_FRAME - 1));
                    slot_data_seq[in_slot_idx]      <= (in_data[31:24] == 8'hAB) ?
                                                       in_data[23:14] : expected_data_seq;
                end else begin
                    slot_wr_cnt[in_slot_idx]        <= wr_word_idx + 9'd1;
                    slot_terminal_word_ready[in_slot_idx] <= (terminal_count_next > (WORDS_PER_FRAME - 1));
                end

                if (in_last || (wr_word_idx == WORDS_PER_FRAME - 1)) begin
                    begin wr_word_idx                 <= 9'd0; k29_wr_is_word0_q <= 1'b1; end
                    slot_receiving[in_slot_idx] <= 1'b0;
                    slot_valid[in_slot_idx]     <= 1'b1;
                    slot_occupied_q[in_slot_idx] <= (wr_word_idx == 9'd0) ?
                        (rx_txfn_in[3:0] == in_slot_idx) : row_tag_matches[in_slot_idx];
                    if (seq_synced && (rx_txfn_in != expected_txfn)) begin
                        out_of_order_buffered_cnt <= out_of_order_buffered_cnt + 16'd1;
                    end
                end else begin
                    begin wr_word_idx <= wr_word_idx + 9'd1; k29_wr_is_word0_q <= 1'b0; end
                end
            end else if (!in_valid) begin
                begin wr_word_idx <= 9'd0; k29_wr_is_word0_q <= 1'b1; end
            end

            // 4A. Port-B In-Order Cut-Through & Buffered Drain Engine (Decoupled from Timer & Non-DATA!)
            if (drain_beat_now) begin
                k9_ord_valid <= 1'b1;
                k9_ord_last  <= eff_rd_is_last_word;

                if (eff_rd_is_last_word) begin
                    rd_word_idx       <= 9'd0;
                    rd_is_last_word_q <= (WORDS_PER_FRAME == 1);
                    if (!rx2_bank_mode) begin
                        slot_valid[exp_slot_idx]               <= 1'b0;
                        slot_receiving[exp_slot_idx]           <= 1'b0;
                        slot_occupied_q[exp_slot_idx]          <= 1'b0;
                        slot_wr_cnt[exp_slot_idx]              <= 9'd0;
                        slot_terminal_word_ready[exp_slot_idx] <= 1'b0;
                    end
                    expected_data_seq    <= c_dseq_after_drain;
                    in_order_drained_cnt <= in_order_drained_cnt + 16'd1;
                end else begin
                    rd_word_idx       <= rd_word_idx + 9'd1;
                    rd_is_last_word_q <= (rd_word_idx == (WORDS_PER_FRAME - 2));
                end
            end

            // 4B. Future Non-DATA Consumption & Contiguous Run Advancement (Mutually Exclusive with exp_slot_matches)
            if (exp_is_nondata_hit) begin
                if (NUM_SLOTS == 16) begin
                    for (k = 0; k < NUM_SLOTS; k = k + 1) begin
                        if (k9r1_expected_slot_oh[k])
                            slot_nondata_valid[k] <= 1'b0;
                    end
                end else begin
                    slot_nondata_valid[exp_slot_idx] <= 1'b0;
                end
            end else if (exp_in_nd_run) begin
                if (expected_txfn == nd_run_end) begin
                    nd_run_valid <= 1'b0;
                end else begin
                    nd_run_start <= exp_txfn_plus_one;
                end
            end

            // 5. Fractional Optical Frame-Duration Timer & Phase-Locked Credit (Decoupled from rd_word_idx!)
            if (any_ooo_buffered) begin
                if (eff_nd_seq_adv) begin
                    holdoff_cycle_cnt <= 12'd0;
                    holdoff_cyc_end_q <= 1'b0;
                    frame_frac_acc    <= next_frac_sum[6:0];
                    auto_tick_credit  <= 1'b0;
                end else if (auto_frame_tick) begin
                    holdoff_cycle_cnt <= 12'd0;
                    holdoff_cyc_end_q <= 1'b0;
                    frame_frac_acc    <= next_frac_sum[6:0];
                    auto_tick_credit  <= 1'b1;
                end else begin
                    holdoff_cycle_cnt <= holdoff_cycle_cnt + 12'd1;
                    holdoff_cyc_end_q <= ((holdoff_cycle_cnt + 12'd1) == (cur_frame_limit_cycles - 12'd1));
                end

                if (expiry_serve || (holdoff_step_pulse && !eff_holdoff_last_step)) begin
                    if (expiry_serve) begin
                        missing_holdoff_cnt <= 20'd0;
                        holdoff_last_step_q <= (20'd1 >= HOLDOFF_EXPIRY_LIMIT);
                        holdoff_cycle_cnt   <= 12'd0;
                        holdoff_cyc_end_q   <= 1'b0;
                        auto_tick_credit    <= 1'b0;
                    end else begin
                        missing_holdoff_cnt <= missing_holdoff_cnt + 20'd1;
                        holdoff_last_step_q <= ((missing_holdoff_cnt + 20'd2) >= HOLDOFF_EXPIRY_LIMIT);
                    end
                end
            end else begin
                missing_holdoff_cnt <= 20'd0;
                holdoff_last_step_q <= (20'd1 >= HOLDOFF_EXPIRY_LIMIT);
                holdoff_cycle_cnt   <= 12'd0;
                holdoff_cyc_end_q   <= 1'b0;
                auto_tick_credit    <= 1'b0;
            end

            // Same priority as the parent terminal clear over a same-edge RAM write.
            if (rx2_bank_mode) begin
                for (k=0; k<NUM_SLOTS; k=k+1) begin
                    if (rx2_clear_row[k]) begin
                        slot_valid[k]               <= 1'b0;
                        slot_receiving[k]           <= 1'b0;
                        slot_occupied_q[k]          <= 1'b0;
                        slot_wr_cnt[k]              <= 9'd0;
                        slot_terminal_word_ready[k] <= 1'b0;
                    end
                end
            end

            // 6. [Rev 3.2] Atomic DATA Commit Reservation, Pure-IDLE Gap Realign & Deferred-NAK Queue
            if (SIM_MODE == 0) begin
`ifdef SYNTHESIS
                if (NUM_SLOTS != 16) begin
                    for (qk = 0; qk < 8; qk = qk + 1) begin
                        if (oow_pend_valid[qk] && (oow_retire_past[qk] || oow_slot_arrived[qk]))
                            oow_stored_valid[qk] <= 1'b0;
                        if (eff_oow_nak_accept && oow_ready_grant[qk])
                            oow_stored_valid[qk] <= 1'b0;
                    end
                end
`else
                for (qk = 0; qk < 8; qk = qk + 1) begin
                    if (oow_pend_valid[qk]) begin
                        if (oow_retire_past[qk] || oow_slot_arrived[qk]) begin
                            oow_stored_valid[qk] <= 1'b0;
                        end
                    end
                end
                for (qk = 0; qk < 8; qk = qk + 1) begin
                    if (eff_oow_nak_accept && oow_ready_grant[qk]) begin
                        oow_stored_valid[qk] <= 1'b0;
                    end
                end
`endif

                if (eff_commit_valid) begin
                    admit_wr_en_q   <= c_will_accept;
                    admit_wr_txfn_q <= data_commit_txfn;

                    if (c_pure_idle_realign) begin
                        seq_synced          <= 1'b1;
                        slot_nondata_valid  <= {NUM_SLOTS{1'b0}};
                        nd_run_valid        <= 1'b0;
                        missing_holdoff_cnt <= 20'd0;
                        holdoff_last_step_q <= (20'd1 >= HOLDOFF_EXPIRY_LIMIT);
                        holdoff_cycle_cnt   <= 12'd0;
                        holdoff_cyc_end_q   <= 1'b0;
                        auto_tick_credit    <= 1'b0;
                    end
                    // [Rev G.1] The direct OOW predicate already excludes
                    // realignment. Keep its write enable independent of the
                    // preceding realignment state-update priority chain.
                    if (c_oow_eligible && !oow_already_queued && oow_free_found) begin
                        // One request and at most one free row per cycle (1-FF endpoint!).
                        rx2_oow_enqueue_q <= 1'b1;
                    end
                end else if (in_valid && (in_last || (wr_word_idx == WORDS_PER_FRAME - 1))) begin
                    admit_wr_en_q <= 1'b0;
                end
            end
        end
    end


    // [Rev K9.1] Two-entry elastic output: one transfer/clock at steady state.
    // A downstream stall fills the spare entry without a combinational ready path.
    // Session reset discards both entries; epoch closure additionally cancels
    // pending Ethernet beats so the existing ledger can replay uncommitted data.
    generate
        if (SIM_MODE != 0) begin : gen_k9_ord_sim_bypass
            assign k9_ord_ready = k9_ord_out_ready;
            always @(*) begin
                m_axis_ord_tdata = k9_ord_data;
                m_axis_ord_tvalid = k9_ord_valid;
                m_axis_ord_tlast = k9_ord_last;
            end
        end else begin : gen_k9_ord_hw_skid
            (* shreg_extract = "no" *) reg [31:0] data_q, spare_data_q;
            (* shreg_extract = "no" *) reg valid_q, last_q, spare_valid_q, spare_last_q;
            wire run_open = 1'b1;
            assign k9_ord_ready = !spare_valid_q && run_open;
            always @(*) begin
                m_axis_ord_tdata = data_q;
                m_axis_ord_tvalid = valid_q && run_open;
                m_axis_ord_tlast = last_q;
            end
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    data_q <= 32'd0; spare_data_q <= 32'd0;
                    valid_q <= 1'b0; last_q <= 1'b0;
                    spare_valid_q <= 1'b0; spare_last_q <= 1'b0;
                end else if (!run_open) begin
                    valid_q <= 1'b0; spare_valid_q <= 1'b0;
                    last_q <= 1'b0; spare_last_q <= 1'b0;
                end else if (spare_valid_q) begin
                    if (k9_ord_out_ready) begin
                        data_q <= spare_data_q; last_q <= spare_last_q;
                        valid_q <= 1'b1; spare_valid_q <= 1'b0;
                    end
                end else if (!valid_q || k9_ord_out_ready) begin
                    valid_q <= k9_ord_valid;
                    if (k9_ord_valid) begin
                        data_q <= k9_ord_data; last_q <= k9_ord_last;
                    end
                end else if (k9_ord_valid) begin
                    spare_data_q <= k9_ord_data; spare_last_q <= k9_ord_last;
                    spare_valid_q <= 1'b1;
                end
            end
        end
    endgenerate

endmodule
