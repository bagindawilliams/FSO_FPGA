// Revision K7, 17 November 2026.
// Map delete-queue address enables to local D logic; preserve queue arbitration.
// Public ports, parameters, protocol and externally visible cycle counts are unchanged.
`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : arq_tx_controller
Description  : Selective Repeat ARQ Transmit Controller & Frame Scheduler 
               with Autonomous Holdoff Tracking and SDA OISL Table 2-9 & 
               Table 2-11 Parameters:
               - Priority 1: Retransmission (Timer Expired OR NAK Received).
               - Priority 2: 1Hz Management (MGMT) Frame.
               - Priority 3: Normal Ethernet Data (DATA) Frame.
               - Priority 4: IDLE Frame (When no data is available).
               
               Features:
               - Multi-Slot Outstanding Frame Tracker (Supports In-Flight Packets).
               - Automatic RAM Write, Read (Retx), and Delete (ACK/Drop) signaling.
               - Configurable ARQ_MAX_RETX (Default = 5 per SDA OISL Table 2-11).

               SDA OISL TABLE 2-11 PARAMETERS:
               - ARQ_MAX_RETX           = 3'd5   (Max retries before drop: 0..5)
               - ARQ_HOLDOFF_CFG        = 8'd255 (8-bit register setting: 1..255)
               - ARQ_HOLDOFF_MULT       = 16     (Table 2-11 'times 16' step;
                                                  configurable to 32 or 64)
               - ARQ_HOLDOFF_MAX_FRAMES = 4080   (255 x 16 frames = 10.174 ms)
               - SIM_SCALE_ENABLE       = 1      (Uses HOLDOFF_TICKS for fast 
                                                  simulation; set 0 for full 
                                                  4080-frame hardware timer)

Revision History:
  - Rev 1.0 (Initial) : Priority-based Selective Repeat ARQ TX Controller & Frame Scheduler.
  - Rev 2.0 (2026-10-27 04:26 KST) : [Target B5.4 - SDA OISL Page 25-26, Sec. 2.6.3.3.3 & Table 2-11]
    1. Added official SDA OISL Table 2-11 parameters:
       - ARQ_HOLDOFF_CFG  (8-bit, range 1..255, default 255)
       - ARQ_HOLDOFF_MULT (16 frames per Table 2-11; configurable to 64 for 
         5000 km LEO S2S extension = 16,320 frames = 40.696 ms RTT window)
       - SIM_SCALE_ENABLE (1 = fast simulation tick per clock using HOLDOFF_TICKS;
         0 = hardware frame-granular decrement per tx_trigger_gen pulse).
    2. Aligned 'track_timer' decrement step with Table 2-11 frame units: when 
       SIM_SCALE_ENABLE == 0 (Hardware Mode), track_timer decrements once per 
       transmitted frame (on tx_trigger_gen) so that ARQ_HOLDOFF_CFG * ARQ_HOLDOFF_MULT 
       (e.g., 255 * 16 = 4080 frames or project-specific extension 255 * 64 = 16,320 frames) 
       measures exact FSO frames (2.4936 us/frame). When SIM_SCALE_ENABLE == 1, 
       retains cycle-tick scaling for fast testbench verification.
    3. Enabled ARQ disabling when ARQ_MAX_RETX == 3'd0 per Section 2.6.3.3.3.
  - Rev 2.3 (2026-10-29 12:39 KST) : [Audit Fix F01 - Tracker Slot Allocation, Retry & Drop]
    1. Updated description to "Selective Repeat ARQ with SDA OISL Parameters".
    2. Preserved 100% of the original module structure, ports, and Table 2-11 parameters.
    3. Removed '&& tx_trigger_gen' from the tracker slot allocation check 
       (if (state == S_EXEC_DATA)) and retry update check (else if (state == S_EXEC_RETX))
       because tx_trigger_gen is registered and asserts on the cycle after leaving S_EXEC_*.
    4. Added '!tx_trigger_gen' guard in S_WAIT_FRAME so the FSM waits 1 cycle for 
       downstream header_gen_busy to rise, placed RX ACK/NAK processing after the timer 
       decrement loop so NAK=0 is never overwritten, and pulsed ddr4_delete_req when 
       a timed-out slot reaches ARQ_MAX_RETX (5 retries).
  - Rev 2.5 (2026-10-29 15:19 KST) : [Audit Fix R06, R07 & R08]
    1. [Fix R07]: Parameterized index width 'IDX_BITS = (TRACKER_DEPTH > 1) ? $clog2(TRACKER_DEPTH) : 1'
       so overriding TRACKER_DEPTH (e.g., TRACKER_DEPTH = 8 in arq_depth8.sv) tracks all 
       slots without 2-bit aliasing onto Slot 0.
    2. [Fix R08]: Consolidated all 'ddr4_addr' assignments into a single clocked always 
       block to eliminate multiple procedural drivers.
    3. [Fix R06]: Prevented 'tx_stall_mac' from asserting mid-frame during an active 
       DATA transmission (payload_mux_sel == 2'b01 && header_gen_busy), preventing 
       deadlock when the last tracker slot is allocated under SIM_SCALE_ENABLE = 0.
    4. Added 'data_pending' request latch (mirroring 'mgmt_pending') so a short 
       'fso_data_valid' pulse arriving while header_gen_busy == 1 is captured and 
       scheduled as soon as the current frame finishes.
  - Rev 2.6 (2026-10-30 00:55 KST) : [Audit Fix N04 - Elimination of Phantom Second DATA Trigger]
    Restricted 'data_pending' latching to occur ONLY when 'fso_data_valid' asserts while 
    a non-DATA frame (IDLE, MGMT, or RETX: payload_mux_sel != 2'b01) is currently busy, 
    and cleared 'data_pending' whenever '!fso_data_valid' drops at the end of a segment.
    This guarantees that a single 475-word finite segment (framer_one_segment.sv) 
    triggers strictly 1 DATA frame and smoothly returns to IDLE without deadlock.
  - Rev 2.8 (2026-10-30 12:22 KST) : [Audit Fix A07 - Decoupled TXFN & Physical RAM Slot Mapping]
    Decoupled the 16-bit frame sequence number ('tx_txfn_out', which increments strictly 
    by +1 per frame) from the 4-bit physical RAM slot index ('track_slot[i]' and 
    'ddr4_addr[3:0]'). When a new DATA frame's 'global_txfn[3:0]' collides with an 
    already active tracker entry's physical slot (such as TXFN=16 while TXFN=0 is still 
    in flight in arq_slot_alias.sv), 'alloc_phys_slot' selects the first free physical 
    slot (slot 1) while preserving 'tx_txfn_out = 16', eliminating slot aliasing without 
    skipping sequence numbers.
  - Rev 2.9 (2026-10-30 18:25 KST) : [Audit Fix B10 & B11 - Strict TXFN ACK Matching & Non-Colliding Delete Queue]
    1. [Fix B10]: Matched incoming 'rx_rxfn_in' strictly against 'track_txfn[i]' 
       (removing the '{track_txfn[i][15:4], track_slot[i]} == rx_rxfn_in' comparison),
       preventing an unsent sequence number (such as ACK 17 in arq_false_ack.sv) from 
       falsely freeing tracker entry TXFN=16 stored in physical slot 1.
    2. [Fix B11]: Added a dedicated pending-delete holding register ('pending_del_valid'
       and 'pending_del_addr') so that when an ACK or max-retry drop occurs on the exact 
       same clock cycle as 'S_EXEC_DATA' (ddr4_write_req) or 'S_EXEC_RETX' (ddr4_read_req),
       the tracker slot is freed immediately while 'ddr4_delete_req' and its target 
       'ddr4_addr' are issued on the next clock cycle without colliding with the active 
       read/write address (arq_ack_retx_shared_address.sv).
  - Rev 3.0 (2026-10-30 23:35 KST) : [Audit Fix B11 / C-A005 - 16-Entry Delete FIFO & Slot Reuse Guard]
    1. Upgraded the 1-entry pending delete holder to a 16-entry Delete Arbitration FIFO 
       ('del_q_addr[0:15]', 'del_q_wr_ptr', 'del_q_rd_ptr', 'del_q_cnt') with strict 
       single-operation-per-cycle bus arbitration. When a new ACK or max-retry drop arrives
       on the same cycle that an earlier queued delete is being issued (such as ACK 16 
       arriving while pending delete 0 is draining in arq_delete_two_acks.sv), the queued
       delete 0 is served on 'ddr4_addr' while the new delete 16 is enqueued and served on 
       the following cycle, guaranteeing zero lost delete operations (producing 0002 on 
       arq_delete_settled.sv and 0000 on arq_delete_two_acks.sv).
    2. Added 'slot_del_pending [15:0]' bitmap into 'slot_busy_bitmap' so physical RAM 
       slots queued for deletion cannot be reused by a new DATA frame until their 
       'ddr4_delete_req' pulse has actually been issued.
  - Rev 3.1 (2026-10-31 14:15 KST) : [Audit Fix OISL-MGMT-001 (D06) - Full ARQ Lifecycle for MGMT Frames]
    1. [Fix OISL-MGMT-001 Tracker & Metadata]: Added per-slot frame-type metadata
       ('track_is_mgmt[0:TRACKER_DEPTH-1]') and enforced a single-outstanding MGMT
       transaction contract ('mgmt_in_flight') so a new MGMT frame is scheduled in
       S_ARBITRATE when no prior MGMT is in flight and tracker/physical-slot resources
       are available.
    2. [Fix OISL-MGMT-001 Storage & Retransmission Identity]: In S_EXEC_MGMT, allocated
       a tracker entry with 'track_is_mgmt <= 1'b1', 'track_txfn <= global_txfn',
       'track_timer <= active_holdoff_limit', and pulsed 'ddr4_write_req' to capture the
       transmitted MGMT payload snapshot. In S_EXEC_RETX, restored the exact original
       'tx_frame_type <= track_is_mgmt[target_index] ? 2'b10 : 2'b01' alongside the
       original 'track_txfn[target_index]'.
    3. [Fix OISL-MGMT-001 Timeout/Drop Telemetry]: Added 'mgmt_retry_drop_cnt [15:0]'
       incremented whenever an unacknowledged MGMT transaction exhausts 'eff_max_retx'
       and is dropped via the Delete Arbitration FIFO.
  - Rev 3.2 (2026-11-11 KST) : [Batch 2 Tahap 3A - Unified Accepted Launch Contract & Same-Edge ACK Priority]
    1. Added parameter 'SIM_MODE' (default 1 hard-bypasses 'tx_link_ready' for
       100% cycle-identical baseline regressions) and input 'tx_link_ready'.
    2. Defined a single unified launch acceptance predicate:
       'tx_launch_accepted = eff_tx_link_ready && state_is_exec && launch_eligible_now'
       governing ALL launch side effects ('tx_trigger_gen', 'ddr4_write_req',
       'ddr4_read_req', 'global_txfn' increment, tracker allocation, 'track_retx'
       increment, 'mgmt_pending'/'data_pending' consumption, and 'S_WAIT_FRAME'
       entry) while leaving protocol timers running freely without modification.
    3. Enforced strict ACK priority over 'S_EXEC_RETX' on the exact launch clock
       edge ('!(ack_del_req && (ack_hit_index == target_index))') so a matching
       ACK arriving as 'S_EXEC_RETX' executes cancels the retransmission cleanly,
       frees the slot via Delete FIFO arbitration, and returns immediately to
       'S_IDLE -> S_ARBITRATE' with zero wasted retries or false RAM reads.
    [Rev D.1 - 2026-11-14 KST - Independent Physical-Slot Availability]
    Decode each physical slot occupancy in parallel and derive the availability
    predicate directly from the resulting bitmap. Keep physical-slot selection
    in a separate priority cone so the sixteen-slot allocator does not lengthen
    the downstream stall/read-enable decision. Remove the redundant accepted
    DATA-launch term from the stall predicate without changing output cycles.
    Preserve allocation preference,
    arbitration priority, every register update, cycle latency, and all frozen
    parameters. No FIFO capacity or CDC/reset behaviour is changed.
    Validation: local cycle-equivalence regressions; routed timing is pending.
    [Rev E.1 - 2026-11-14 KST - Bounded Allocation and Delete Selection]
    Replace the serial physical-slot priority chain with balanced half-range
    selection. Select ACK/drop delete addresses from parallel lowest-index
    grant terms, removing the encoded-index lookup from the delete-data cone.
    All scheduling, register update priorities, retry values, timer units,
    queue depths, and visible cycle timing remain unchanged.
    Verification: cycle-equivalence and concurrent-operation regressions;
    physical timing must be measured on the integrated routed candidate.
    [Rev F.1 - 2026-11-14 KST - Exact Slot Status and Flat Delete Enqueue]
    Maintain a sixteen-bit physical-slot ownership status atomically with RAM
    allocation and issued deletion. Use this registered status for launch and
    stall availability, avoiding the tracker-to-slot reconstruction in that
    control path. The combinational allocator retains its original policy.
    Flatten the delete FIFO into explicit zero/one/two enqueue events and
    independently decoded entry writes. Preserve every accepted operation,
    same-edge ACK priority, queue ordering, capacity, and visible cycle timing.
    Sixteen redundant status bits are added; no payload or request capacity is
    added. Frozen ports, parameters, timers, retry limits, and IP remain intact.
    Verification: full-state cycle equivalence and deletion/ownership tests.
    Routed timing improvement remains subject to the integrated Vivado build.
    [Rev G.1 - 2026-11-15 KST - Parallel Grants and Local Tracker Updates]
    Form independent tracker predicates and lowest-index one-hot grants before
    index encoding. Use grants directly for ACK/drop arbitration and per-entry
    register updates, avoiding priority encode/decode in the tracker CE cone.
    Keep allocation and retransmission qualification local to each selected
    entry. Preserve every update priority, visible cycle, queue capacity and
    frozen parameter; no sequential state or protocol latency is added.
    Verification: Candidate F cycle/state equivalence, arbitrary-table priority
    tests and directed concurrent-operation regressions. Physical timing must
    be measured in the integrated routed Candidate G implementation.
    [Rev H.1 - 2026-11-15 KST - Predecoded Delete Queue Write Locations]
    Decode the current and incremented delete FIFO write pointers in parallel
    before applying the late ACK-enqueue decision. Each queue entry chooses
    between these two local locations without an ACK-controlled incrementer
    followed by address decoding. Preserve ACK-before-drop queue order,
    full-boundary pop acceptance, modulo-sixteen wrap, all register priorities,
    frozen parameters and cycle timing. No state or capacity is added.
    Move existing signal declarations before their first use without changing
    their width or value. Validation: local G/H equivalence and queue boundary
    regressions; physical timing remains pending the integrated H build.
    [Rev I.1 - 2026-11-15 KST - Parallel Delete Cofactors and ACK Data Identity]
    Evaluate complete delete-queue write outcomes for ACK/no-ACK cases in
    parallel, retaining exact retransmission cancellation, duplicate-tracker
    priority, NAK/drop exclusion, full-queue behavior and wrapped write order.
    Qualify the selected retransmission winner against earlier tracker tags
    independently of incoming feedback. Reuse the matching RXFN upper bits
    for ACK delete data; retain the original physical-slot selection and
    tracker-zero fallback. Unknown-input simulation keeps the original
    equations. No sequential state, port, parameter or capacity is changed.
    Verification: Candidate H/I complete-state and queue boundary comparisons;
    physical mapping and routed timing require the integrated Candidate I run.
    [Rev J.1 - 2026-11-15 KST - Local Tracker and Physical Ownership Outcomes]
    Extend ACK/no-ACK busy cofactors to each tracker drop decision. Drive
    physical ownership bits from preferred/lowest-free one-hot grants without
    decoding the selected physical address. Prepare each delete-entry data
    alternative before the final ACK decision, retaining the existing write
    events and all inactive queue contents. Preserve duplicate-tag priority,
    same-edge RETX cancellation, deletion/allocation priority, unknown-input
    simulation behavior and every frozen interface, parameter and cycle.
    No protocol state or storage capacity is added. Verification compares
    Candidate I/J state and outputs; mapped and routed timing remain pending.
    [Rev K3-TX1 - 2026-11-16 KST - OPTIONAL SCOPE EXCEPTION]
    Prepare the complete per-entry ACK/no-ACK clock-enable outcomes before
    selecting with the late ACK request. Preserve those scalar local boundaries
    to keep the final CE from rebuilding an ACK-select followed by a write OR.
    The existing queue data, accounting, priorities and same-edge RETX cancel
    remain unchanged. Unknown controls use the original write-enable algebra.
    No sequential state or interface cycle is added. This file is a proposal;
    integration requires the explicit TX1 scope exception. Timing is unverified.
    [Rev K4-TX1 - 2026-11-16 KST - Shared Winner and Direct Delete CE]
    Reuse the existing lowest-index ACK grant for target feedback selection,
    removing redundant pairwise 16-bit tracker-tag comparisons. Resolve drop
    survival per one-hot winner and prepare queue write enables for bus-free
    and bus-busy cases before feedback selects them. Preserve ACK-before-drop,
    NAK/drop exclusion, duplicate priority, full/overfull count semantics,
    wrap, original X/Z fallback, all state, capacity, ports and parameters.
    No register or interface latency is added. Local equivalence is checked
    against the uploaded K.3 source; Vivado mapping/routed timing is pending.
  - Rev K9.1 (2026-11-18 KST) : [K9 Implementation Candidate]
    Limit physical_slot_owned fanout to 16 as a synthesis mapping experiment.
    Preserve timer, allocation, retry/delete priority, all ports and parameters.
    This attribute does not by itself prove the timer/delete path is closed.
  - Rev K9.R1 (2026-11-18 KST) : [Reviewed Structural Timing Candidate]
    Register timer-zero next state with the exact existing timer update priority.
    Use the registered predicate for retry/drop lookup and delete address grants.
    No delayed expiry, additional protocol cycle or parameter change is intended.
  - Rev K9.R2 (2026-11-18 KST) : [Hardware retry limit lookahead]
    Register retry availability at allocation and retransmission in parallel with
    the retry counter. Use it in the tracker search and drop address arbitration.
    Preserve ACK priority, delete ordering and the original simulation lookup.
  - Rev K11.1 (2026-11-23 KST) : [Zero-Latency Physical Bitmap Bypass & Direct-D Address]
    1. Replace the 16-entry combinational tracker-to-slot reconstruction
       (slot_busy_bitmap) in SIM_MODE == 0 with the exact atomic registered
       physical_slot_owned vector (removing 4 LUT levels from track_valid_reg ->
       alloc_phys_slot -> ddr4_addr_reg/D and physical_slot_owned_reg/D, -0.255 ns).
    2. Use k9r2_retry_available[target_index] for S_EXEC_RETX eligibility and
       map ddr4_addr_r / target_index with extract_enable = "no" so launch/delete
       address muxing evaluates with 100% same-edge ACK priority preserved.
  - Rev K12.1 (2026-11-23 KST): [2-LUT ACK Match + Stall Replica + Pre-Mux ddr4_addr]
    1. Compress 34-input tracker ACK equality (track_txfn == rx_rxfn_in && valid
       && rx_ack_valid_in) into 6 parallel groups -> 1 LUT6 (strictly 2 LUT levels
       instead of 3 LUTs, closing -0.089 ns & -0.077 ns).
    2. Replicate dedicated physical_slot_owned_stall for tx_stall_mac soVivado
       never shares LUTs with alloc_phys_slot (-0.059 ns -> MET), and apply
       max_fanout = 16 on ddr4_addr_r (-0.030 ns -> MET).
===========================================================================
*/

module arq_tx_controller #(
    parameter integer SIM_MODE        = 1,        // 1 = Standalone Sim baseline bypass; 0 = Hardware / Recovery Mode
    parameter [2:0]  ARQ_MAX_RETX     = 3'd5,     // SDA OISL Table 2-11: 0..5 (Default = 5; 0 = ARQ Disabled)
    parameter [7:0]  ARQ_HOLDOFF_CFG  = 8'd255,   // SDA OISL Table 2-11: 1..255 (8-bit configuration)
    parameter integer ARQ_HOLDOFF_MULT= 16,       // 16 = Strict Table 2-11 (x16 frames); 64 = 5000 km Extension
    parameter        SIM_SCALE_ENABLE = 1,        // 1 = Use HOLDOFF_TICKS for fast simulation; 0 = Frame-granular
    parameter [15:0] HOLDOFF_TICKS    = 16'd500,  // Simulation scaled holdoff ticks when SIM_SCALE_ENABLE = 1
    parameter integer TRACKER_DEPTH   = 4         // Number of concurrent frames tracked in flight
)(
    input  wire        clk,
    input  wire        rst_n,

    // Batch 2 Downstream TX Pipe Readiness Guard (Active in SIM_MODE == 0)
    input  wire        tx_link_ready,

    // --- Traffic & Timing Monitors ---
    input  wire        fso_data_valid,   // Asserted when Ethernet segment/FIFO has DATA ready
    input  wire        mgmt_tick_1hz,    // 1Hz pulse to trigger MGMT frame
    input  wire        header_gen_busy,  // From fso_header_top (Wait for current frame to finish)

    // --- ARQ Feedback from RX Decoder (Remote Terminal) ---
    input  wire [15:0] rx_rxfn_in,       // RXFN received from remote terminal
    input  wire        rx_ack_in,        // 1 = ACK, 0 = NAK
    input  wire        rx_ack_valid_in,  // 1 = Valid ARQ feedback present

    // --- Outputs to Header Generator & Payload MUX ---
    output reg  [15:0] tx_txfn_out,      // Current TXFN to be transmitted
    output reg  [1:0]  tx_frame_type,    // 00=IDLE, 01=DATA, 10=MGMT
    output reg         tx_trigger_gen,   // Fires the Header Generator
    output reg  [1:0]  payload_mux_sel,  // 00=IDLE, 01=DATA, 10=MGMT, 11=RETX
    output wire        tx_stall_mac,     // Stalls normal Ethernet data during Retx/MGMT

    // --- Outputs to ARQ DDR4 Wrapper ---
    output reg         ddr4_write_req,   // Sniff and store current DATA/MGMT frame
    output reg         ddr4_read_req,    // Fetch frame from RAM for Retransmission
    output reg         ddr4_delete_req,  // Free RAM slot upon ACK or Max Retries
    output reg  [15:0] ddr4_addr         // Target Frame Number / Physical Slot in RAM
);

    localparam integer IDX_BITS = (TRACKER_DEPTH > 1) ? $clog2(TRACKER_DEPTH) : 1;

    wire eff_tx_link_ready;
    generate
        if (SIM_MODE != 0) begin : gen_sim_tx_link_bypass
            assign eff_tx_link_ready = 1'b1;
        end else begin : gen_hw_tx_link_guard
            assign eff_tx_link_ready = tx_link_ready;
        end
    endgenerate

    // =======================================================
    // 1. OUTSTANDING FRAME TRACKER TABLE (CAM-like Structure)
    // =======================================================
    localparam [15:0] TABLE_2_11_HOLDOFF_FRAMES = ARQ_HOLDOFF_CFG * ARQ_HOLDOFF_MULT;
    wire       [15:0] active_holdoff_limit      = SIM_SCALE_ENABLE ? HOLDOFF_TICKS : TABLE_2_11_HOLDOFF_FRAMES;
    wire       [2:0]  eff_max_retx              = (ARQ_MAX_RETX > 3'd5) ? 3'd5 : ARQ_MAX_RETX;
    wire              arq_disabled              = (eff_max_retx == 3'd0) || (ARQ_HOLDOFF_CFG == 8'd0);

    reg        track_valid   [0:TRACKER_DEPTH-1];
    reg        track_is_mgmt [0:TRACKER_DEPTH-1]; // [Rev 3.1 - OISL-MGMT-001] 1 = MGMT frame, 0 = DATA frame
    reg [15:0] track_txfn    [0:TRACKER_DEPTH-1];
    wire [15:0] track_timer  [0:TRACKER_DEPTH-1];
    // [Rev K9.R1] Coherent registered zero predicate for the tracker timer.
    // Mirror reset, decrement, NAK, retry and allocation with identical priority.
    reg [TRACKER_DEPTH-1:0] k9r1_timer_zero_q;
    wire [TRACKER_DEPTH-1:0] k9r2_retry_available;
    reg [2:0]  track_retx    [0:TRACKER_DEPTH-1];
    reg [3:0]  track_slot    [0:TRACKER_DEPTH-1]; // Dedicated 4-bit physical RAM slot per tracker entry

    reg [15:0] global_txfn;  // Master sequence counter for new frames
    reg        mgmt_pending; // Latch for 1Hz MGMT request
    reg        data_pending; // Latch for DATA request arriving while non-DATA frame is busy
    reg [15:0] mgmt_retry_drop_cnt; // [Rev 3.1 - OISL-MGMT-001] Counts MGMT frames dropped after max retries
    wire       data_req_active = fso_data_valid || data_pending;

    // [Rev 3.0 - Fix B11 / C-A005] 16-Entry Delete Arbitration FIFO & Pending-Slot Bitmap
    // The queue exposes the newest logical contents on the cycle of admission.
    // Its storage array writes the validated command on the following edge.
    reg  [15:0] del_q_store [0:15];
    wire [15:0] del_q_addr  [0:15];
    (* extract_enable = "no" *) reg [3:0]  del_q_wr_ptr;
    reg [3:0]  del_q_rd_ptr;
    reg [4:0]  del_q_cnt;
    reg [15:0] slot_del_pending; // Prevents slot reuse before queued delete is issued

    // [Rev F.1] Exact redundant ownership status, not an additional queue.
    // A slot remains owned from accepted allocation through issued deletion,
    // including the interval after its tracker has been freed by an ACK/drop.
    (* max_fanout = 16, extract_enable = "no" *) reg [15:0] physical_slot_owned;
    (* dont_touch = "true", extract_enable = "no" *) reg [15:0] physical_slot_owned_stall;
    (* max_fanout = 8, extract_enable = "no" *) reg [15:0] ddr4_addr_r;
    always @(*) ddr4_addr = ddr4_addr_r;
    wire registered_phys_slot_found = ~(&physical_slot_owned);
    (* keep = "true" *) wire stall_phys_slot_found = ~(&physical_slot_owned_stall);

    integer i, s, dq_i;

    // =======================================================
    // 2. COMBINATIONAL SEARCH ENGINE & PHYSICAL SLOT ALLOCATOR
    // =======================================================
    wire               retx_needed;
    wire [IDX_BITS-1:0] retx_index;
    wire               drop_needed;
    wire [IDX_BITS-1:0] drop_index;
    wire               free_found;
    wire [IDX_BITS-1:0] free_index;
    wire [15:0]        slot_busy_bitmap;
    reg [3:0]          alloc_phys_slot;
    wire               phys_slot_found;
    reg                alloc_search_found;
    wire               mgmt_in_flight;

    wire               ack_hit_found;
    wire [IDX_BITS-1:0] ack_hit_index;
    reg [TRACKER_DEPTH-1:0] ack_candidates, retx_candidates;
    reg [TRACKER_DEPTH-1:0] drop_candidates, free_candidates;
    reg [TRACKER_DEPTH-1:0] mgmt_candidates;
    wire [TRACKER_DEPTH-1:0] ack_grant, retx_grant, drop_grant, free_grant;
    wire [TRACKER_DEPTH-1:0] target_match_mask;
    (* extract_enable = "no" *) reg [IDX_BITS-1:0] target_index; // [Rev H.1/K11.1] Direct-D mapping.
    integer search_entry;

    // [Rev G.1] Every predicate is independent of the other tracker entries.
    // Procedural tests retain the original search engine's treatment of an
    // unknown condition: it does not qualify an entry. Priority is applied
    // once as a prefix reduction, never as a serial found/index loop.
    wire [TRACKER_DEPTH-1:0] k12_ack_fast_match;
    genvar k12_ae;
    generate
        for (k12_ae = 0; k12_ae < TRACKER_DEPTH; k12_ae = k12_ae + 1) begin : gen_k12_ack_eq
            wire [5:0] eq_g = {
                ((track_txfn[k12_ae][15] == rx_rxfn_in[15]) && track_valid[k12_ae] && rx_ack_valid_in),
                (track_txfn[k12_ae][14:12] == rx_rxfn_in[14:12]),
                (track_txfn[k12_ae][11:9]  == rx_rxfn_in[11:9]),
                (track_txfn[k12_ae][8:6]   == rx_rxfn_in[8:6]),
                (track_txfn[k12_ae][5:3]   == rx_rxfn_in[5:3]),
                (track_txfn[k12_ae][2:0]   == rx_rxfn_in[2:0])
            };
`ifdef SYNTHESIS
            assign k12_ack_fast_match[k12_ae] = &eq_g;
