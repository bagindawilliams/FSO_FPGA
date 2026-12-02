`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : demux_preamble_128
Description  : 128-bit Receiver Frame Synchronization & Preamble Demultiplexer.
               - Receives paced 128-bit words from CDC 3 (rx_gth_logic.v) at 
                 200.0 MHz (195 words = 3117 Bytes per frame).
               - Buffers incoming words in a synchronous queue (in_queue) up to 
                 a safe pre-fill threshold (1600 Bytes) so that all 259 LPC 
                 words (96-bit / 12 Bytes each = 3108 Bytes) are emitted in a 
                 100% contiguous, gap-free burst required by lpc_dec_top and 
                 descrambler.
               - Extracts the 72-bit (9-Byte) optical Preamble at the start of 
                 every 3117-Byte frame and outputs it on preamble_extracted 
                 with a 1-cycle preamble_valid pulse.

Module Function & Parameter Basis:
  - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder -> core_rx.
    * SIM_MODE != 0 (Standalone Simulation Mode): Hard-wires hunt_consume_bytes
      to 6'd0 and frame_sync_locked to 1'b1 so cycle behavior is 100% identical
      to Rev 2.1.
    * SIM_MODE == 0 (Hardware / Recovery Mode): Enables a parallel 16-byte-offset
      (0..15) 72-bit preamble scanner in ST_WAIT_FRAME integrated directly into
      the single combinational barrel-shifter equation (bytes_consumed_now,
      rem_bytes_after_op, q_pop, and shifted_after_consume) so prefix discard
      and queue append execute simultaneously without overwriting popped words,
      rejecting invalid 32-bit candidates and re-acquiring frame sync if a
      subsequent 3,117-byte boundary lacks a valid 72-bit preamble.

Revision History:
  - Rev K.4 (2026-11-16 KST) : [Candidate K.4 - Disjoint Local Consume Grants]
    1. Replaced the shared priority-qualified hunt precursor with disjoint
       per-offset grants. Hunt-ready requires an unlocked WAIT state, whereas
       sync-lost requires a locked WAIT state. Their mutual exclusion removes
       the redundant head-marker-dependent sync-lost veto from every hunt grant.
    2. Kept the twelve 32-bit fixed-window data partitions and the independent
       queue-pop selector. Offsets 0, 1, 9 and 12 retain their hold, resync,
       preamble and LPC meanings; all other offsets use the local hunt result.
    3. Preserved all sequential updates, declarations covered by the frozen
       contract, and the historical simulation X/Z fallback. No pipeline or
       interface cycle was added. Routed timing still requires Vivado review.
  - Rev K.3 (2026-11-16 KST) : [Candidate K.3 - Local Data and Pop Selection]
    1. Split four 96-bit destination partitions into twelve 32-bit partitions.
       Each candidate still shifts the complete 384/512-bit source window
       before projection; no byte is lost at a 32/96-bit partition boundary.
    2. Added a dedicated local one-hot control selector for queue pop. It
       selects the existing occupancy interval predicates directly, without
       waiting for encoded consume / six-bit subtraction / remainder compare.
    3. Kept all sequential statements, queue credits, ports, parameters and
       unpacked arrays unchanged. Simulation retains the historical equation
       for X/Z and forced out-of-domain consumption. No pipeline stage added.
       Physical fanout, LUT usage and timing remain subject to Vivado review.
  - Rev K.1 (2026-11-15 KST) : [Candidate K - Parallel Fixed-Offset Groups]
    1. Replaced the serial fine-consume / append / coarse / fine-shift chain
       with four four-offset groups and an offset-16 group in each 96-bit
       destination partition. Each group qualifies append and applies only
       constant full-window shifts before a balanced final group reduction.
    2. Kept all 384 buffer bits and 512 append bits until the constant shift
       is complete, then projected the destination slice. Local grouped marker
       prefixes preserve lowest-offset priority without a global encoded bus.
    3. Preserved every sequential statement, queue/marker/occupancy contract,
       SIM_MODE behavior and the existing four-state/out-of-domain fallback.
       No ports, parameters, localparams or unpacked-array declarations changed.
       Physical mapping, area and timing require the integrated Vivado K run.
  - Rev J.1 (2026-11-15 KST) : [Candidate J - Local Coarse/Fine Window Selection]
    1. Factored each local seventeen-way fixed-offset datapath into five
       full-width coarse windows and a four-way fine byte selection. Local
       lowest-match grants remain the source of both selectors; no global
       encoded consume bus or shared q_pop drives the synthesized wide update.
    2. Qualified append data per coarse candidate before the final fine shift.
       Retained all 512 append bits through both shifts and all 384 source
       buffer bits, preserving bytes that cross 96-bit destination partitions.
    3. Preserved queue state, marker priority, legal consume values, the prior
       four-state/out-of-domain simulation equations and every interface cycle.
       No ports, parameters, array capacity or sequential state changed.
       Validation: local differential simulation; mapped area/timing pending.
  - Rev I.1 (2026-11-15 KST) : [Candidate I - Partitioned Fixed-Offset Selection]
    1. Replaced the encoded hunter-to-wide-barrel-shifter feedback with four
       96-bit destination partitions. Each partition selects fixed full-window
       shifts using its own lowest-match one-hot decode and append qualification.
    2. Preserved cross-partition source windows and the complete 512-bit append
       intermediate. No sequential state, latency, queue credit or capacity was
       added; queue accounting and every existing state/output cycle are intact.
    3. Retained the prior combinational views for audit and four-state simulation.
       The synthesized datapath uses only the partitioned binary-equivalent
       equation. KEEP marks local decode boundaries; physical duplication,
       timing and resource cost remain subject to integrated Vivado validation.
  - Rev H.1 (2026-11-15 KST) : [Candidate H - Speculative Local Append Control]
    1. Precomputed queue-pop eligibility for constant consume amounts from the
       registered occupancy, before the preamble hunter selects its byte offset.
    2. Masked three possible queue-append groups independently before the final
       0/8/16-byte group selection. The normal 384-bit shifter update no longer
       waits for the shared q_pop subtraction/comparison and its broad fanout.
    3. Retained the Candidate G head snapshots, queue credits, RAM depth, marker
       constants, all state/output cycles and unsigned byte-count arithmetic.
       No state or payload capacity was added. Physical timing and resource
       changes require validation in the integrated Vivado implementation.
  - Rev G.1 (2026-11-15 KST) : [Candidate G - Speculative Registered Queue Heads]
    1. Registered the current and next queue RAM reads in parallel, with explicit
       write-through forwarding. A registered pop selector chooses the correct
       snapshot after the same edge that advances the original read pointer.
    2. Added a redundant next-read pointer so neither RAM read address depends
       on the current hunter/pop decision. The queue-address/RAM path now ends
       at a head snapshot register instead of continuing into the byte shifter.
    3. Preserved the 512-word queue, occupancy accounting, both marker constants,
       all ports/parameters and every existing state/output update cycle. The
       266 added state bits duplicate queue data/address selection; they do not
       add queue credits or payload capacity. Two read ports may increase
       physical LUTRAM usage. Routed timing and resources require Vivado review.
  - Rev F.1 (2026-11-14 KST) : [Candidate F - Local Preamble Match Decomposition]
    1. Decomposed each 72-bit marker comparison into twelve retained 6-bit
       comparison terms followed by a reduction. This gives synthesis explicit
       local boundaries on the preamble-to-shifter feedback path.
    2. Reused offset-zero qualification for the aligned-head check. The lowest
       matching offset, queue/shifter equations and every sequential update are
       unchanged. No register, payload capacity or interface cycle was added.
    3. Preserved both marker constants and all ports and parameter declarations.
       The local KEEP attributes preserve comparison terms, not physical
       placement. Routed timing and utilization require Vivado validation.
  - Rev D.1 (2026-11-14 KST) : [Candidate D - Cycle-Preserving Hunter Timing Refactor]
    1. Replaced the procedural sixteen-offset priority dependency with an
       explicit balanced priority tree that retains the lowest matching offset.
    2. Pre-aligned the queue word before byte consumption in a 512-bit
       combinational window. This removes the hunter-dependent subtraction
       from the queue-word alignment shifter without adding a pipeline cycle.
    3. Preserved all ports, parameters, preamble constants, queue capacity,
       complete-frame reservation, output burst length and inter-frame gap.
       Physical timing improvement remains subject to a new routed build.
  - Rev 1.0 (Initial) : 128-bit to 72-bit Preamble + 96-bit LPC demultiplexer.
  - Rev 1.1 (2026-10-22 05:25 KST) : Updated timescale to 1ns/1ps, added 
    ST_WAIT_FRAME pre-buffering (total_avail_bytes >= 1600) to guarantee 
    259-cycle contiguous lpc_valid_out bursts, and added 4-frame continuous 
    simulation unpackers (demux_frame_id 1..4, lpc_byte_cnt 1..3108).
  - Rev 2.0 (2026-10-27 04:19 KST) : [Target B1.1 - ETRI Audit Item 1, SDA OISL Page 23, Table 2-8]
    Added official SDA OISL 72-bit Preamble constant STD_PREAMBLE_OISL = 
    72'h77_AD_5B_58_43_64_1E_2E_26 verification alongside legacy marker 
    72'h55_55_55_55_55_55_55_55_D5 so both updated full-loopback and standalone 
    testbenches lock cleanly on Byte 1..9 of every 3117-Byte frame.
  - Rev 2.1 (2026-11-05 15:30 KST) : [Audit Fix OISL-DEMUX-001 - Full 3,117-Byte Frame Pre-Buffer]
    1. Updated ST_WAIT_FRAME threshold from 'total_avail_bytes >= 15'd1600' to
       'total_avail_bytes >= 15'd3117' so an entire 3,117-byte frame (9B Preamble
       + 3,108B LPC payload) is queued before starting each 259-cycle 'lpc_valid_out'
       burst, preventing mid-burst underflow even if upstream valid pauses.
    2. Guarded simulation THREAD C with 'while (lpc_rd_ptr >= lpc_wr_ptr)' so
       frame-boundary byte unpacking never reads ahead of 'lpc_wr_ptr'.
  - Rev 2.2 (2026-11-11 KST) : [Batch 2 Tahap 2A - Unified Shifter 16-Offset Preamble Hunt & False-Candidate Recovery]
    1. Added parameter 'SIM_MODE' (default 1 preserves exact Rev 2.1 behavior)
       and used existing 'rst_n' from 'core_rx' for transient flush with zero
       unconnected reset ports.
    2. Unified 16-offset (0..15) 72-bit preamble hunting ('hunt_consume_bytes')
       directly into 'bytes_consumed_now', 'rem_bytes_after_op', 'q_pop', and
       'shifted_after_consume' so simultaneous byte discard and queue pop never
       collide, while verifying 'head_is_valid_preamble' at every frame start to
       reject invalid 32-bit candidates and self-heal on lost alignment.
    3. Made Section 2 simulation unpacker reset-safe across mid-run flushes.
===========================================================================
*/

module demux_preamble_128 #(
    parameter integer SIM_MODE = 1
)(
    input  wire         clk,
    input  wire         rst_n,

    // Upstream Interface from CDC 3 (rx_gth_logic @ 200 MHz)
    input  wire [127:0] cdc_data_in,
    input  wire         cdc_valid_in,

    // Extracted 72-bit Preamble Output to preamble_sda_decoder
    output reg  [71:0]  preamble_extracted,
    output reg          preamble_valid,

    // Extracted 96-bit LPC Codeword Stream Output to lpc_dec_top (259 cycles/frame)
    output reg  [95:0]  lpc_data_out,
    output reg          lpc_valid_out
);

    // [Rev 2.0 - 2026-10-27 04:19 KST] SDA OISL v2.1.2 Table 2-8 Standard Preamble & Legacy Sim Marker
    localparam [71:0] STD_PREAMBLE_OISL   = 72'h77_AD_5B_58_43_64_1E_2E_26;
    localparam [71:0] LEGACY_SIM_PREAMBLE = 72'h55_55_55_55_55_55_55_55_D5;

    // =======================================================
    // 1. INGRESS 128-BIT SYNCHRONOUS QUEUE (512 x 128-bit)
    // =======================================================
    (* ram_style = "distributed" *) reg [127:0] in_queue [0:511];
    reg  [8:0]  q_wr_ptr;
    reg  [8:0]  q_rd_ptr;
    reg  [9:0]  q_word_cnt;

    // [Rev G.1] Speculate both possible post-edge queue heads. These are copies
    // of counted RAM entries, not additional FIFO slots. q_rd_next_ptr always
    // equals q_rd_ptr + 1 modulo 512 after reset. Neither read address depends
    // on the current q_pop, so the late hunter decision cannot precede RAM
    // access. The delayed selector aligns the snapshots with the updated head.
    reg  [8:0]   q_rd_next_ptr;
    reg  [127:0] q_head_keep_reg;
    reg  [127:0] q_head_advance_reg;
    reg          q_head_advanced_reg;

    // 384-bit MSB-aligned Byte Barrel Shifter ([Rev K12.1] max_fanout=16 closes -0.033 ns on clk_out2)
    reg  [383:0] shift_buf; // [Rev K14.1] Unconstrained FF placement preserves X3Y2 clock root
    reg  [5:0]   buf_bytes;

    // FSM States
    localparam ST_WAIT_FRAME = 2'd0;
    localparam ST_PREAMBLE   = 2'd1;
    localparam ST_LPC_BURST  = 2'd2;
    localparam ST_INTER_GAP  = 2'd3;

    reg  [1:0]  state;
    reg  [8:0]  lpc_word_idx; // 0..258 (259 LPC words = 3108 Bytes)
    reg  [4:0]  gap_cnt;
    reg         frame_sync_locked;

    wire [14:0] total_avail_bytes = ({5'd0, q_word_cnt} << 4) + {9'd0, buf_bytes};

    // =======================================================
    // [Rev 2.2] PARALLEL 16-OFFSET 72-BIT PREAMBLE HUNTER (SIM_MODE == 0)
    // Integrated into a single unified shifter & queue-pop equation
    // =======================================================
    // [Rev D.1] Compare all offsets independently, then select the first hit
    // using a balanced 16 -> 8 -> 4 -> 2 -> 1 priority tree. Each node selects
    // its lower-offset child when both children match, preserving Rev 2.2.
    wire [15:0] hunt_match_vector;
    // [Rev H.1] Declare the comparison vector before its aligned-head alias.
    // The offset-zero comparison and its functional meaning are unchanged.
    wire        head_is_valid_preamble = hunt_match_vector[0];
    wire [7:0]  hunt_pair_found;
    wire [7:0]  hunt_pair_offset;
    wire [3:0]  hunt_quad_found;
    wire [1:0]  hunt_quad_offset [0:3];
    wire [1:0]  hunt_half_found;
    wire [2:0]  hunt_half_offset [0:1];
    wire        hunt_match_found;
    wire [3:0]  hunt_match_offset;
    genvar h_offset;
    genvar h_chunk;
    genvar h_pair;
    genvar h_quad;
    genvar h_half;

    generate
        for (h_offset = 0; h_offset < 16; h_offset = h_offset + 1) begin : gen_hunt_compare
            // [Rev F.1] Keep only these small Boolean comparison boundaries.
            // A six-bit equality fits one LUT6; the twelve-term reductions are
            // independent of the selected offset. Do not protect registers or
            // constrain placement/routing. The tool must verify physical gains.
            (* keep = "true" *) wire [11:0] standard_chunk_match;
            (* keep = "true" *) wire [11:0] legacy_chunk_match;
            for (h_chunk = 0; h_chunk < 12; h_chunk = h_chunk + 1) begin : gen_match_chunk
                assign standard_chunk_match[h_chunk] =
                    (shift_buf[383 - (h_offset * 8) - (h_chunk * 6) -: 6] ==
                     STD_PREAMBLE_OISL[71 - (h_chunk * 6) -: 6]);
                assign legacy_chunk_match[h_chunk] =
                    (shift_buf[383 - (h_offset * 8) - (h_chunk * 6) -: 6] ==
                     LEGACY_SIM_PREAMBLE[71 - (h_chunk * 6) -: 6]);
            end
            (* keep = "true" *) wire std_hi = &standard_chunk_match[11:6];
            (* keep = "true" *) wire std_lo = &standard_chunk_match[5:0];
            (* keep = "true" *) wire leg_hi = &legacy_chunk_match[11:6];
            (* keep = "true" *) wire leg_lo = &legacy_chunk_match[5:0];
            (* keep = "true" *) wire offset_hit = (std_hi && std_lo) || (leg_hi && leg_lo);
            assign hunt_match_vector[h_offset] = offset_hit;
        end
        for (h_pair = 0; h_pair < 8; h_pair = h_pair + 1) begin : gen_hunt_pair
            assign hunt_pair_found[h_pair] = |hunt_match_vector[2*h_pair +: 2];
            assign hunt_pair_offset[h_pair] =
                !hunt_match_vector[2*h_pair] && hunt_match_vector[2*h_pair+1];
        end
        for (h_quad = 0; h_quad < 4; h_quad = h_quad + 1) begin : gen_hunt_quad
            assign hunt_quad_found[h_quad] = |hunt_pair_found[2*h_quad +: 2];
            assign hunt_quad_offset[h_quad] = hunt_pair_found[2*h_quad] ?
                {1'b0, hunt_pair_offset[2*h_quad]} :
                {hunt_pair_found[2*h_quad+1], hunt_pair_offset[2*h_quad+1]};
        end
        for (h_half = 0; h_half < 2; h_half = h_half + 1) begin : gen_hunt_half
            assign hunt_half_found[h_half] = |hunt_quad_found[2*h_half +: 2];
            assign hunt_half_offset[h_half] = hunt_quad_found[2*h_half] ?
                {1'b0, hunt_quad_offset[2*h_half]} :
                {hunt_quad_found[2*h_half+1], hunt_quad_offset[2*h_half+1]};
        end
    endgenerate
    assign hunt_match_found = |hunt_half_found;
    assign hunt_match_offset = hunt_half_found[0] ? {1'b0, hunt_half_offset[0]} :
                               {hunt_half_found[1], hunt_half_offset[1]};

    wire [5:0]  hunt_consume_bytes;
    wire        hunt_locks_now;
    wire        sync_lost_now;
    wire        can_enter_preamble;

    generate
        if (SIM_MODE != 0) begin : gen_sim_no_hunt
            assign hunt_consume_bytes = 6'd0;
            assign hunt_locks_now     = 1'b0;
            assign sync_lost_now      = 1'b0;
            assign can_enter_preamble = (total_avail_bytes >= 15'd3117) && (buf_bytes >= 6'd9);
        end else begin : gen_hw_unified_hunt
            wire hunt_window_ready = (state == ST_WAIT_FRAME) && (!frame_sync_locked) && (buf_bytes >= 6'd24);
            wire verify_head_ready = (state == ST_WAIT_FRAME) && frame_sync_locked    && (buf_bytes >= 6'd9);

            assign sync_lost_now      = verify_head_ready && (!head_is_valid_preamble);
            assign hunt_locks_now     = hunt_window_ready && hunt_match_found;
            assign hunt_consume_bytes = sync_lost_now     ? 6'd1 :
                                        hunt_window_ready ? (hunt_match_found ? {2'b00, hunt_match_offset} : 6'd16) :
                                        6'd0;
            assign can_enter_preamble = (total_avail_bytes >= 15'd3117) && (buf_bytes >= 6'd9) &&
                                        head_is_valid_preamble &&
                                        (frame_sync_locked || (hunt_locks_now && (hunt_match_offset == 4'd0)));
        end
    endgenerate

    // Pop from queue whenever barrel shifter has room for a 16-Byte (128-bit) word
    wire [5:0]   bytes_consumed_now    = (state == ST_PREAMBLE)  ? 6'd9  :
                                         (state == ST_LPC_BURST) ? 6'd12 :
                                         hunt_consume_bytes;
    wire [5:0]   rem_bytes_after_op    = buf_bytes - bytes_consumed_now;
    // [Rev K.3] Keep the scalar equation as the simulation reference only.
    // The binary control path selects an already-computed occupancy interval.
    wire         q_pop_reference       = (q_word_cnt > 10'd0) && (rem_bytes_after_op <= 6'd32);
    wire         q_pop_binary;
    wire         q_pop;
`ifdef SYNTHESIS
    assign q_pop = q_pop_binary;
`else
    assign q_pop =
        (((^{state, frame_sync_locked, buf_bytes, hunt_match_vector, q_word_cnt,
             bytes_consumed_now}) === 1'bx) || (bytes_consumed_now > 6'd16)) ?
            q_pop_reference : q_pop_binary;
`endif
    wire [127:0] q_head_word           = q_head_advanced_reg ?
                                        q_head_advance_reg : q_head_keep_reg;

    // [Rev D.1] Align the queued word using the registered byte occupancy,
    // independently of the current preamble result. The extra 128 bits retain
    // bytes appended after a full 48-byte buffer until consumption frees space.
    // For a permitted pop, the following identity holds without truncation:
    //   append_at(buf_bytes - consumed) ==
    //       (append_at(buf_bytes) << (8 * consumed))[511:128].
    // Only the combinational calculation changes; q_pop and every state update
    // below retain their original cycle and transaction semantics.
    wire [8:0]   consume_shift_bits = {bytes_consumed_now, 3'b000};
    wire [8:0]   append_shift_bits  = {buf_bytes, 3'b000};
    wire [511:0] append_before_consume =
        {q_head_word, 384'd0} >> append_shift_bits;
    wire [511:0] append_after_consume =
        append_before_consume << consume_shift_bits;
    wire [383:0] shifted_after_consume = shift_buf << consume_shift_bits;
    wire [383:0] next_word_aligned = append_after_consume[511:128];

    // [Rev H.1] The legal consume set is 0..16 bytes. For a fixed consume c
    // below 32, the original six-bit remainder test is exactly:
    //   ((buf_bytes - c) mod 64) <= 32
    //       iff c <= buf_bytes <= c + 32.
    // Compute each constant interval from registered occupancy in parallel.
    // This is control speculation only; RAM reads and queue capacity are the
    // same as Candidate G. The 17..23 entries complete the last eight-way
    // group and do not introduce additional legal hunter consumption values.
    (* keep = "true" *) wire [23:0] append_pop_by_consume;
    genvar a_consume;
    generate
        for (a_consume = 0; a_consume < 24; a_consume = a_consume + 1) begin : gen_append_pop
            assign append_pop_by_consume[a_consume] =
                (q_word_cnt > 10'd0) && (buf_bytes >= a_consume) &&
                (buf_bytes <= (a_consume + 32));
        end
    endgenerate

    // [Rev H.1] Share the early append alignment and the low three consume
    // bits, then prepare the 0/8/16-byte groups separately. The late group
    // selector chooses already-qualified data. q_pop remains the original
    // scalar reference view for simulation; it no longer controls the normal
    // wide shifter data mux. These are combinational views, not stored copies.
    wire [511:0] append_after_low_consume =
        append_before_consume << {bytes_consumed_now[2:0], 3'b000};
    wire append_pop_group0 = append_pop_by_consume[bytes_consumed_now[2:0]];
    wire append_pop_group8 = append_pop_by_consume[{1'b1, bytes_consumed_now[2:0]}];
    wire append_pop_group16 = append_pop_by_consume[{2'b10, bytes_consumed_now[2:0]}];
    reg [383:0] append_selected_local;
    always @* begin
        append_selected_local = 384'd0;
        case (bytes_consumed_now[5:3])
            3'd0: if (append_pop_group0)
                append_selected_local = append_after_low_consume[511:128];
            3'd1: if (append_pop_group8)
                append_selected_local = append_after_low_consume[447:64];
            3'd2: if (append_pop_group16)
                append_selected_local = append_after_low_consume[383:0];
            default: begin
                // Preserve the original equation for out-of-domain forcing
                // and four-state simulation. No legal FSM branch consumes
                // more than 16 bytes; this is not a new operating mode.
                if (q_pop) append_selected_local = next_word_aligned;
            end
        endcase
    end

    // [Rev K.1] Each partition completes constant offset/append alternatives
    // in parallel. The last selection combines five completed groups; no
    // encoded fine-consume bus or variable shifter follows that selection.
    // Constant full-window shifts are formed before the 32-bit projection so
    // data crossing either a partition or the 384/512-bit boundary is retained.
    wire [383:0] partitioned_binary_next;
    genvar d_slice, d_consume, d_coarse, d_reduce, d_fine;
    generate
        for (d_slice = 0; d_slice < 13; d_slice = d_slice + 1) begin : gen_local_shift
            wire [15:0] first_hunt_match;
            // 2026-11-21: localize grant loads on each 32-bit projection.
            // q_pop and the selected shift still use the same consume event.
            (* keep = "true", max_fanout = 16 *) wire [16:0] consume_grant;
            wire [3:0] hunt_group_any;

            for (d_coarse = 0; d_coarse < 4; d_coarse = d_coarse + 1) begin : gen_hunt_group
                assign hunt_group_any[d_coarse] =
                    |hunt_match_vector[4*d_coarse +: 4];
            end

            for (d_consume = 0; d_consume < 17; d_consume = d_consume + 1) begin : gen_fixed_consume
                if (d_consume < 16) begin : gen_marker_offset
                    wire earlier_group;
                    wire earlier_local;
                    if ((d_consume / 4) == 0) begin : gen_first_group
                        assign earlier_group = 1'b0;
                    end else begin : gen_later_group
                        assign earlier_group = |hunt_group_any[(d_consume/4)-1:0];
                    end
                    if ((d_consume % 4) == 0) begin : gen_first_local
                        assign earlier_local = 1'b0;
                    end else begin : gen_later_local
                        assign earlier_local =
                            |hunt_match_vector[d_consume-1:4*(d_consume/4)];
                    end
                    assign first_hunt_match[d_consume] =
                        hunt_match_vector[d_consume] && !earlier_group && !earlier_local;
                end

                if (SIM_MODE != 0) begin : gen_sim_consume
                    assign consume_grant[d_consume] =
                        (state == ST_PREAMBLE) ? (d_consume == 9) :
                        (state == ST_LPC_BURST) ? (d_consume == 12) :
                        (d_consume == 0);
                end else begin : gen_hw_consume
                    wire local_hunt_ready = (state == ST_WAIT_FRAME) &&
                        !frame_sync_locked && (buf_bytes >= 6'd24);
                    wire local_sync_lost = (state == ST_WAIT_FRAME) &&
                        frame_sync_locked && (buf_bytes >= 6'd9) &&
                        !hunt_match_vector[0];
                    wire selected_hunt;
                    if (d_consume < 16) begin : gen_match_grant
                        assign selected_hunt = first_hunt_match[d_consume];
                    end else begin : gen_no_match_grant
                        assign selected_hunt = !(|hunt_group_any);
                    end
                    // [Rev K.4] These FSM/lock branches are mutually exclusive
                    // for binary controls. In particular, hunt-ready implies
                    // !frame_sync_locked, so sync-lost cannot veto a hunt. Do
                    // not send that late head-marker veto through every local
                    // consume grant. Four-state controls still take the exact
                    // historical equation at partitioned_shift_next / q_pop.
                    if (d_consume == 0) begin : gen_hold_grant
                        assign consume_grant[d_consume] =
                            (state == ST_INTER_GAP) ||
                            ((state == ST_WAIT_FRAME) &&
                             (frame_sync_locked ?
                                ((buf_bytes < 6'd9) || hunt_match_vector[0]) :
                                ((buf_bytes < 6'd24) || selected_hunt)));
                    end else if (d_consume == 1) begin : gen_resync_grant
                        assign consume_grant[d_consume] = local_sync_lost ||
                            (local_hunt_ready && selected_hunt);
                    end else if (d_consume == 9) begin : gen_preamble_grant
                        assign consume_grant[d_consume] = (state == ST_PREAMBLE) ||
                            (local_hunt_ready && selected_hunt);
                    end else if (d_consume == 12) begin : gen_lpc_grant
                        assign consume_grant[d_consume] = (state == ST_LPC_BURST) ||
                            (local_hunt_ready && selected_hunt);
                    end else begin : gen_hunt_only_grant
                        assign consume_grant[d_consume] =
                            local_hunt_ready && selected_hunt;
                    end
                end
            end

            // [Rev K.3] The thirteenth selector is control-only. Its grant
            // does not drive a wide data slice; synthesis must verify locality.
            if (d_slice < 12) begin : gen_data_partition
                for (d_coarse = 0; d_coarse < 5; d_coarse = d_coarse + 1) begin : gen_offset_group
                    wire [31:0] group_data;
                    if (d_coarse < 4) begin : gen_regular_group
                        for (d_fine = 0; d_fine < 4; d_fine = d_fine + 1) begin : gen_local_offset
                            wire [383:0] fixed_shift =
                                shift_buf << (8 * (4*d_coarse + d_fine));
                            wire [511:0] fixed_append =
                                append_before_consume << (8 * (4*d_coarse + d_fine));
                            wire [511:0] fixed_window = {fixed_shift, 128'd0} |
                                (append_pop_by_consume[4*d_coarse+d_fine] ?
                                    fixed_append : 512'd0);
                            wire [31:0] granted_data =
                                fixed_window[128+d_slice*32 +: 32] &
                                {32{consume_grant[4*d_coarse+d_fine]}};
                        end
                        assign group_data =
                            (gen_local_offset[0].granted_data | gen_local_offset[1].granted_data) |
                            (gen_local_offset[2].granted_data | gen_local_offset[3].granted_data);
                    end else begin : gen_offset16
                        wire [383:0] fixed_shift = shift_buf << 128;
                        wire [511:0] fixed_append = append_before_consume << 128;
                        wire [511:0] fixed_window = {fixed_shift, 128'd0} |
                            (append_pop_by_consume[16] ? fixed_append : 512'd0);
                        assign group_data = fixed_window[128+d_slice*32 +: 32] &
                            {32{consume_grant[16]}};
                    end
                end

                // [Rev K.1] Balanced eight-leaf tree with five used leaves. Only
                // completed 32-bit group results reach this final selection.
                for (d_reduce = 0; d_reduce < 15; d_reduce = d_reduce + 1) begin : gen_selection_node
                    wire [31:0] selected_data;
                    if (d_reduce < 7) begin : gen_branch
                        assign selected_data =
                            gen_selection_node[2*d_reduce+1].selected_data |
                            gen_selection_node[2*d_reduce+2].selected_data;
                    end else if (d_reduce < 12) begin : gen_used_leaf
                        assign selected_data = gen_offset_group[d_reduce-7].group_data;
                    end else begin : gen_zero_leaf
                        assign selected_data = 32'd0;
                    end
                end
                assign partitioned_binary_next[d_slice*32 +: 32] =
                    gen_selection_node[0].selected_data;
            end else begin : gen_queue_control
                assign q_pop_binary = |(consume_grant & append_pop_by_consume[16:0]);
            end
        end
    endgenerate

    wire [383:0] partitioned_shift_next;
`ifdef SYNTHESIS
    assign partitioned_shift_next = partitioned_binary_next;
`else
    // [Rev I.1] The procedural append qualification in the historical model
    // has intentional four-state semantics. Preserve those semantics when an
    // unknown control, or an unreachable consume value above 16, is injected
    // in simulation. All reachable binary states use the synthesized equation.
    assign partitioned_shift_next =
        (((^{state, frame_sync_locked, buf_bytes, hunt_match_vector, q_word_cnt,
             bytes_consumed_now}) === 1'bx) || (bytes_consumed_now > 6'd16)) ?
            (shifted_after_consume | append_selected_local) : partitioned_binary_next;
`endif

    // Purely Synchronous Queue RAM Write
    always @(posedge clk) begin
        if (cdc_valid_in) begin
            in_queue[q_wr_ptr] <= cdc_data_in;
        end
    end

    // [Rev G.1] The original asynchronous read observes a write immediately
    // after its clock edge. Forward that same write into each matching snapshot
    // to preserve empty-to-first-word, simultaneous pop/write and pointer-wrap
    // behavior. Payload snapshots need no reset: q_word_cnt=0 prevents their
    // consumption until an edge has populated the selected head. RAM writes
    // during reset retain their original behavior and are also forwarded.
    always @(posedge clk) begin
        q_head_keep_reg <= in_queue[q_rd_ptr];
        q_head_advance_reg <= in_queue[q_rd_next_ptr];
        // Match the RAM write's procedural-if qualification, including its
        // simulation behavior when cdc_valid_in is not a known logic one.
        if (cdc_valid_in) begin
            if (q_wr_ptr == q_rd_ptr)
                q_head_keep_reg <= cdc_data_in;
            if (q_wr_ptr == q_rd_next_ptr)
                q_head_advance_reg <= cdc_data_in;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q_wr_ptr           <= 9'd0;
            q_rd_ptr           <= 9'd0;
            q_word_cnt         <= 10'd0;
            q_rd_next_ptr      <= 9'd1;
            q_head_advanced_reg <= 1'b0;
            shift_buf          <= 384'd0;
            buf_bytes          <= 6'd0;
            state              <= ST_WAIT_FRAME;
            lpc_word_idx       <= 9'd0;
            gap_cnt            <= 5'd0;
            frame_sync_locked  <= (SIM_MODE != 0) ? 1'b1 : 1'b0;
            preamble_extracted <= 72'd0;
            preamble_valid     <= 1'b0;
            lpc_data_out       <= 96'd0;
            lpc_valid_out      <= 1'b0;
        end else begin
            preamble_valid <= 1'b0;
            lpc_valid_out  <= 1'b0;

            // 1. Queue Write & Read Pointer Management
            // [Rev G.1] This selector records the same edge decision used by
            // q_rd_ptr. The independent next pointer avoids a RAM-address carry
            // chain on the existing queue-head-to-shifter path.
            if (q_pop)
                q_head_advanced_reg <= 1'b1;
            else
                q_head_advanced_reg <= 1'b0;
            if (cdc_valid_in) begin
                q_wr_ptr <= q_wr_ptr + 9'd1;
            end
            if (q_pop) begin
                q_rd_ptr <= q_rd_ptr + 9'd1;
                q_rd_next_ptr <= q_rd_next_ptr + 9'd1;
            end
            case ({cdc_valid_in, q_pop})
                2'b10:   q_word_cnt <= q_word_cnt + 10'd1;
                2'b01:   q_word_cnt <= q_word_cnt - 10'd1;
                default: q_word_cnt <= q_word_cnt;
            endcase

            // 2. Unified Single-Assignment Barrel Shifter Update
            // [Rev K.3] Each 32-bit partition performs local fixed-offset selection.
            // Queue decisions use equivalent interval selection on the same edge.
            shift_buf <= partitioned_shift_next;
            if (q_pop) begin
                buf_bytes <= rem_bytes_after_op + 6'd16;
            end else begin
                buf_bytes <= rem_bytes_after_op;
            end

            // 3. Frame Sync Lock Tracking (SIM_MODE == 0)
            if (SIM_MODE != 0) begin
                frame_sync_locked <= 1'b1;
            end else if (sync_lost_now) begin
                frame_sync_locked <= 1'b0;
            end else if (hunt_locks_now) begin
                frame_sync_locked <= 1'b1;
            end

            // 4. Frame Synchronization & Contiguous 259-Cycle LPC Burst FSM
            case (state)
                ST_WAIT_FRAME: begin
                    lpc_word_idx <= 9'd0;
                    gap_cnt      <= 5'd0;
                    // [Rev 2.1 & Rev 2.2] Reserve a complete aligned 3,117-byte frame
                    // so an upstream pause cannot starve the fixed 259-word LPC burst.
                    if (can_enter_preamble) begin
                        state <= ST_PREAMBLE;
                    end
                end

                ST_PREAMBLE: begin
                    // Extract 9-Byte (72-bit) Preamble at MSB [383:312]
                    preamble_extracted <= shift_buf[383:312];
                    preamble_valid     <= 1'b1;
                    lpc_word_idx       <= 9'd0;
                    state              <= ST_LPC_BURST;
                end

                ST_LPC_BURST: begin
                    // Emit 259 consecutive 96-bit (12-Byte) LPC words (3108 Bytes)
                    lpc_data_out  <= shift_buf[383:288];
                    lpc_valid_out <= 1'b1;

                    if (lpc_word_idx == 9'd258) begin
                        lpc_word_idx <= 9'd0;
                        gap_cnt      <= 5'd0;
                        state        <= ST_INTER_GAP;
                    end else begin
                        lpc_word_idx <= lpc_word_idx + 9'd1;
                    end
                end

                ST_INTER_GAP: begin
                    if (gap_cnt < 5'd15) begin
                        gap_cnt <= gap_cnt + 5'd1;
                    end else begin
                        gap_cnt <= 5'd0;
                        state   <= ST_WAIT_FRAME;
                    end
                end

                default: state <= ST_WAIT_FRAME;
            endcase
        end
    end

    // =======================================================
    // 2. SIMULATION TRACKERS & INVARIANT ASSERTIONS (For tb_demux_preamble_128.v)
    // =======================================================
    // synthesis translate_off
    wire preamble_is_sda_oisl = preamble_valid &&
                                ((preamble_extracted == STD_PREAMBLE_OISL) ||
                                 (preamble_extracted == LEGACY_SIM_PREAMBLE));

    always @(posedge clk) begin
        if (rst_n === 1'b1) begin
            if (buf_bytes > 6'd48) begin
                $fatal(1, "[DEMUX_PREAMBLE_128 SHIFTER OVERFLOW] buf_bytes=%0d exceeds 48-byte barrel shifter!", buf_bytes);
            end
            if ((SIM_MODE == 0) && (preamble_valid === 1'b1) && !preamble_is_sda_oisl) begin
                $fatal(1, "[DEMUX_PREAMBLE_128 ALIGNMENT VIOLATION] Emitted invalid 72-bit preamble 0x%018x in SIM_MODE=0!",
                       preamble_extracted);
            end
        end
    end

    reg [8:0]  out_lpc_word_cnt; // 1..259 per frame
    reg [11:0] out_lpc_byte_cnt; // 12..3108 per frame
    reg [7:0]  lpc_sim_q [0:16383];
    integer    lpc_wr_ptr;
    integer    lpc_rd_ptr;
    reg        lpc_unpack_active;

    reg [7:0]  lpc_byte_stream;
    reg [11:0] lpc_byte_idx;     // 1..3108 per frame
    reg [31:0] demux_frame_id;   // 1, 2, 3, 4
    reg [15:0] lpc_total_bytes;  // 1..12432 (4 x 3108 Bytes)

    initial begin
        out_lpc_word_cnt  = 9'd0;
        out_lpc_byte_cnt  = 12'd0;
        lpc_wr_ptr        = 0;
        lpc_rd_ptr        = 0;
        lpc_unpack_active = 1'b0;
        lpc_byte_stream   = 8'd0;
        lpc_byte_idx      = 12'd0;
        demux_frame_id    = 32'd0;
        lpc_total_bytes   = 16'd0;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_lpc_word_cnt <= 9'd0;
            out_lpc_byte_cnt <= 12'd0;
        end else if (lpc_valid_out) begin
            if (out_lpc_word_cnt == 9'd259) begin
                out_lpc_word_cnt <= 9'd1;
                out_lpc_byte_cnt <= 12'd12;
            end else begin
                out_lpc_word_cnt <= out_lpc_word_cnt + 9'd1;
                out_lpc_byte_cnt <= out_lpc_byte_cnt + 12'd12;
            end
        end else begin
            out_lpc_word_cnt <= 9'd0;
            out_lpc_byte_cnt <= 12'd0;
        end
    end

    always @(negedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lpc_wr_ptr = 0;
        end else if (lpc_valid_out) begin
            lpc_sim_q[lpc_wr_ptr + 0]  = lpc_data_out[95:88];
            lpc_sim_q[lpc_wr_ptr + 1]  = lpc_data_out[87:80];
            lpc_sim_q[lpc_wr_ptr + 2]  = lpc_data_out[79:72];
            lpc_sim_q[lpc_wr_ptr + 3]  = lpc_data_out[71:64];
            lpc_sim_q[lpc_wr_ptr + 4]  = lpc_data_out[63:56];
            lpc_sim_q[lpc_wr_ptr + 5]  = lpc_data_out[55:48];
            lpc_sim_q[lpc_wr_ptr + 6]  = lpc_data_out[47:40];
            lpc_sim_q[lpc_wr_ptr + 7]  = lpc_data_out[39:32];
            lpc_sim_q[lpc_wr_ptr + 8]  = lpc_data_out[31:24];
            lpc_sim_q[lpc_wr_ptr + 9]  = lpc_data_out[23:16];
            lpc_sim_q[lpc_wr_ptr + 10] = lpc_data_out[15:8];
            lpc_sim_q[lpc_wr_ptr + 11] = lpc_data_out[7:0];
            lpc_wr_ptr                 = lpc_wr_ptr + 12;
        end
    end

    real next_lpc_edge_ns;
    always @(posedge clk) begin
        if (!rst_n) begin
            lpc_rd_ptr        = 0;
            lpc_byte_stream   = 8'd0;
            lpc_byte_idx      = 12'd0;
            demux_frame_id    = 32'd0;
            lpc_total_bytes   = 16'd0;
            lpc_unpack_active = 1'b0;
        end else if (rst_n && preamble_valid && !lpc_unpack_active) begin
            lpc_unpack_active = 1'b1;
            @(posedge clk);
            #0.001;
            next_lpc_edge_ns = $realtime;
            while (rst_n && (lpc_total_bytes < 16'd12432)) begin
                if (lpc_rd_ptr > 0) begin
                    while (rst_n && (lpc_rd_ptr >= lpc_wr_ptr)) @(negedge clk);
                end
                if (rst_n) begin
                    if (lpc_rd_ptr == 0)
                        lpc_byte_stream = lpc_data_out[95:88];
                    else
                        lpc_byte_stream = lpc_sim_q[lpc_rd_ptr];

                    lpc_rd_ptr      = lpc_rd_ptr + 1;
                    lpc_total_bytes = lpc_total_bytes + 16'd1;

                    if (demux_frame_id == 32'd0) begin
                        demux_frame_id = 32'd1;
                        lpc_byte_idx   = 12'd1;
                    end else if (lpc_byte_idx == 12'd3108) begin
                        demux_frame_id = demux_frame_id + 32'd1;
                        lpc_byte_idx   = 12'd1;
                    end else begin
                        lpc_byte_idx   = lpc_byte_idx + 12'd1;
                    end

                    next_lpc_edge_ns = next_lpc_edge_ns + (2493.6 / 3108.0);
                    #((next_lpc_edge_ns - $realtime) > 0.0 ? (next_lpc_edge_ns - $realtime) : 0.001);
                end
            end
            if (!rst_n) begin
                lpc_rd_ptr      = 0;
                lpc_total_bytes = 16'd0;
            end
            lpc_byte_stream   = 8'd0;
            lpc_byte_idx      = 12'd0;
            demux_frame_id    = 32'd0;
            lpc_unpack_active = 1'b0;
        end
    end
    // synthesis translate_on

endmodule