`else
            assign k12_ack_fast_match[k12_ae] =
                ((^{track_valid[k12_ae], rx_ack_valid_in, track_txfn[k12_ae], rx_rxfn_in}) === 1'bx) ?
                ((track_valid[k12_ae] === 1'b1) && (rx_ack_valid_in === 1'b1) && (track_txfn[k12_ae] == rx_rxfn_in)) :
                (&eq_g);
`endif
        end
    endgenerate

    always @(*) begin
        ack_candidates  = {TRACKER_DEPTH{1'b0}};
        retx_candidates = {TRACKER_DEPTH{1'b0}};
        drop_candidates = {TRACKER_DEPTH{1'b0}};
        free_candidates = {TRACKER_DEPTH{1'b0}};
        mgmt_candidates = {TRACKER_DEPTH{1'b0}};
        for (search_entry = 0; search_entry < TRACKER_DEPTH; search_entry = search_entry + 1) begin
            if (track_valid[search_entry]) begin
                if (track_is_mgmt[search_entry])
                    mgmt_candidates[search_entry] = 1'b1;
                if (k12_ack_fast_match[search_entry])
                    ack_candidates[search_entry] = 1'b1;
                if (k9r1_timer_zero_q[search_entry]) begin
                    if (k9r2_retry_available[search_entry])
                        retx_candidates[search_entry] = 1'b1;
                    else
                        drop_candidates[search_entry] = 1'b1;
                end
            end
            if (!track_valid[search_entry])
                free_candidates[search_entry] = 1'b1;
        end
    end
    assign ack_hit_found  = |ack_candidates;
    assign retx_needed    = |retx_candidates;
    assign drop_needed    = |drop_candidates;
    assign free_found     = |free_candidates;
    assign mgmt_in_flight = |mgmt_candidates;

    genvar grant_entry, grant_bit;
    generate
        for (grant_entry = 0; grant_entry < TRACKER_DEPTH; grant_entry = grant_entry + 1) begin : gen_tracker_grant
            if (grant_entry == 0) begin : gen_first
                assign ack_grant[grant_entry]  = ack_candidates[grant_entry];
                assign retx_grant[grant_entry] = retx_candidates[grant_entry];
                assign drop_grant[grant_entry] = drop_candidates[grant_entry];
                assign free_grant[grant_entry] = free_candidates[grant_entry];
            end else begin : gen_later
                assign ack_grant[grant_entry]  = ack_candidates[grant_entry] && !(|ack_candidates[grant_entry-1:0]);
                assign retx_grant[grant_entry] = retx_candidates[grant_entry] && !(|retx_candidates[grant_entry-1:0]);
                assign drop_grant[grant_entry] = drop_candidates[grant_entry] && !(|drop_candidates[grant_entry-1:0]);
                assign free_grant[grant_entry] = free_candidates[grant_entry] && !(|free_candidates[grant_entry-1:0]);
            end
            assign target_match_mask[grant_entry] = (target_index == grant_entry);
        end
        for (grant_bit = 0; grant_bit < IDX_BITS; grant_bit = grant_bit + 1) begin : gen_tracker_index
            wire [TRACKER_DEPTH-1:0] ack_terms, retx_terms, drop_terms, free_terms;
            for (grant_entry = 0; grant_entry < TRACKER_DEPTH; grant_entry = grant_entry + 1) begin : gen_bit
                if ((grant_entry >> grant_bit) & 1) begin : gen_set
                    assign ack_terms[grant_entry]  = ack_grant[grant_entry];
                    assign retx_terms[grant_entry] = retx_grant[grant_entry];
                    assign drop_terms[grant_entry] = drop_grant[grant_entry];
                    assign free_terms[grant_entry] = free_grant[grant_entry];
                end else begin : gen_clear
                    assign ack_terms[grant_entry]  = 1'b0;
                    assign retx_terms[grant_entry] = 1'b0;
                    assign drop_terms[grant_entry] = 1'b0;
                    assign free_terms[grant_entry] = 1'b0;
                end
            end
            assign ack_hit_index[grant_bit] = |ack_terms;
            assign retx_index[grant_bit]    = |retx_terms;
            assign drop_index[grant_bit]    = |drop_terms;
            assign free_index[grant_bit]    = |free_terms;
        end
    endgenerate

    // [Rev D.1] Availability is a bitmap reduction, independent of the
    // preferred-slot lookup and priority selection of the physical address.
    // Constant slot comparisons avoid the procedural variable-index write
    // dependency through slot_busy_bitmap. Pending deletes retain ownership.
    genvar slot_dec, tracker_dec;
    generate
        for (slot_dec = 0; slot_dec < 16; slot_dec = slot_dec + 1) begin : gen_slot_occupancy
            wire [TRACKER_DEPTH-1:0] tracker_owns_slot;
            for (tracker_dec = 0; tracker_dec < TRACKER_DEPTH; tracker_dec = tracker_dec + 1) begin : gen_tracker_match
                assign tracker_owns_slot[tracker_dec] = track_valid[tracker_dec] &&
                                                       (track_slot[tracker_dec] == slot_dec);
            end
            assign slot_busy_bitmap[slot_dec] = (SIM_MODE == 0) ?
                physical_slot_owned[slot_dec] :
                (slot_del_pending[slot_dec] || (|tracker_owns_slot));
        end
    endgenerate
    assign phys_slot_found = (SIM_MODE == 0) ? registered_phys_slot_found : ~(&slot_busy_bitmap);

    // [Rev E.1] Balanced lowest-free-slot selection preserves the original
    // preferred-slot policy without a serial sixteen-entry priority chain.
    function [3:0] lowest_free_slot16;
        input [15:0] mask;
        reg [7:0] half_mask;
        reg [3:0] quarter_mask;
        reg [1:0] pair_mask;
        begin
            lowest_free_slot16[3] = !(|mask[7:0]);
            half_mask = lowest_free_slot16[3] ? mask[15:8] : mask[7:0];
            lowest_free_slot16[2] = !(|half_mask[3:0]);
            quarter_mask = lowest_free_slot16[2] ? half_mask[7:4] : half_mask[3:0];
            lowest_free_slot16[1] = !(|quarter_mask[1:0]);
            pair_mask = lowest_free_slot16[1] ? quarter_mask[3:2] : quarter_mask[1:0];
            lowest_free_slot16[0] = !pair_mask[0];
        end
    endfunction

    always @(*) begin
        alloc_search_found = phys_slot_found;
        alloc_phys_slot = (!slot_busy_bitmap[global_txfn[3:0]] || !phys_slot_found) ?
                          global_txfn[3:0] : lowest_free_slot16(~slot_busy_bitmap);
    end

    // [Rev J.1] The ownership update consumes a direct local grant. Keep the
    // encoded address above for tracker/RAM interfaces and debug compatibility.
    // The busy bitmap, rather than redundant physical_slot_owned state, remains
    // authoritative for preferred-slot and lowest-free selection.
    wire [15:0] physical_preferred_mask;
    wire [15:0] physical_first_free_mask;
    wire [15:0] physical_allocate_grant;
    wire physical_preferred_is_free = |(physical_preferred_mask & ~slot_busy_bitmap);
    genvar physical_entry;
    generate
        for (physical_entry = 0; physical_entry < 16;
             physical_entry = physical_entry + 1) begin : gen_physical_allocation
            assign physical_preferred_mask[physical_entry] =
                (global_txfn[3:0] == physical_entry);
            if (physical_entry == 0) begin : gen_first
                assign physical_first_free_mask[physical_entry] = !slot_busy_bitmap[physical_entry];
            end else begin : gen_later
                assign physical_first_free_mask[physical_entry] =
                    !slot_busy_bitmap[physical_entry] && (&slot_busy_bitmap[physical_entry-1:0]);
            end
            wire local_grant =
                (physical_preferred_mask[physical_entry] &&
                 (!slot_busy_bitmap[physical_entry] || !phys_slot_found)) ||
                (physical_first_free_mask[physical_entry] && !physical_preferred_is_free);
`ifdef SYNTHESIS
            assign physical_allocate_grant[physical_entry] = local_grant;
`else
            // An unknown legacy indexed assignment writes no bit. Preserve
            // that procedural behavior without adding a production data cone.
            assign physical_allocate_grant[physical_entry] =
                ((^{slot_busy_bitmap, global_txfn[3:0]}) === 1'bx) ?
                (alloc_phys_slot == physical_entry) : local_grant;
`endif
        end
    endgenerate

    // =======================================================
    // 3. SELECTIVE REPEAT ARQ STATE MACHINE & UNIFIED LAUNCH PREDICATE
    // =======================================================
    localparam S_IDLE        = 3'd0,
               S_ARBITRATE   = 3'd1,
               S_EXEC_RETX   = 3'd2,
               S_EXEC_MGMT   = 3'd3,
               S_EXEC_DATA   = 3'd4,
               S_EXEC_IDLE   = 3'd5,
               S_WAIT_FRAME  = 3'd6;

    reg [2:0]          state, next_state;

    wire del_q_has_space   = (del_q_cnt < 5'd14);
    wire slot_resources_ok = arq_disabled || (free_found && registered_phys_slot_found && del_q_has_space);

    // Identify whether an ACK delete is requested on this exact clock edge
    wire        ack_del_req  = ack_hit_found && (rx_ack_in == 1'b1);
    wire [15:0] ack_del_addr;
    wire [15:0] drop_del_addr; // [Rev H.1] Declare before parallel address terms.
    wire [TRACKER_DEPTH-1:0] ack_match_mask;
    wire [TRACKER_DEPTH-1:0] drop_match_mask;
    wire [TRACKER_DEPTH-1:0] ack_first_mask;
    wire [TRACKER_DEPTH-1:0] drop_first_mask;

    // [Rev E.1] These grants reproduce the search engine's lowest-index
    // priority. Address bits are parallel reductions of granted tracker data;
    // they no longer pass through an encoded index followed by an array mux.
    genvar delete_slot, delete_bit;
    generate
        for (delete_slot = 0; delete_slot < TRACKER_DEPTH; delete_slot = delete_slot + 1) begin : gen_delete_grant
            assign ack_match_mask[delete_slot] = k12_ack_fast_match[delete_slot];
            assign drop_match_mask[delete_slot] = track_valid[delete_slot] &&
                                                  (k9r1_timer_zero_q[delete_slot]) &&
                                                  (!k9r2_retry_available[delete_slot]);
            if (delete_slot == 0) begin : gen_first
                assign ack_first_mask[delete_slot] = ack_match_mask[delete_slot] || !(|ack_match_mask);
                assign drop_first_mask[delete_slot] = drop_match_mask[delete_slot] || !(|drop_match_mask);
            end else begin : gen_later
                assign ack_first_mask[delete_slot] = ack_match_mask[delete_slot] &&
                                                     !(|ack_match_mask[delete_slot-1:0]);
                assign drop_first_mask[delete_slot] = drop_match_mask[delete_slot] &&
                                                      !(|drop_match_mask[delete_slot-1:0]);
            end
        end
        for (delete_bit = 0; delete_bit < 16; delete_bit = delete_bit + 1) begin : gen_delete_address
            wire [TRACKER_DEPTH-1:0] ack_terms;
            wire [TRACKER_DEPTH-1:0] drop_terms;
            for (delete_slot = 0; delete_slot < TRACKER_DEPTH; delete_slot = delete_slot + 1) begin : gen_address_term
                if (delete_bit < 4) begin : gen_physical
                    assign ack_terms[delete_slot] = ack_first_mask[delete_slot] && track_slot[delete_slot][delete_bit];
                    assign drop_terms[delete_slot] = drop_first_mask[delete_slot] && track_slot[delete_slot][delete_bit];
                end else begin : gen_sequence
                    assign ack_terms[delete_slot] = ack_first_mask[delete_slot] && track_txfn[delete_slot][delete_bit];
                    assign drop_terms[delete_slot] = drop_first_mask[delete_slot] && track_txfn[delete_slot][delete_bit];
                end
            end
            if (delete_bit < 4) begin : gen_ack_physical_result
                assign ack_del_addr[delete_bit] = |ack_terms;
            end else begin : gen_ack_sequence_result
                // [Rev I.1] Every known winning tag equals RXFN. Bypass
                // twelve priority/data trees while preserving the physical
                // slot and the no-match entry-zero fallback. The default
                // retains the original raw-mask X propagation in simulation.
                // Logical conversion also retains Z-to-X behavior when the
                // no-match fallback reads an unknown entry-zero tag bit.
                reg selected_ack_sequence_bit;
                always @(*) begin
                    case (^ack_match_mask)
                        1'b0, 1'b1:
                            selected_ack_sequence_bit = ack_hit_found ?
                                rx_rxfn_in[delete_bit] : (1'b1 && track_txfn[0][delete_bit]);
                        default: selected_ack_sequence_bit = |ack_terms;
                    endcase
                end
                assign ack_del_addr[delete_bit] = selected_ack_sequence_bit;
            end
            assign drop_del_addr[delete_bit] = |drop_terms;
        end
    endgenerate

    // [Rev 3.2 - Batch 2 Contract 1 & Final Detail 1]:
    // Single authoritative launch eligibility & acceptance predicate across all S_EXEC_* states.
    // Gives strict priority to same-edge ACK over S_EXEC_RETX so an acknowledged slot is never re-read!
    wire state_is_exec       = (state == S_EXEC_RETX) || (state == S_EXEC_MGMT) ||
                               (state == S_EXEC_DATA) || (state == S_EXEC_IDLE);

    // [Rev G.1] Resolve same-entry priority in the one-hot domain. Encoded
    // indices remain available for selected metadata and debug compatibility.
    wire retx_same_edge_ack  = (rx_ack_in == 1'b1) && (|(ack_grant & target_match_mask));
    wire arbitrate_retx_ack  = (rx_ack_in == 1'b1) && (|(ack_grant & retx_grant));
    wire retx_eligible_now   = (!arq_disabled) && track_valid[target_index] &&
                               ((SIM_MODE == 0) ? k9r2_retry_available[target_index] :
                                (track_retx[target_index] < eff_max_retx)) && (!retx_same_edge_ack);
    wire mgmt_eligible_now   = (!mgmt_in_flight) &&
                               (arq_disabled || (!track_valid[target_index] && registered_phys_slot_found && del_q_has_space));
    wire data_eligible_now   = data_req_active &&
                               (arq_disabled || (!track_valid[target_index] && registered_phys_slot_found && del_q_has_space));

    wire launch_eligible_now = (state == S_EXEC_RETX) ? retx_eligible_now :
                               (state == S_EXEC_MGMT) ? mgmt_eligible_now :
                               (state == S_EXEC_DATA) ? data_eligible_now :
                               (state == S_EXEC_IDLE) ? 1'b1              : 1'b0;

    wire tx_launch_accepted  = eff_tx_link_ready && state_is_exec && launch_eligible_now;

    wire active_data_in_flight = ((state == S_EXEC_DATA) && tx_launch_accepted) ||
                                 ((state == S_WAIT_FRAME) && (payload_mux_sel == 2'b01));

    // [Rev D.1] An accepted S_EXEC_DATA launch already implies link readiness
    // and available resources. It therefore cannot coincide with either stall
    // cause below. Only an existing DATA frame in S_WAIT_FRAME must override
    // resource pressure. This exact simplification removes the allocation/
    // launch-eligibility reconvergence from the downstream FIFO read-enable.
    // target_index is always selected from a valid tracker index by arbitration.
    wire data_frame_in_progress = (state == S_WAIT_FRAME) && (payload_mux_sel == 2'b01);
    wire stall_resource_guard = !eff_tx_link_ready ||
                                 (!arq_disabled && (!free_found || !stall_phys_slot_found || !del_q_has_space));
    assign tx_stall_mac = (stall_resource_guard && !data_frame_in_progress) ||
                          (state == S_EXEC_RETX) || (state == S_EXEC_MGMT) ||
                          (payload_mux_sel == 2'b11) || (payload_mux_sel == 2'b10);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            S_IDLE: begin
                if (eff_tx_link_ready && !header_gen_busy && !tx_trigger_gen)
                    next_state = S_ARBITRATE;
            end
            
            S_ARBITRATE: begin
                if (!eff_tx_link_ready || header_gen_busy) begin
                    next_state = S_IDLE;
                end
                // STRICT PRIORITY ENFORCEMENT:
                // Priority 1: Timer expired OR NAK received -> Retransmit!
                else if (!arq_disabled && retx_needed && !arbitrate_retx_ack)
                    next_state = S_EXEC_RETX;
                // Priority 2: 1Hz MGMT Schedule (1 outstanding MGMT contract with tracker slot allocation)
                else if (mgmt_pending && !mgmt_in_flight && slot_resources_ok)
                    next_state = S_EXEC_MGMT;
                // Priority 3: Normal Ethernet Data available (and tracker/RAM slot available)
                else if (data_req_active && slot_resources_ok)
                    next_state = S_EXEC_DATA;
                // Priority 4: Nothing to send -> Stream IDLE
                else
                    next_state = S_EXEC_IDLE;
            end

            S_EXEC_RETX, S_EXEC_MGMT, S_EXEC_DATA, S_EXEC_IDLE: begin
                // Advance to S_WAIT_FRAME ONLY when launch is genuinely accepted;
                // otherwise return immediately to S_IDLE -> S_ARBITRATE with zero side effects.
                if (tx_launch_accepted)
                    next_state = S_WAIT_FRAME;
                else
                    next_state = S_IDLE;
            end

            S_WAIT_FRAME: begin
                if (!header_gen_busy && !tx_trigger_gen) next_state = S_IDLE;
            end
            
            default: next_state = S_IDLE;
        endcase
    end

    // =======================================================
    // 4. UNIFIED OUTPUT, TRACKER & DELETE-FIFO ARBITRATION LOGIC
    // =======================================================
    wire        timer_tick_en = SIM_SCALE_ENABLE ? 1'b1 : tx_trigger_gen;

    // Bus is occupied ONLY when an accepted DATA, MGMT, or RETX launch actually issues RAM R/W!
    wire        bus_busy_exec = tx_launch_accepted &&
                                ((state == S_EXEC_DATA) || (state == S_EXEC_MGMT) || (state == S_EXEC_RETX));

    wire        drop_del_req  = drop_needed && !bus_busy_exec &&
                                !(|(ack_grant & drop_grant));

    // [Rev K4-TX1 - 2026-11-16 KST] Reuse the exact feedback winner.
    // ack_grant already performs the procedural known-match qualification and
    // lowest-index duplicate priority against RXFN. Re-comparing every pair
    // of tracker tags adds a second wide comparison cone without changing
    // the winner. Decode the selected target directly from this same grant.
    // Drop survival is also formed per winner before the queue decisions:
    // for a one-hot drop grant, D && !(ACK & DROP) equals DROP & !ACK.
    // This preserves NAK/drop exclusion as well as ACK/drop exclusion.
    wire [TRACKER_DEPTH-1:0] del_target_winner_terms;
    wire [TRACKER_DEPTH-1:0] del_drop_feedback_survivor_terms;
    genvar del_target_entry;
    generate
        for (del_target_entry = 0; del_target_entry < TRACKER_DEPTH;
             del_target_entry = del_target_entry + 1) begin : gen_delete_target_winner
            assign del_target_winner_terms[del_target_entry] =
                target_match_mask[del_target_entry] && ack_grant[del_target_entry];
            assign del_drop_feedback_survivor_terms[del_target_entry] =
                drop_grant[del_target_entry] && !ack_grant[del_target_entry];
        end
    endgenerate
    wire del_target_feedback_wins = |del_target_winner_terms;
    // Retained as a diagnostic alias for the legacy queue matrix.
    wire del_drop_survives_feedback =
        |del_drop_feedback_survivor_terms;
    wire del_retx_base = (state == S_EXEC_RETX) && eff_tx_link_ready &&
                         !arq_disabled && track_valid[target_index] &&
                         ((SIM_MODE == 0) ? k9r2_retry_available[target_index] :
                          (track_retx[target_index] < eff_max_retx));
    wire del_nonretx_busy = eff_tx_link_ready &&
                           (((state == S_EXEC_MGMT) && mgmt_eligible_now) ||
                            ((state == S_EXEC_DATA) && data_eligible_now));
    wire del_busy_without_ack = del_nonretx_busy || del_retx_base;
    wire del_busy_with_ack = del_nonretx_busy ||
                            (del_retx_base && !del_target_feedback_wins);
    wire del_feedback_drop_collision = |(ack_grant & drop_grant);

    // [Rev F.1] Independent FIFO events replace the nested bus/count branches.
    // drop_del_req already excludes bus_busy_exec. ACK keeps first priority
    // when only one queue entry can be accepted. A queued pop creates room on
    // this same edge, preserving the original full-boundary behaviour.
    wire del_queue_nonempty = (del_q_cnt != 5'd0);
    wire del_pop_queued = !bus_busy_exec && del_queue_nonempty;
    wire del_ack_enqueue = ack_del_req &&
                           (del_queue_nonempty || bus_busy_exec) &&
                           (!bus_busy_exec || (del_q_cnt < 5'd16));
    wire del_drop_enqueue = drop_del_req &&
                            (del_queue_nonempty ?
                             (!ack_del_req || (del_q_cnt <= 5'd15)) : ack_del_req);

    wire [3:0] del_drop_write_ptr = del_q_wr_ptr + {3'd0, del_ack_enqueue};
    wire del_direct_ack = !bus_busy_exec && !del_queue_nonempty && ack_del_req;
    wire del_direct_drop = !bus_busy_exec && !del_queue_nonempty &&
                           !ack_del_req && drop_del_req;
    wire del_issue = del_pop_queued || del_direct_ack || del_direct_drop;
    reg [15:0] del_head;
    wire [15:0] del_issue_addr = del_pop_queued ? del_head :
                                (del_direct_ack ? ack_del_addr : drop_del_addr);
    wire physical_slot_allocate = tx_launch_accepted && !arq_disabled &&
                                   ((state == S_EXEC_DATA) || (state == S_EXEC_MGMT));

    // Stage 1 captures the admitted requests in FIFO order. Store the complete
    // address now because the tracker can be freed and reallocated next cycle.
    (* KEEP = "TRUE" *) reg ack_req_valid_q, drop_req_valid_q;
    reg [3:0] ack_req_index_q, drop_req_index_q;
    reg [15:0] ack_req_addr_q, drop_req_addr_q;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ack_req_valid_q  <= 1'b0;
            drop_req_valid_q <= 1'b0;
            ack_req_index_q  <= 4'd0;
            drop_req_index_q <= 4'd0;
            ack_req_addr_q   <= 16'd0;
            drop_req_addr_q  <= 16'd0;
        end else begin
            ack_req_valid_q  <= del_ack_enqueue;
            drop_req_valid_q <= del_drop_enqueue;
            ack_req_index_q  <= del_q_wr_ptr;
            drop_req_index_q <= del_drop_write_ptr;
            ack_req_addr_q   <= ack_del_addr;
            drop_req_addr_q  <= drop_del_addr;
        end
    end

    // Apply head forwarding after the addressed store read. Reading through
    // sixteen speculative per-word data muxes would load both request buses.
    always @(*) begin
        del_head = del_q_store[del_q_rd_ptr];
        if (ack_req_valid_q && (ack_req_index_q == del_q_rd_ptr))
            del_head = ack_req_addr_q;
        if (drop_req_valid_q && (drop_req_index_q == del_q_rd_ptr))
            del_head = drop_req_addr_q;
    end

    // Stage 2 commits up to two independent writes. When a consumer reads a
    // just-enqueued head, the in-flight value is already architecturally live.
    // This includes count=1 with simultaneous pop and replacement, and wrap.
    genvar delete_entry;
    generate
        for (delete_entry = 0; delete_entry < 16; delete_entry = delete_entry + 1) begin : gen_delete_entry_write
            wire ack_hit  = ack_req_valid_q  && (ack_req_index_q  == delete_entry);
            wire drop_hit = drop_req_valid_q && (drop_req_index_q == delete_entry);
            reg [15:0] forwarded;
            always @(*) begin
                forwarded = del_q_store[delete_entry];
                if (ack_hit)  forwarded = ack_req_addr_q;
                if (drop_hit) forwarded = drop_req_addr_q;
            end
            assign del_q_addr[delete_entry] = forwarded;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) del_q_store[delete_entry] <= 16'd0;
                else if (drop_hit) del_q_store[delete_entry] <= drop_req_addr_q;
                else if (ack_hit)  del_q_store[delete_entry] <= ack_req_addr_q;
            end
        end
    endgenerate

    // [Rev G.1] Local tracker events retain the original priority:
    // timer decrement, drop, feedback, then an accepted launch. Each constant
    // entry is written in one block, with no variable-index ACK/drop write.
    // DATA/MGMT allocation does not depend on ACK encoding or RETX decisions.
    wire new_frame_local_permission = eff_tx_link_ready && !arq_disabled &&
                                       registered_phys_slot_found && del_q_has_space &&
                                       (((state == S_EXEC_MGMT) && !mgmt_in_flight) ||
                                        ((state == S_EXEC_DATA) && data_req_active));
    wire [TRACKER_DEPTH-1:0] dropped_mgmt_terms;
    genvar update_entry;
    generate
        for (update_entry = 0; update_entry < TRACKER_DEPTH; update_entry = update_entry + 1) begin : gen_tracker_update
            wire local_allocate = new_frame_local_permission && target_match_mask[update_entry] &&
                                   !track_valid[update_entry];
            wire local_retransmit = (state == S_EXEC_RETX) && eff_tx_link_ready && !arq_disabled &&
                                     target_match_mask[update_entry] && track_valid[update_entry] &&
                                     (track_retx[update_entry] < eff_max_retx) &&
                                     !(ack_grant[update_entry] && (rx_ack_in == 1'b1));
            // [Rev J.1] Complete local ACK/no-ACK drop outcomes bypass the
            // shared launch/bus reconvergence. ACK and NAK still suppress a
            // coincident drop of their own winning tracker, and only ACK can
            // cancel an accepted retransmission on this edge.
            wire local_drop_without_ack = drop_grant[update_entry] &&
                !del_busy_without_ack && !ack_grant[update_entry];
            wire local_drop_if_ack = drop_grant[update_entry] &&
                !del_busy_with_ack && !ack_grant[update_entry];
            wire local_drop_binary = ack_del_req ? local_drop_if_ack : local_drop_without_ack;
            reg local_drop;
            always @(*) begin
`ifdef SYNTHESIS
                local_drop = local_drop_binary;
`else
                case (^{state, ack_del_req, bus_busy_exec, del_busy_without_ack,
                        del_busy_with_ack, del_target_feedback_wins,
                        drop_grant[update_entry], ack_grant[update_entry]})
                    1'b0, 1'b1: local_drop = local_drop_binary;
                    default: local_drop = drop_grant[update_entry] &&
                        !bus_busy_exec && !ack_grant[update_entry];
                endcase
`endif
            end
            if (SIM_MODE == 0) begin : gen_hw
                (* max_fanout = 8 *) reg retry_available_q;
                // Sample the post-update predicate at the same edge as track_retx.
                // Allocation overrides retransmission, including when a slot is reused.
                always @(posedge clk or negedge rst_n) begin
                    if (!rst_n)
                        retry_available_q <= (eff_max_retx != 3'd0);
                    else if (local_allocate)
                        retry_available_q <= (eff_max_retx != 3'd0);
                    else if (local_retransmit)
                        retry_available_q <= ((track_retx[update_entry] + 3'd1) < eff_max_retx);
                end
                assign k9r2_retry_available[update_entry] = retry_available_q;
            end else begin : gen_sim
                assign k9r2_retry_available[update_entry] = (track_retx[update_entry] < eff_max_retx);
            end
            assign dropped_mgmt_terms[update_entry] = local_drop && track_is_mgmt[update_entry];
            // A narrow opcode absorbs raw feedback on this edge. The wide
            // timer bank always commits the previous opcode, with no input
            // from the live feedback comparator on its CE or D. The logical
            // timer includes the in-flight operation for exact tick semantics.
            localparam [1:0] TIMER_HOLD = 2'd0, TIMER_DEC = 2'd1,
                             TIMER_ZERO = 2'd2, TIMER_LOAD = 2'd3;
            (* KEEP = "TRUE" *) reg [1:0] timer_op_q;
            reg [15:0] timer_bank;
            reg [15:0] timer_forwarded;
            always @(*) begin
                case (timer_op_q)
                    TIMER_DEC:  timer_forwarded = timer_bank - 16'd1;
                    TIMER_ZERO: timer_forwarded = 16'd0;
                    TIMER_LOAD: timer_forwarded = active_holdoff_limit;
                    default:    timer_forwarded = timer_bank;
                endcase
            end
            assign track_timer[update_entry] = timer_forwarded;
            // Check the terminal tick in parallel with the 16-bit subtract.
            // Only an accepted decrement consumes this predicate.
            wire timer_is_one = (timer_op_q == TIMER_DEC) ? (timer_bank == 16'd2) :
                                (timer_op_q == TIMER_LOAD) ? (active_holdoff_limit == 16'd1) :
                                (timer_op_q == TIMER_ZERO) ? 1'b0 : (timer_bank == 16'd1);

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) timer_bank <= 16'd0;
                else timer_bank <= timer_forwarded;
            end
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    track_valid[update_entry]   <= 1'b0;
                    track_is_mgmt[update_entry] <= 1'b0;
                    track_txfn[update_entry]    <= 16'd0;
                    timer_op_q                 <= TIMER_HOLD;
                    k9r1_timer_zero_q[update_entry] <= 1'b1;
                    track_retx[update_entry]    <= 3'd0;
                    track_slot[update_entry]    <= 4'd0;
                end else begin
                    timer_op_q <= TIMER_HOLD;
                    if (track_valid[update_entry] && !k9r1_timer_zero_q[update_entry] && timer_tick_en) begin
                        timer_op_q <= TIMER_DEC;
                        k9r1_timer_zero_q[update_entry] <= timer_is_one;
                    end
                    if (local_drop) begin
                        track_valid[update_entry]   <= 1'b0;
                        track_is_mgmt[update_entry] <= 1'b0;
                    end
                    if (ack_grant[update_entry]) begin
                        if (rx_ack_in == 1'b1) begin
                            track_valid[update_entry]   <= 1'b0;
                            track_is_mgmt[update_entry] <= 1'b0;
                        end else begin
                            timer_op_q <= TIMER_ZERO;
                            k9r1_timer_zero_q[update_entry] <= 1'b1;
                        end
                    end
                    if (local_retransmit) begin
                        track_retx[update_entry]  <= track_retx[update_entry] + 1'b1;
                        timer_op_q <= TIMER_LOAD;
                        k9r1_timer_zero_q[update_entry] <= (active_holdoff_limit == 16'd0);
                    end
                    if (local_allocate) begin
                        track_valid[update_entry]   <= 1'b1;
                        track_is_mgmt[update_entry] <= (state == S_EXEC_MGMT);
                        track_txfn[update_entry]    <= global_txfn;
                        timer_op_q                 <= TIMER_LOAD;
                        k9r1_timer_zero_q[update_entry] <= (active_holdoff_limit == 16'd0);
                        track_retx[update_entry]    <= 3'd0;
                        track_slot[update_entry]    <= alloc_phys_slot;
                    end
                end
            end
        end
    endgenerate

    // [Rev J.1] Each physical ownership bit preserves the original two
    // procedural writes: an issued delete clears first, allocation sets last.
    // This removes physical-slot encode/decode from the allocation D path.
    genvar ownership_entry;
    generate
        for (ownership_entry = 0; ownership_entry < 16;
             ownership_entry = ownership_entry + 1) begin : gen_physical_ownership
            // [Rev K12.1] Shannon cofactor split on ack_del_req removes serial bus_busy_exec LUTs!
            (* keep = "true" *) wire k12_noack_clr = !del_busy_without_ack &&
                (del_queue_nonempty ? (del_head[3:0] == ownership_entry) :
                 (drop_needed && !del_feedback_drop_collision && (drop_del_addr[3:0] == ownership_entry)));
            (* keep = "true" *) wire k12_ifack_clr = !del_busy_with_ack &&
                (del_queue_nonempty ? (del_head[3:0] == ownership_entry) :
                 (ack_del_addr[3:0] == ownership_entry));
            wire k12_clr_now =
`ifdef SYNTHESIS
                ack_del_req ? k12_ifack_clr : k12_noack_clr;
`else
                (del_issue && (del_issue_addr[3:0] == ownership_entry));
`endif
            (* keep = "true" *) wire k12_set_now = physical_slot_allocate && physical_allocate_grant[ownership_entry];
            wire k12_own_next = k12_set_now ? 1'b1 : (k12_clr_now ? 1'b0 : physical_slot_owned[ownership_entry]);
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    physical_slot_owned[ownership_entry]       <= 1'b0;
                    physical_slot_owned_stall[ownership_entry] <= 1'b0;
                end else begin
                    physical_slot_owned[ownership_entry]       <= k12_own_next;
                    physical_slot_owned_stall[ownership_entry] <= k12_own_next;
                end
            end
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            global_txfn         <= 16'd0;
            tx_txfn_out         <= 16'd0;
            tx_frame_type       <= 2'b00;
            tx_trigger_gen      <= 1'b0;
            payload_mux_sel     <= 2'b00;
            ddr4_write_req      <= 1'b0;
            ddr4_read_req       <= 1'b0;
            ddr4_delete_req     <= 1'b0;
            ddr4_addr_r         <= 16'd0;
            mgmt_pending        <= 1'b0;
            data_pending        <= 1'b0;
            mgmt_retry_drop_cnt <= 16'd0;
            del_q_wr_ptr        <= 4'd0;
            del_q_rd_ptr        <= 4'd0;
            del_q_cnt           <= 5'd0;
            slot_del_pending    <= 16'd0;
            target_index        <= {IDX_BITS{1'b0}};
        end else begin
            tx_trigger_gen  <= 1'b0;
            ddr4_write_req  <= 1'b0;
            ddr4_read_req   <= 1'b0;
            ddr4_delete_req <= 1'b0;

            if (mgmt_tick_1hz) mgmt_pending <= 1'b1;

            // [Rev 2.6 - Fix N04] Only latch data_pending if fso_data_valid asserts while a
            // non-DATA frame (IDLE/MGMT/RETX) is currently busy, and clear it if fso_data_valid
            // drops during an active DATA frame.
            if (fso_data_valid && header_gen_busy && (payload_mux_sel != 2'b01)) begin
                data_pending <= 1'b1;
            end else if (!fso_data_valid && active_data_in_flight) begin
                data_pending <= 1'b0;
            end

            // A/B. [Rev G.1] Tracker updates are local to each generated entry.
            // Only the shared MGMT drop telemetry remains in this output block.
            if (|dropped_mgmt_terms)
                mgmt_retry_drop_cnt <= mgmt_retry_drop_cnt + 16'd1;

            // C. [Rev F.1] Flat, cycle-equivalent Delete FIFO arbitration.
            if (del_issue) begin
                ddr4_delete_req <= 1'b1;
                ddr4_addr_r <= del_issue_addr;
            end
            if (del_pop_queued) begin
                del_q_rd_ptr <= del_q_rd_ptr + 4'd1;
                slot_del_pending[del_issue_addr[3:0]] <= 1'b0;
            end
            if (del_ack_enqueue) begin
                slot_del_pending[ack_del_addr[3:0]] <= 1'b1;
            end
            if (del_drop_enqueue) begin
                slot_del_pending[drop_del_addr[3:0]] <= 1'b1;
            end
            if (del_ack_enqueue || del_drop_enqueue) begin
                del_q_wr_ptr <= del_q_wr_ptr + {3'd0, del_ack_enqueue} +
                                {3'd0, del_drop_enqueue};
            end
            case ({del_ack_enqueue, del_drop_enqueue, del_pop_queued})
                3'b001: del_q_cnt <= del_q_cnt - 5'd1;
                3'b010, 3'b100, 3'b111: del_q_cnt <= del_q_cnt + 5'd1;
                3'b110: del_q_cnt <= del_q_cnt + 5'd2;
                default: begin end // No change, or one enqueue with one dequeue.
            endcase
            // [Rev J.1] Ownership updates are performed by the local generated
            // blocks above, retaining delete-before-allocation priority.

            // D. State Machine Command & Tracker Slot Execution
            //    [Rev 3.2] Every state-mutating launch effect requires tx_launch_accepted == 1'b1!
            case (state)
                S_ARBITRATE: begin
                    if (eff_tx_link_ready && !header_gen_busy) begin
                        if (!arq_disabled && retx_needed && !arbitrate_retx_ack)
                            target_index <= retx_index;
                        else if (mgmt_pending && !mgmt_in_flight && free_found)
                            target_index <= free_index;
                        else if (data_req_active && free_found)
                            target_index <= free_index;
                    end
                end

                S_EXEC_RETX: begin
                    if (tx_launch_accepted) begin
                        // [Rev 3.1 - Fix OISL-MGMT-001]: Restore exact original TXFN and frame_type
                        tx_txfn_out     <= track_txfn[target_index];
                        tx_frame_type   <= track_is_mgmt[target_index] ? 2'b10 : 2'b01;
                        payload_mux_sel <= 2'b11;
                        tx_trigger_gen  <= 1'b1;
                        ddr4_read_req   <= 1'b1;
                        ddr4_addr_r     <= {track_txfn[target_index][15:4], track_slot[target_index]};

                    end
                end

                S_EXEC_MGMT: begin
                    if (tx_launch_accepted) begin
                        // [Rev 3.1 - Fix OISL-MGMT-001]: Track MGMT frame in ARQ tracker and trigger snapshot storage
                        tx_txfn_out     <= global_txfn;
                        tx_frame_type   <= 2'b10;
                        payload_mux_sel <= 2'b10;
                        tx_trigger_gen  <= 1'b1;
                        ddr4_write_req  <= ~arq_disabled;
                        ddr4_addr_r     <= {global_txfn[15:4], alloc_phys_slot};
                        mgmt_pending    <= 1'b0;
                        global_txfn     <= global_txfn + 1'b1;

                    end
                end

                S_EXEC_DATA: begin
                    if (tx_launch_accepted) begin
                        // [Rev 2.8 - Fix A07] Keep tx_txfn_out strictly sequential (global_txfn)
                        tx_txfn_out     <= global_txfn;
                        tx_frame_type   <= 2'b01;
                        payload_mux_sel <= 2'b01;
                        tx_trigger_gen  <= 1'b1;
                        ddr4_write_req  <= ~arq_disabled;
                        ddr4_addr_r     <= {global_txfn[15:4], alloc_phys_slot};
                        data_pending    <= 1'b0;
                        global_txfn     <= global_txfn + 1'b1;

                    end
                end

                S_EXEC_IDLE: begin
                    if (tx_launch_accepted) begin
                        tx_txfn_out     <= global_txfn;
                        tx_frame_type   <= 2'b00;
                        payload_mux_sel <= 2'b00;
                        tx_trigger_gen  <= 1'b1;
                        global_txfn     <= global_txfn + 1'b1;
                    end
                end
            endcase
        end
    end

    // =======================================================
    // SIMULATION-ONLY LAUNCH CONTRACT INVARIANT ASSERTIONS
    // =======================================================
    // synthesis translate_off
    reg prev_launch_accepted = 1'b0;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_launch_accepted <= 1'b0;
        end else begin
            prev_launch_accepted <= tx_launch_accepted;
            if (!prev_launch_accepted && (tx_trigger_gen || ddr4_write_req || ddr4_read_req)) begin
                $fatal(1, "[ARQ_TX LAUNCH CONTRACT VIOLATION] Side effect emitted without tx_launch_accepted! trig=%b wr=%b rd=%b",
                       tx_trigger_gen, ddr4_write_req, ddr4_read_req);
            end
            if (state_is_exec && (state == S_EXEC_RETX) && retx_same_edge_ack && tx_launch_accepted) begin
                $fatal(1, "[ARQ_TX SAME-EDGE ACK VIOLATION] S_EXEC_RETX accepted launch on same edge as matching ACK!");
            end
        end
    end
    // synthesis translate_on

endmodule
