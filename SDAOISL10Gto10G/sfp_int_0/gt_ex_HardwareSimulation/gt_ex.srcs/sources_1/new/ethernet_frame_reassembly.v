`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : ethernet_frame_reassembly
Description  : SDA OISL Table 2-18 Ethernet Frame De-Segmenter, Padding 
               Stripper, and 8-Byte Ethernet Preamble Injector.
               
               KEY OPERATIONS:
               1. Receives verified, in-order 1908-Byte (477-word) FSO DATA 
                  frames from fso_ethernet_deframer.v.
               2. Parses Word 0 (FSO Payload Header 0xAB) and Word 1 (FSO 
                  Packet Header 0xCDEF on initial segments) per Table 2-18.
               3. Strips FSO headers and trailing zero-padding, reassembling 
                  multi-frame Jumbo Ethernet packets (e.g. 1900B + 100B = 2000B)
                  into a contiguous packet buffer.
               4. Prepends the 8-Byte Ethernet Preamble & SFD (0x55555555, 
                  0x555555D5) via eth_preamble_gen and mux_eth_32 before 
                  streaming the 2008-Byte frame to eth_tx_back_end_top.v.

               Module Function & Parameter Basis:
               - SIM_MODE : Single-switch system mode inherited from
                 SDAOISL10Gto10G_top -> sda_decoder.
                 * SIM_MODE == 1 (Standalone Simulation Mode): Executes the
                   exact Rev 3.1 pointers, occupancy counters, and 5-state
                   drain FSM with zero added latency so Mode 0/1/2 and parser
                   unit regressions remain 100% cycle-identical.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Separates
                   speculative pipelined packet transmission (send_rd_ptr_ext)
                   from verified memory reclamation (commit_rd_ptr_ext) using
                   13-bit wrap-safe pointers over the existing 4096-word RAM,
                   a 32-entry uncommitted packet endpoint ledger (0 <=
                   uncommitted_cnt <= 32), three explicit packet counters
                   (stored_pkt_cnt, unsent_pkt_cnt, sealed_uncommitted_cnt),
                   and the 7-step epoch-closure & transport-ledger rebuild FSM
                   for lossless packet replay across Shared QPLL0 / PHY resets.
                   Candidate J computes occupancy and ingress admission for all
                   parser outcomes before selecting the final next state. The
                   readiness register tracks that state on the same clock edge.

Revision History:
  - Rev 1.0 (Initial) : Table 2-18 Ethernet frame reassembly and preamble mux.
  - Rev 2.8 (2026-10-30 11:30 KST) : [Audit Fix A02 & A03 - 16KB Reassembly Buffer & Multi-Segment Continuation]
    1. [Fix A03]: Expanded 'pkt_buf' from 1024 words (4 KB) to 4096 words (16 KB) 
       with 'buf_used < 13'd4000' flow-control margin so multi-segment packets up 
       to 16,000 Bytes (including 3,804B, 4,096B, and 7,200B) commit and drain 
       completely without buffer-full deadlock.
    2. [Fix A02]: Aligned Continuation Frame extraction with SDA OISL Section 
       2.6.3.7.5 (where Continuation Payload Header Length[13:0] reports total 
       remaining packet bytes).
  - Rev 2.9 (2026-10-30 18:05 KST) : [Audit Fix B02, B04, B05, B06, B07 & B08]
    1. [Fix B02]: Restored exact port bindings on u_eth_preamble_gen (.preamble_sfd)
       and u_mux_eth_32 (.clk, .rst_n, .preamble_sfd, .asm_data_in, .asm_valid_in,
       .asm_last_in, .m_axis_tdata, .m_axis_tvalid, .m_axis_tlast, .m_axis_tready)
       and synchronized the drain state machine with mux_eth_32's 2-word preamble
       shift pipeline, resolving all 19 RX elaboration errors.
    2. [Fix B04]: Removed zero-data heuristic ('is_cont_pad_word') so legal 
       Ethernet payload words equal to 32'h0000_0000 on word 476 of a 1904-Byte 
       continuation frame are preserved intact (parser_zero_continuation.sv).
    3. [Fix B05 & B06]: Restored 'fso_frame_valid_magic' gating (discarding any 
       frame whose Word 0 lacks the 8'hAB magic byte per SDA OISL Sec. 2.6.3.7.7)
       and restored 10-bit sequence tracking ('expected_fso_seq', 'seq_initialized')
       with write-pointer rollback ('committed_wr_ptr', 'committed_buf_used') so 
       partial packets are discarded upon a sequence gap (parser_sequence_gap.sv).
    4. [Fix B07 & B08]: Allowed new Packet Headers (0xCDEF) at any word boundary 
       when '!pkt_active' to support multiple packed Ethernet frames per FSO frame 
       (parser_packed_two_fullframe.sv), and widened 'commit_pkt_cnt' to 11 bits 
       ([10:0]) so 64+ queued small packets never wrap to 0 (parser_commit_wrap64).
  - Rev 3.0 (2026-10-30 23:35 KST) : [Audit Fix B02, C-A002, B06/C-A003 & C-A004]
    1. [Fix B02]: Bound u_mux_eth_32 output ports to their exact module declarations
       ('.eth_data_out', '.eth_valid_out', '.eth_last_out' without '.m_axis_tready'),
       resolving the final 4 RX named-port elaboration errors.
    2. [Fix C-A002]: Implemented a single-driver, stall-safe 4-state Preamble + Payload
       drain engine (DR_IDLE -> DR_PRE0 -> DR_PRE1 -> DR_DATA) that holds 'm_axis_eth_tdata',
       'm_axis_eth_tvalid', and 'm_axis_eth_tlast' constant whenever 'm_axis_eth_tready == 0',
       preventing preamble re-insertion or TLAST loss under arbitrary backpressure
       (diag_reassembly_multi_stall.sv: 1,437/1,437 words, 5/5 TLASTs, 0 mismatches).
    3. [Fix B06 / C-A003]: Added 'orphan_skip_bytes [15:0]' tracking across single and 
       multi-frame boundaries so when a continuation frame arrives after a sequence gap 
       or without an active packet, its declared 'pld_hdr_len' continuation bytes are 
       skipped before searching for any new 0xCDEF Packet Header, preventing false packet 
       creation from payload bytes matching 0xCDEF (parser_gap_false_header.sv).
    4. [Fix C-A004]: Validated continuation length consistency ('{2'b00, pld_hdr_len} == rem_pkt_bytes');
       inconsistent continuation headers trigger an immediate partial-packet rollback
       (preserving all previously committed packets) and reject the inconsistent frame
       (parser_inconsistent_cont_length.sv).
  - Rev 3.1 (2026-10-31 14:00 KST) : [Audit Fix OISL-ETH-001 (D02) - Inter-Packet Gap Enforcement]
    1. [Fix OISL-ETH-001]: Extended the stall-safe egress drain FSM with a dedicated
       4-cycle Inter-Packet Gap state ('DR_IPG', 'ipg_gap_cnt [1:0]') entered after the
       final beat ('head_buf_word[32]') of every drained Ethernet packet is accepted.
    2. During 'DR_IPG', 'm_axis_eth_tvalid' and 'm_axis_eth_tlast' are deasserted for 4
       clock cycles so downstream 'xgmii_tx_formatter' cleanly detects '!mac_valid',
       emits '/T/' from 'ACTIVE', transitions through 'IPG_WAIT', and returns to 'IDLE'
       before the next queued packet's preamble ('DR_PRE0') begins.
    3. Ingress packet reassembly and 'commit_pkt_cnt' tracking remain fully active during
       'DR_IPG' so packets arriving during the inter-packet gap are queued without loss.
  - Rev 3.2 (2026-11-11 KST) : [Batch 2 Tahap 4B - 32-Packet Pipelined Endpoint Ledger & 7-Step Epoch Rollback]
    1. Added parameter 'SIM_MODE' (keeping 'SIM_MODE == 1' 100% cycle-identical
       to Rev 3.1) and the 7-step epoch-closure / 6-bit Gray completion ports.
    2. In 'SIM_MODE == 0', implemented 13-bit wrap-bit pointers ('wr_ptr_ext',
       'committed_wr_ptr_ext', 'send_rd_ptr_ext', 'commit_rd_ptr_ext'), explicit
       3-counter tracking ('stored_pkt_cnt == unsent_pkt_cnt + sealed_uncommitted_cnt'),
       32-slot endpoint credit reservation ('uncommitted_cnt < 6'd32') without
       per-packet 'DR_WAIT_COMMIT' serialization, 'K > 0' guarded modular endpoint
       reclamation, and full transport-ledger rebuild upon rollback so sealed
       uncommitted packets replay cleanly from 'commit_rd_ptr_ext' without
       double-reserving ledger slots.
  - Rev J.1 (2026-11-15 KST) : [Candidate J - Parallel Ledger Occupancy & Same-Edge Admission Credit]
    1. In hardware mode, compute thirteen-bit hold, write, and rollback occupancy
       alternatives against the same next completion-ledger pointer before the
       final parser decision. Preserve the original rollback priority and wrap.
    2. Register the corresponding readiness predicate on the same edge as
       'buf_used', with reset readiness asserted. No capacity, threshold, packet,
       replay, completion, or external interface cycle is changed.
    3. Retain the original simulation-mode drain/occupancy equations. Preserve
       conditional bit-merging semantics for unknown parser controls using a
       simulation-only reference expression; no reference cone is synthesized.
  - Rev K.1 (2026-11-15 KST) : [Candidate K - Parallel Epoch Reclamation & Admission]
    1. Compute normal/final completion deltas, capped counts, ledger addresses,
       and endpoint references independently of the late epoch-state choice.
    2. Evaluate hold/write/rollback occupancy and admission for the current,
       normal-reclamation, and final-reclamation pointers before selecting the
       epoch/parser outcome. Preserve all original state-update edges and resets.
    3. Keep the exact J.2 four-state equations as a simulation-only fallback for
       unknown operands. No extra register, port, parameter, or RAM is added.
  - Rev K.3 (2026-11-16 KST) : [Candidate K.3 - Ledger Bias, Capacity Predicate & Local Write Qualification]
    1. Precompute the modulo-32 ledger bias from local registers before adding
       live/final completion indices. Six-bit count, clamp and zero guards stay.
    2. Evaluate capacity via the upper eight bits and low-five-bit borrow of
       the exact modulo-8192 difference. Full occupancy arithmetic is retained.
    3. Factor packet-write qualification before the public FSO ready handshake.
       Preserve SIM_MODE, the single write process, RAM/backdoor and all edges.
    4. The existing simulation-only four-state reference remains authoritative
       for unknown reclamation operands. No FF, port, parameter or array added.
===========================================================================
*/

module ethernet_frame_reassembly #(
    parameter integer SIM_MODE = 1
)(
    input  wire        clk,                    // 312.5 / 322.265625 MHz Clock
    input  wire        rst_n,                  // Active-low session reset

    // In-Order 1908-Byte (477-word) FSO DATA Stream from fso_ethernet_deframer
    input  wire [31:0] s_axis_fso_tdata,
    input  wire        s_axis_fso_tvalid,
    input  wire        s_axis_fso_tlast,
    output wire        s_axis_fso_tready,

    // Reassembled Ethernet Frame Output (Includes 8B Preamble = 2008 Bytes for 2000B Jumbo)
    output reg  [31:0] m_axis_eth_tdata,
    output reg         m_axis_eth_tvalid,
    output reg         m_axis_eth_tlast,
    input  wire        m_axis_eth_tready,

    // Batch 2 Egress 6-Bit Gray Completion & 7-Step Epoch-Closure Interface (SIM_MODE == 0)
    input  wire [5:0]  eg_clean_term_gray,
    input  wire        eg_fault_event,
    output wire        eg_epoch_freeze_req,
    input  wire        eg_epoch_freeze_ack,
    input  wire [5:0]  eg_epoch_final_bin,
    output wire        eg_transport_rst_req,
    input  wire        eg_transport_rst_ack,

    // Diagnostic & Telemetry Outputs
    output reg  [15:0] reassembled_pkt_bytes,
    output reg  [15:0] reassembled_pkt_cnt
);

    // =======================================================
    // 1. CONTIGUOUS PACKET REASSEMBLY BUFFER (4096 Words = 16 KB)
    // =======================================================
    (* ram_style = "block" *) reg [32:0] pkt_buf [0:4095]; // Bit 32 = pkt_tlast, [31:0] = data
    reg [11:0] wr_ptr;
    reg [11:0] committed_wr_ptr;
    reg [11:0] rd_ptr;
    reg [12:0] buf_used;
    reg [12:0] uncommit_words;
    reg [10:0] commit_pkt_cnt; // [Rev 2.9 - Fix B08] 11-bit counter (up to 2047 packets)

    // [Rev J.1] Each generate branch owns its readiness equation. The legacy
    // simulation branch remains combinational; hardware uses a same-edge
    // derived-state register whose value equals this predicate after every edge.

    reg [8:0]  fso_word_idx;
    reg        fso_frame_valid_magic;
    reg [9:0]  expected_fso_seq;
    reg        seq_initialized;
    reg        pkt_active;
    reg        in_cont_frame;
    reg [15:0] rem_pkt_bytes;
    reg [15:0] target_pkt_bytes;
    reg [15:0] orphan_skip_bytes; // [Rev 3.0 - Fix C-A003] Bytes of orphan continuation to skip

    wire        fso_accept   = s_axis_fso_tvalid && s_axis_fso_tready;
    wire        is_word0     = (fso_word_idx == 9'd0);
    wire        is_pld_hdr   = is_word0 && (s_axis_fso_tdata[31:24] == 8'hAB);
    wire [9:0]  rx_fso_seq   = s_axis_fso_tdata[23:14];
    wire [13:0] pld_hdr_len  = s_axis_fso_tdata[13:0];

    // [Rev 2.9 - Fix B06] Detect sequence gap on Word 0 when a valid 0xAB header arrives
    wire        seq_gap_err  = is_pld_hdr && seq_initialized && (rx_fso_seq != expected_fso_seq);

    // [Rev 3.0 - Fix C-A004] Continuation length must match the remaining byte count of the active packet
    wire        cont_len_ok  = pkt_active && (pld_hdr_len != 14'd0) &&
                               ({2'b00, pld_hdr_len} == rem_pkt_bytes);

    // [Rev 3.0 - Fix B07 & C-A003] Recognize 0xCDEF Packet Header only when no packet is active
    // AND we are not skipping orphan continuation bytes!
    wire        is_pkt_hdr   = (!is_word0) && fso_frame_valid_magic && (!pkt_active) &&
                               (orphan_skip_bytes == 16'd0) &&
                               (s_axis_fso_tdata[31:16] == 16'hCDEF) && (s_axis_fso_tdata[13:0] != 14'd0);
    wire [13:0] pkt_hdr_len  = s_axis_fso_tdata[13:0];

    // [Rev 2.9 - Fix B04 & B05] Accept Ethernet payload words strictly when frame magic is valid,
    // a packet is currently active, and rem_pkt_bytes > 0 (never dropping zero-valued data words!)
    // [Rev K.3 W2] Local parser qualification can settle before late ready.
    // Use the public ready signal in BOTH SIM_MODE branches. This is a
    // same-cycle factorization; no write-enable register or extra RAM writer.
    wire k3_write_candidate = s_axis_fso_tvalid && (!is_word0) &&
                              fso_frame_valid_magic && pkt_active &&
                              (rem_pkt_bytes > 16'd0);
    wire is_eth_data_word  = s_axis_fso_tready && k3_write_candidate;
    wire is_final_eth_word = is_eth_data_word && (rem_pkt_bytes <= 16'd4);

    wire pkt_commit_pulse  = is_final_eth_word;
    wire rollback_now      = fso_accept && is_word0 && is_pld_hdr && pkt_active &&
                             (seq_gap_err || !cont_len_ok);

    // Purely Synchronous RAM Write
    always @(posedge clk) begin
        if (is_eth_data_word) begin
            pkt_buf[wr_ptr] <= {is_final_eth_word, s_axis_fso_tdata};
        end
    end

    // De-Segmentation, Magic Validation, Sequence-Gap Rollback & Table 2-18 Parser FSM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fso_word_idx          <= 9'd0;
            fso_frame_valid_magic <= 1'b0;
            expected_fso_seq      <= 10'd0;
            seq_initialized       <= 1'b0;
            pkt_active            <= 1'b0;
            in_cont_frame         <= 1'b0;
            rem_pkt_bytes         <= 16'd0;
            target_pkt_bytes      <= 16'd0;
            orphan_skip_bytes     <= 16'd0;
            wr_ptr                <= 12'd0;
            committed_wr_ptr      <= 12'd0;
            uncommit_words        <= 13'd0;
            reassembled_pkt_bytes <= 16'd0;
            reassembled_pkt_cnt   <= 16'd0;
        end else if (fso_accept) begin
            if (s_axis_fso_tlast || (fso_word_idx == 9'd476))
                fso_word_idx <= 9'd0;
            else
                fso_word_idx <= fso_word_idx + 9'd1;

            if (is_word0) begin
                // Word 0: Validate FSO Payload Header Magic (8'hAB) per SDA OISL Sec. 2.6.3.7.7
                if (is_pld_hdr) begin
                    fso_frame_valid_magic <= 1'b1;
                    seq_initialized       <= 1'b1;
                    expected_fso_seq      <= rx_fso_seq + 10'd1;

                    if (!seq_gap_err && cont_len_ok) begin
                        // Valid, consistent Table 2-18 Continuation Frame
                        in_cont_frame     <= 1'b1;
                        rem_pkt_bytes     <= {2'b00, pld_hdr_len};
                        orphan_skip_bytes <= 16'd0;
                    end else begin
                        // Sequence gap, inconsistent continuation length, or new initial frame:
                        // Roll back any incomplete partial packet and skip any orphan continuation bytes!
                        if (pkt_active) begin
                            pkt_active     <= 1'b0;
                            rem_pkt_bytes  <= 16'd0;
                            wr_ptr         <= committed_wr_ptr;
                            uncommit_words <= 13'd0;
                        end
                        in_cont_frame <= 1'b0;
                        if (!seq_gap_err && pkt_active && !cont_len_ok && (pld_hdr_len != 14'd0)) begin
                            // [Rev 3.0 - Fix C-A004] Malformed continuation length: skip entire frame
                            orphan_skip_bytes <= 16'd1904;
                        end else begin
                            // [Rev 3.0 - Fix C-A003] Track orphan continuation bytes (including multi-frame)
                            orphan_skip_bytes <= {2'b00, pld_hdr_len};
                        end
                    end
                end else begin
                    // [Rev 2.9 - Fix B05] Invalid Payload Header magic: discard entire FSO frame!
                    fso_frame_valid_magic <= 1'b0;
                    in_cont_frame         <= 1'b0;
                    orphan_skip_bytes     <= 16'd0;
                end
            end else if (fso_frame_valid_magic && (orphan_skip_bytes > 16'd0)) begin
                // [Rev 3.0 - Fix C-A003] Skip orphan continuation bytes before allowing 0xCDEF search
                if (orphan_skip_bytes <= 16'd4)
                    orphan_skip_bytes <= 16'd0;
                else
                    orphan_skip_bytes <= orphan_skip_bytes - 16'd4;
            end else if (is_pkt_hdr) begin
                // [Rev 2.9 - Fix B07] Start of new Ethernet packet (0xCDEF header)
                pkt_active       <= 1'b1;
                rem_pkt_bytes    <= {2'b00, pkt_hdr_len};
                target_pkt_bytes <= {2'b00, pkt_hdr_len};
                uncommit_words   <= 13'd0;
            end else if (is_eth_data_word) begin
                wr_ptr <= wr_ptr + 12'd1;
                if (is_final_eth_word) begin
                    rem_pkt_bytes         <= 16'd0;
                    pkt_active            <= 1'b0;
                    in_cont_frame         <= 1'b0;
                    committed_wr_ptr      <= wr_ptr + 12'd1;
                    uncommit_words        <= 13'd0;
                    reassembled_pkt_bytes <= target_pkt_bytes;
                    reassembled_pkt_cnt   <= reassembled_pkt_cnt + 16'd1;
                end else begin
                    rem_pkt_bytes  <= rem_pkt_bytes - 16'd4;
                    uncommit_words <= uncommit_words + 13'd1;
                end
            end
        end
    end

    // =======================================================
    // 2. STALL-SAFE ETHERNET PREAMBLE INJECTION, PIPELINED
    //    32-SLOT ENDPOINT LEDGER & 7-STEP EPOCH ROLLBACK ENGINE
    // =======================================================
    localparam DR_IDLE = 3'd0,
               DR_PRE0 = 3'd1,
               DR_PRE1 = 3'd2,
               DR_DATA = 3'd3,
               DR_IPG  = 3'd4;

    reg  [2:0]  dr_state;
    reg  [1:0]  ipg_gap_cnt;
    wire [63:0] preamble_sfd_wire;
    wire [32:0] head_buf_word = pkt_buf[rd_ptr];

    reg  [31:0] asm_data_in;
    reg         asm_valid_in;
    reg         asm_last_in;

    wire [31:0] mux_eth_data_out;
    wire        mux_eth_valid_out;
    wire        mux_eth_last_out;

    wire        drain_word_en;
    wire        pkt_drain_done;
    wire        eff_eth_tready;

    function [5:0] gray2bin6(input [5:0] g);
        integer gi;
        begin
            gray2bin6[5] = g[5];
            for (gi = 4; gi >= 0; gi = gi - 1) begin
                gray2bin6[gi] = gray2bin6[gi + 1] ^ g[gi];
            end
        end
    endfunction

    generate
        if (SIM_MODE != 0) begin : gen_sim_reassembly_drain
            // -----------------------------------------------------------------
            // SIM_MODE == 1: Exact Rev 3.1 Baseline Occupancy & Drain Engine
            // -----------------------------------------------------------------
            assign s_axis_fso_tready    = (buf_used < 13'd4000);
            assign eff_eth_tready       = m_axis_eth_tready;
            assign drain_word_en        = (dr_state == DR_DATA) && m_axis_eth_tready;
            assign pkt_drain_done       = drain_word_en && head_buf_word[32];
            assign eg_epoch_freeze_req  = 1'b0;
            assign eg_transport_rst_req = 1'b0;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    buf_used       <= 13'd0;
                    commit_pkt_cnt <= 11'd0;
                end else begin
                    if (rollback_now) begin
                        buf_used <= buf_used - uncommit_words - (drain_word_en ? 13'd1 : 13'd0);
                    end else if (is_eth_data_word && !drain_word_en) begin
                        buf_used <= buf_used + 13'd1;
                    end else if (!is_eth_data_word && drain_word_en) begin
                        buf_used <= buf_used - 13'd1;
                    end

                    if (pkt_commit_pulse && !pkt_drain_done)
                        commit_pkt_cnt <= commit_pkt_cnt + 11'd1;
                    else if (!pkt_commit_pulse && pkt_drain_done)
                        commit_pkt_cnt <= commit_pkt_cnt - 11'd1;
                end
            end

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dr_state    <= DR_IDLE;
                    ipg_gap_cnt <= 2'd0;
                    rd_ptr      <= 12'd0;
                end else begin
                    case (dr_state)
                        DR_IDLE: begin
                            ipg_gap_cnt <= 2'd0;
                            if (commit_pkt_cnt > 11'd0) begin
                                dr_state <= DR_PRE0;
                            end
                        end
                        DR_PRE0: begin
                            if (m_axis_eth_tready) begin
                                dr_state <= DR_PRE1;
                            end
                        end
                        DR_PRE1: begin
                            if (m_axis_eth_tready) begin
                                dr_state <= DR_DATA;
                            end
                        end
                        DR_DATA: begin
                            if (m_axis_eth_tready) begin
                                rd_ptr <= rd_ptr + 12'd1;
                                if (head_buf_word[32]) begin
                                    dr_state    <= DR_IPG;
                                    ipg_gap_cnt <= 2'd0;
                                end
                            end
                        end
                        DR_IPG: begin
                            if (ipg_gap_cnt == 2'd3) begin
                                ipg_gap_cnt <= 2'd0;
                                if ((commit_pkt_cnt > 11'd0) || pkt_commit_pulse)
                                    dr_state <= DR_PRE0;
                                else
                                    dr_state <= DR_IDLE;
                            end else begin
                                ipg_gap_cnt <= ipg_gap_cnt + 2'd1;
                            end
                        end
                        default: begin
                            dr_state    <= DR_IDLE;
                            ipg_gap_cnt <= 2'd0;
                        end
                    endcase
                end
            end
        end else begin : gen_hw_ledger_and_epoch_replay
            // -----------------------------------------------------------------
            // SIM_MODE == 0: 13-Bit Wrap Pointers, 32-Slot Endpoint Ledger,
            // 3-Counter Accounting & 7-Step Epoch-Closure / Replay Engine
            // -----------------------------------------------------------------
            localparam [2:0] EP_NORMAL           = 3'd0,
                             EP_FREEZE_REQ       = 3'd1,
                             EP_APPLY_FINAL      = 3'd2,
                             EP_REBUILD_ROLLBACK = 3'd3,
                             EP_TRANSPORT_RST    = 3'd4,
                             EP_TRANSPORT_RTZ    = 3'd5;

            reg [2:0]  ep_state;
            reg        freeze_req_r;
            reg        trst_req_r;
            reg [5:0]  latched_final_bin;

            // 13-bit extended pointers ([12] = wrap bit, [11:0] = 4096-word RAM address)
            reg [12:0] wr_ptr_ext;
            reg [12:0] committed_wr_ptr_ext;
            reg [12:0] send_rd_ptr_ext;
            reg [12:0] commit_rd_ptr_ext;

            // 32-slot uncommitted transport endpoint ledger (0 <= uncommitted_cnt <= 32)
            reg [12:0] ledger_end_ptr [0:31];
            reg [31:0] ledger_sealed;
            reg [4:0]  ledger_alloc_ptr;
            reg [4:0]  ledger_commit_ptr;
            reg [4:0]  open_slot_idx;
            reg [5:0]  uncommitted_cnt;

            // Three explicit packet counters (stored == unsent + sealed_uncommitted)
            reg [10:0] stored_pkt_cnt;
            reg [10:0] unsent_pkt_cnt;
            reg [5:0]  sealed_uncommitted_cnt;

            // 2-stage Gray completion counter synchronizer (retained under session rst_n)
            (* ASYNC_REG = "TRUE" *) reg [5:0] term_gray_s1;
            (* ASYNC_REG = "TRUE" *) reg [5:0] term_gray_s2;
            reg  [5:0] last_proc_term_bin;
            wire [5:0] live_term_bin = gray2bin6(term_gray_s2);

            integer lg_i;

            wire normal_send_allowed   = (ep_state == EP_NORMAL) && (!eg_fault_event);
            assign eff_eth_tready      = m_axis_eth_tready && normal_send_allowed;
            assign drain_word_en       = (dr_state == DR_DATA) && eff_eth_tready;
            assign pkt_drain_done      = drain_word_en && head_buf_word[32];

            wire pkt_send_sealed_pulse = pkt_drain_done;

            // Three admission credits required before launching/reserving a new packet:
            //   1. Complete packet available in pkt_buf
            //   2. Transport bridge admission ready (m_axis_eth_tready / can_admit)
            //   3. Endpoint ledger credit available (uncommitted_cnt < 6'd32)
            wire ledger_has_credit     = (uncommitted_cnt < 6'd32);
            wire can_launch_from_idle  = normal_send_allowed && (unsent_pkt_cnt > 11'd0) &&
                                         eff_eth_tready && ledger_has_credit;
            wire can_launch_from_ipg   = normal_send_allowed &&
                                         ((unsent_pkt_cnt > 11'd0) || pkt_commit_pulse) &&
                                         eff_eth_tready && ledger_has_credit;

            wire reserve_slot_now      = ((dr_state == DR_IDLE) && can_launch_from_idle) ||
                                         ((dr_state == DR_IPG)  && (ipg_gap_cnt == 2'd3) && can_launch_from_ipg);

            // Modular 6-bit completion delta calculation: delta_C = (C_new - C_last) mod 64
            wire [5:0] norm_K          = normal_send_allowed ? (live_term_bin - last_proc_term_bin) : 6'd0;
            wire [5:0] step4_K         = (ep_state == EP_APPLY_FINAL) ? (latched_final_bin - last_proc_term_bin) : 6'd0;
            wire [5:0] raw_K           = (ep_state == EP_APPLY_FINAL) ? step4_K : norm_K;
            wire [5:0] eff_K           = (raw_K <= sealed_uncommitted_cnt) ? raw_K : sealed_uncommitted_cnt;

            // [Rev K.1] Normal and final reclamation are evaluated before
            // the epoch-state choice. Counts retain the exact six-bit modulo
            // subtraction and min(raw, sealed) semantics, including K == 32.
            wire [5:0] k_normal_delta = live_term_bin - last_proc_term_bin;
            wire [5:0] k_final_delta  = latched_final_bin - last_proc_term_bin;
            wire [5:0] k_normal_count = (k_normal_delta <= sealed_uncommitted_cnt) ?
                k_normal_delta : sealed_uncommitted_cnt;
            wire [5:0] k_final_count = (k_final_delta <= sealed_uncommitted_cnt) ?
                k_final_delta : sealed_uncommitted_cnt;
            // [Rev K.2] Read unclamped normal/final and sealed endpoints in
            // parallel. The six-bit min comparison now selects completed
            // occupancy/ready results, not the address of a 32-entry lookup.
            // Low-five address arithmetic is modulo 32, including count 32.
            wire k_normal_unclamped = (k_normal_delta <= sealed_uncommitted_cnt);
            wire k_final_unclamped = (k_final_delta <= sealed_uncommitted_cnt);
            // [Rev K.3 B1] All terms are explicitly five-bit modulo-32.
            // Avoid putting the live/final six-bit delta subtractor before
            // the ledger address addition. Count/clamp logic above is intact.
            wire [4:0] k3_ledger_bias5 = ledger_commit_ptr - last_proc_term_bin[4:0] - 5'd1;
            wire [4:0] k_normal_slot = k3_ledger_bias5 + live_term_bin[4:0];
            wire [4:0] k_final_slot = k3_ledger_bias5 + latched_final_bin[4:0];
            wire [4:0] k_sealed_slot = ledger_commit_ptr + sealed_uncommitted_cnt[4:0] - 5'd1;
            wire [12:0] k_normal_raw_ref = ledger_end_ptr[k_normal_slot];
            wire [12:0] k_final_raw_ref = ledger_end_ptr[k_final_slot];
            wire [12:0] k_sealed_ref = ledger_end_ptr[k_sealed_slot];
            wire [12:0] k_normal_ref = k_normal_unclamped ? k_normal_raw_ref : k_sealed_ref;
            wire [12:0] k_final_ref = k_final_unclamped ? k_final_raw_ref : k_sealed_ref;
            wire k_use_normal = normal_send_allowed && (k_normal_count != 6'd0);
            wire k_use_final  = (ep_state == EP_APPLY_FINAL) && (k_final_count != 6'd0);

            // Endpoint pointer lookup strictly guarded by eff_K > 0 (Checklist Item 1).
            // The old address remains available to the exact simulation model.
            // Unselected speculative table values never affect architectural state.
            wire [4:0] commit_end_slot = ledger_commit_ptr + eff_K[4:0] - 5'd1;
            wire [12:0] k_commit_selected = k_use_final ? k_final_ref :
                k_use_normal ? k_normal_ref : commit_rd_ptr_ext;
            wire [12:0] next_commit_rd_ptr_ext;

            wire [12:0] next_wr_ptr_ext        = rollback_now     ? committed_wr_ptr_ext :
                                                 is_eth_data_word ? (wr_ptr_ext + 13'd1) :
                                                                    wr_ptr_ext;

            // [Rev K.2] Twelve bounded candidates replace the three candidates
            // that all waited for the selected next ledger pointer in J.2.
            // Every subtraction is explicitly thirteen-bit modulo-8192. The
            // original rollback > write > hold priority is applied only after
            // the arithmetic and threshold predicates are complete.
            wire [12:0] k_hold_hold     = wr_ptr_ext - commit_rd_ptr_ext;
            wire [12:0] k_hold_write    = (wr_ptr_ext + 13'd1) - commit_rd_ptr_ext;
            wire [12:0] k_hold_rollback = committed_wr_ptr_ext - commit_rd_ptr_ext;
            wire [12:0] k_normal_hold     = wr_ptr_ext - k_normal_raw_ref;
            wire [12:0] k_normal_write    = (wr_ptr_ext + 13'd1) - k_normal_raw_ref;
            wire [12:0] k_normal_rollback = committed_wr_ptr_ext - k_normal_raw_ref;
            wire [12:0] k_final_hold     = wr_ptr_ext - k_final_raw_ref;
            wire [12:0] k_final_write    = (wr_ptr_ext + 13'd1) - k_final_raw_ref;
            wire [12:0] k_final_rollback = committed_wr_ptr_ext - k_final_raw_ref;
            wire [12:0] k_sealed_hold = wr_ptr_ext - k_sealed_ref;
            wire [12:0] k_sealed_write = (wr_ptr_ext + 13'd1) - k_sealed_ref;
            wire [12:0] k_sealed_rollback = committed_wr_ptr_ext - k_sealed_ref;

            wire [12:0] k_hold_used = rollback_now ? k_hold_rollback :
                is_eth_data_word ? k_hold_write : k_hold_hold;
            wire [12:0] k_normal_raw_used = rollback_now ? k_normal_rollback :
                is_eth_data_word ? k_normal_write : k_normal_hold;
            wire [12:0] k_final_raw_used = rollback_now ? k_final_rollback :
                is_eth_data_word ? k_final_write : k_final_hold;
            wire [12:0] k_sealed_used = rollback_now ? k_sealed_rollback :
                is_eth_data_word ? k_sealed_write : k_sealed_hold;
            // [Rev K.3 B2] 4000 = 125 * 32. For the 13-bit modular
            // difference d = a-b, d < 4000 iff d[12:5] < 125. The upper
            // difference needs only the low-five borrow, not the full d bus.
            // Explicit eight-bit truncation also preserves subtraction wrap.
            // Occupancy wires above remain full width for state/accounting.
            function k3_capacity_ready;
                input [12:0] a;
                input [12:0] b;
                reg borrow5;
                reg [7:0] hi8;
                begin
                    borrow5 = (a[4:0] < b[4:0]);
                    hi8 = a[12:5] - b[12:5] - {7'd0, borrow5};
                    k3_capacity_ready = (hi8 < 8'd125);
                end
            endfunction
            wire [12:0] k3_write_ptr = wr_ptr_ext + 13'd1;
            wire k_hold_ready = rollback_now ? k3_capacity_ready(committed_wr_ptr_ext, commit_rd_ptr_ext) :
                is_eth_data_word ? k3_capacity_ready(k3_write_ptr, commit_rd_ptr_ext) :
                k3_capacity_ready(wr_ptr_ext, commit_rd_ptr_ext);
            wire k_normal_raw_ready = rollback_now ? k3_capacity_ready(committed_wr_ptr_ext, k_normal_raw_ref) :
                is_eth_data_word ? k3_capacity_ready(k3_write_ptr, k_normal_raw_ref) :
                k3_capacity_ready(wr_ptr_ext, k_normal_raw_ref);
            wire k_final_raw_ready = rollback_now ? k3_capacity_ready(committed_wr_ptr_ext, k_final_raw_ref) :
                is_eth_data_word ? k3_capacity_ready(k3_write_ptr, k_final_raw_ref) :
                k3_capacity_ready(wr_ptr_ext, k_final_raw_ref);
            wire k_sealed_ready = rollback_now ? k3_capacity_ready(committed_wr_ptr_ext, k_sealed_ref) :
                is_eth_data_word ? k3_capacity_ready(k3_write_ptr, k_sealed_ref) :
                k3_capacity_ready(wr_ptr_ext, k_sealed_ref);
            wire [12:0] k_normal_used = k_normal_unclamped ? k_normal_raw_used : k_sealed_used;
            wire [12:0] k_final_used = k_final_unclamped ? k_final_raw_used : k_sealed_used;
            wire k_normal_ready = k_normal_unclamped ? k_normal_raw_ready : k_sealed_ready;
            wire k_final_ready = k_final_unclamped ? k_final_raw_ready : k_sealed_ready;
            wire [12:0] k_used_selected = k_use_final ? k_final_used :
                k_use_normal ? k_normal_used : k_hold_used;
            wire k_ready_selected = k_use_final ? k_final_ready :
                k_use_normal ? k_normal_ready : k_hold_ready;

            wire [12:0] next_buf_used;
            wire        next_ingress_ready;
`ifdef SYNTHESIS
            assign next_commit_rd_ptr_ext = k_commit_selected;
            assign next_buf_used = k_used_selected;
            assign next_ingress_ready = k_ready_selected;
`else
            // [Rev J.1 / K.1] Preserve exact conditional bit-merging semantics.
            // Unknown state/count/table/parser operands use the original J.2
            // reference, not speculative merged results. This entire reference
            // cone is absent when SYNTHESIS is defined.
            wire [12:0] k_commit_reference = (eff_K > 6'd0) ?
                ledger_end_ptr[commit_end_slot] : commit_rd_ptr_ext;
            wire k_reclaim_unknown = (^{ep_state, eg_fault_event, live_term_bin,
                last_proc_term_bin, latched_final_bin, sealed_uncommitted_cnt,
                ledger_commit_ptr, commit_rd_ptr_ext, wr_ptr_ext,
                committed_wr_ptr_ext, rollback_now, is_eth_data_word,
                k_normal_ref, k_final_ref} === 1'bx);
            assign next_commit_rd_ptr_ext = k_reclaim_unknown ?
                k_commit_reference : k_commit_selected;

            // [Rev J.1] Complete the carry arithmetic and admission comparisons
            // before the late parser/rollback selection. These are the exact
            // retained J.2 reference expressions, used only for X/Z simulation.
            wire [12:0] used_hold     = wr_ptr_ext - next_commit_rd_ptr_ext;
            wire [12:0] used_write    = (wr_ptr_ext + 13'd1) - next_commit_rd_ptr_ext;
            wire [12:0] used_rollback = committed_wr_ptr_ext - next_commit_rd_ptr_ext;
            wire ready_hold          = (used_hold     < 13'd4000);
            wire ready_write         = (used_write    < 13'd4000);
            wire ready_rollback      = (used_rollback < 13'd4000);
            wire [12:0] used_selected = rollback_now ? used_rollback :
                is_eth_data_word ? used_write : used_hold;
            wire ready_selected = rollback_now ? ready_rollback :
                is_eth_data_word ? ready_write : ready_hold;
            wire parser_control_unknown =
                (^{rollback_now, is_eth_data_word} === 1'bx);
            wire [12:0] used_reference = next_wr_ptr_ext - next_commit_rd_ptr_ext;
            wire [12:0] k_used_legacy = parser_control_unknown ? used_reference : used_selected;
            wire k_ready_legacy = parser_control_unknown ?
                (used_reference < 13'd4000) : ready_selected;
            assign next_buf_used = k_reclaim_unknown ? k_used_legacy : k_used_selected;
            assign next_ingress_ready = k_reclaim_unknown ? k_ready_legacy : k_ready_selected;
`endif
            reg ingress_ready_q;
            assign s_axis_fso_tready = ingress_ready_q;

            wire [12:0] next_send_rd_ptr_ext   = (ep_state == EP_REBUILD_ROLLBACK) ? commit_rd_ptr_ext :
                                                 drain_word_en                     ? (send_rd_ptr_ext + 13'd1) :
                                                                                     send_rd_ptr_ext;

            assign eg_epoch_freeze_req  = freeze_req_r;
            assign eg_transport_rst_req = trst_req_r;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    ep_state               <= EP_NORMAL;
                    freeze_req_r           <= 1'b0;
                    trst_req_r             <= 1'b0;
                    latched_final_bin      <= 6'd0;
                    wr_ptr_ext             <= 13'd0;
                    committed_wr_ptr_ext   <= 13'd0;
                    send_rd_ptr_ext        <= 13'd0;
                    commit_rd_ptr_ext      <= 13'd0;
                    rd_ptr                 <= 12'd0;
                    buf_used               <= 13'd0;
                    ingress_ready_q        <= 1'b1;
                    commit_pkt_cnt         <= 11'd0;
                    stored_pkt_cnt         <= 11'd0;
                    unsent_pkt_cnt         <= 11'd0;
                    sealed_uncommitted_cnt <= 6'd0;
                    uncommitted_cnt        <= 6'd0;
                    ledger_alloc_ptr       <= 5'd0;
                    ledger_commit_ptr      <= 5'd0;
                    open_slot_idx          <= 5'd0;
                    ledger_sealed          <= 32'd0;
                    for (lg_i = 0; lg_i < 32; lg_i = lg_i + 1) begin
                        ledger_end_ptr[lg_i] <= 13'd0;
                    end
                    term_gray_s1           <= 6'd0;
                    term_gray_s2           <= 6'd0;
                    last_proc_term_bin     <= 6'd0;
                    dr_state               <= DR_IDLE;
                    ipg_gap_cnt            <= 2'd0;
                end else begin
                    // 1. Continuous Gray completion synchronization
                    term_gray_s1 <= eg_clean_term_gray;
                    term_gray_s2 <= term_gray_s1;

                    // 2. Extended 13-bit write, commit-read, send-read & exact occupancy update
                    wr_ptr_ext        <= next_wr_ptr_ext;
                    if (is_eth_data_word && is_final_eth_word) begin
                        committed_wr_ptr_ext <= wr_ptr_ext + 13'd1;
                    end
                    commit_rd_ptr_ext <= next_commit_rd_ptr_ext;
                    send_rd_ptr_ext   <= next_send_rd_ptr_ext;
                    rd_ptr            <= next_send_rd_ptr_ext[11:0];
                    // [Rev J.1] Both state values describe the same post-edge
                    // occupancy. Using the old buf_used here would delay ready.
                    buf_used          <= next_buf_used;
                    ingress_ready_q   <= next_ingress_ready;

                    // 3. Ledger Allocation, Sealing, Completion Reclamation & Rollback Rebuild
                    if (ep_state == EP_REBUILD_ROLLBACK) begin
                        // Step 5 & 6a (Final Detail 2 - Approach 1):
                        // Rebuild transport ledger cleanly after old-epoch completions applied
                        ledger_alloc_ptr       <= 5'd0;
                        ledger_commit_ptr      <= 5'd0;
                        open_slot_idx          <= 5'd0;
                        uncommitted_cnt        <= 6'd0;
                        sealed_uncommitted_cnt <= 6'd0;
                        ledger_sealed          <= 32'd0;

                        stored_pkt_cnt         <= stored_pkt_cnt + (pkt_commit_pulse ? 11'd1 : 11'd0);
                        unsent_pkt_cnt         <= stored_pkt_cnt + (pkt_commit_pulse ? 11'd1 : 11'd0);
                        commit_pkt_cnt         <= stored_pkt_cnt + (pkt_commit_pulse ? 11'd1 : 11'd0);
                    end else begin
                        // Update 3 packet counters preserving stored == unsent + sealed_uncommitted
                        stored_pkt_cnt         <= stored_pkt_cnt +
                                                  (pkt_commit_pulse ? 11'd1 : 11'd0) -
                                                  {5'd0, eff_K};

                        unsent_pkt_cnt         <= unsent_pkt_cnt +
                                                  (pkt_commit_pulse      ? 11'd1 : 11'd0) -
                                                  (pkt_send_sealed_pulse ? 11'd1 : 11'd0);

                        commit_pkt_cnt         <= unsent_pkt_cnt +
                                                  (pkt_commit_pulse      ? 11'd1 : 11'd0) -
                                                  (pkt_send_sealed_pulse ? 11'd1 : 11'd0);

                        sealed_uncommitted_cnt <= sealed_uncommitted_cnt +
                                                  (pkt_send_sealed_pulse ? 6'd1 : 6'd0) -
                                                  eff_K;

                        uncommitted_cnt        <= uncommitted_cnt +
                                                  (reserve_slot_now ? 6'd1 : 6'd0) -
                                                  eff_K;

                        // Clear committed slots on eff_K > 0
                        if (eff_K > 6'd0) begin
                            ledger_commit_ptr <= ledger_commit_ptr + eff_K[4:0];
                            for (lg_i = 0; lg_i < 32; lg_i = lg_i + 1) begin
                                if (((lg_i[4:0] - ledger_commit_ptr) < eff_K[4:0]) ||
                                    (eff_K == 6'd32)) begin
                                    ledger_sealed[lg_i] <= 1'b0;
                                end
                            end
                        end

                        // Reserve endpoint slot at packet start
                        if (reserve_slot_now) begin
                            open_slot_idx                    <= ledger_alloc_ptr;
                            ledger_sealed[ledger_alloc_ptr]  <= 1'b0;
                            ledger_alloc_ptr                 <= ledger_alloc_ptr + 5'd1;
                        end

                        // Seal endpoint slot when s_fire && s_last is accepted
                        if (pkt_send_sealed_pulse) begin
                            ledger_end_ptr[open_slot_idx] <= send_rd_ptr_ext + 13'd1;
                            ledger_sealed[open_slot_idx]  <= 1'b1;
                        end

                        // Advance last processed completion baseline when eff_K applied
                        if ((ep_state == EP_APPLY_FINAL)) begin
                            last_proc_term_bin <= latched_final_bin;
                        end else if (normal_send_allowed && (eff_K > 6'd0)) begin
                            last_proc_term_bin <= last_proc_term_bin + eff_K;
                        end
                    end

                    // 4. 7-Step Epoch-Closure & Transport Reset State Machine
                    case (ep_state)
                        EP_NORMAL: begin
                            freeze_req_r <= 1'b0;
                            trst_req_r   <= 1'b0;
                            if (eg_fault_event) begin
                                // Step 1: Halt packet launches & request old-epoch freeze
                                dr_state     <= DR_IDLE;
                                ipg_gap_cnt  <= 2'd0;
                                if (!eg_epoch_freeze_ack && !eg_transport_rst_ack) begin
                                    freeze_req_r <= 1'b1;
                                    ep_state     <= EP_FREEZE_REQ;
                                end
                            end else begin
                                // Pipelined Egress Drain FSM (Zero DR_WAIT_COMMIT stall!)
                                case (dr_state)
                                    DR_IDLE: begin
                                        ipg_gap_cnt <= 2'd0;
                                        if (can_launch_from_idle) begin
                                            dr_state <= DR_PRE0;
                                        end
                                    end
                                    DR_PRE0: begin
                                        if (eff_eth_tready) begin
                                            dr_state <= DR_PRE1;
                                        end
                                    end
                                    DR_PRE1: begin
                                        if (eff_eth_tready) begin
                                            dr_state <= DR_DATA;
                                        end
                                    end
                                    DR_DATA: begin
                                        if (eff_eth_tready) begin
                                            if (head_buf_word[32]) begin
                                                dr_state    <= DR_IPG;
                                                ipg_gap_cnt <= 2'd0;
                                            end
                                        end
                                    end
                                    DR_IPG: begin
                                        if (ipg_gap_cnt == 2'd3) begin
                                            ipg_gap_cnt <= 2'd0;
                                            if (can_launch_from_ipg)
                                                dr_state <= DR_PRE0;
                                            else
                                                dr_state <= DR_IDLE;
                                        end else begin
                                            ipg_gap_cnt <= ipg_gap_cnt + 2'd1;
                                        end
                                    end
                                    default: begin
                                        dr_state    <= DR_IDLE;
                                        ipg_gap_cnt <= 2'd0;
                                    end
                                endcase
                            end
                        end

                        EP_FREEZE_REQ: begin
                            // Step 2 & 3: Wait for formatter cutoff & stable eg_epoch_final_bin snapshot
                            dr_state     <= DR_IDLE;
                            ipg_gap_cnt  <= 2'd0;
                            freeze_req_r <= 1'b1;
                            if (eg_epoch_freeze_ack) begin
                                latched_final_bin <= eg_epoch_final_bin;
                                ep_state          <= EP_APPLY_FINAL;
                            end
                        end

                        EP_APPLY_FINAL: begin
                            // Step 4: Apply remaining old-epoch completions (step4_K) to old ledger
                            dr_state     <= DR_IDLE;
                            ipg_gap_cnt  <= 2'd0;
                            freeze_req_r <= 1'b0;
                            ep_state     <= EP_REBUILD_ROLLBACK;
                        end

                        EP_REBUILD_ROLLBACK: begin
                            // Step 5 & 6a: Rewind send_rd_ptr_ext <= commit_rd_ptr_ext & rebuild ledger
                            dr_state     <= DR_IDLE;
                            ipg_gap_cnt  <= 2'd0;
                            freeze_req_r <= 1'b0;
                            if (!eg_epoch_freeze_ack && !eg_transport_rst_ack) begin
                                trst_req_r <= 1'b1;
                                ep_state   <= EP_TRANSPORT_RST;
                            end
                        end

                        EP_TRANSPORT_RST: begin
                            // Step 6b: Hold transport reset request until dual-domain reset & PCS lock complete
                            dr_state    <= DR_IDLE;
                            ipg_gap_cnt <= 2'd0;
                            trst_req_r  <= 1'b1;
                            if (eg_transport_rst_ack) begin
                                trst_req_r <= 1'b0;
                                ep_state   <= EP_TRANSPORT_RTZ;
                            end
                        end

                        EP_TRANSPORT_RTZ: begin
                            // Step 7: Complete 4-phase RTZ; re-open pipelined replay with new epoch baseline
                            dr_state    <= DR_IDLE;
                            ipg_gap_cnt <= 2'd0;
                            trst_req_r  <= 1'b0;
                            if (!eg_transport_rst_ack) begin
                                if (eg_fault_event) begin
                                    freeze_req_r <= 1'b1;
                                    ep_state     <= EP_FREEZE_REQ;
                                end else begin
                                    ep_state     <= EP_NORMAL;
                                end
                            end
                        end

                        default: ep_state <= EP_NORMAL;
                    endcase
                end
            end

            // -----------------------------------------------------------------
            // SIMULATION-ONLY LEDGER, POINTER & AXI-STALL INVARIANT ASSERTIONS
            // -----------------------------------------------------------------
            // synthesis translate_off
            reg        sim_stalled_d1 = 1'b0;
            reg [31:0] sim_held_tdata = 32'd0;
            reg        sim_held_tlast = 1'b0;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    sim_stalled_d1 <= 1'b0;
                    sim_held_tdata <= 32'd0;
                    sim_held_tlast <= 1'b0;
                end else begin
                    if (buf_used !== (wr_ptr_ext - commit_rd_ptr_ext))
                        $fatal(1, "[REASSEMBLY WRAP-PTR VIOLATION] buf_used (%0d) != wr_ptr_ext - commit_rd_ptr_ext (%0d)!",
                               buf_used, (wr_ptr_ext - commit_rd_ptr_ext));
                    if (buf_used > 13'd4096)
                        $fatal(1, "[REASSEMBLY OVERFLOW VIOLATION] buf_used (%0d) exceeded 4096-word pkt_buf!", buf_used);
                    if (stored_pkt_cnt !== (unsent_pkt_cnt + {5'd0, sealed_uncommitted_cnt}))
                        $fatal(1, "[REASSEMBLY 3-COUNTER VIOLATION] stored=%0d != unsent=%0d + sealed_uncom=%0d!",
                               stored_pkt_cnt, unsent_pkt_cnt, sealed_uncommitted_cnt);
                    if (uncommitted_cnt > 6'd32)
                        $fatal(1, "[REASSEMBLY LEDGER CREDIT VIOLATION] uncommitted_cnt (%0d) > 32!", uncommitted_cnt);
                    if (raw_K > sealed_uncommitted_cnt)
                        $fatal(1, "[REASSEMBLY COMPLETION VIOLATION] raw_K (%0d) > sealed_uncommitted_cnt (%0d)!",
                               raw_K, sealed_uncommitted_cnt);
                    if ((ep_state == EP_TRANSPORT_RTZ) && (!eg_transport_rst_ack) &&
                        (!eg_fault_event) && (live_term_bin !== last_proc_term_bin))
                        $fatal(1, "[REASSEMBLY EPOCH BASELINE VIOLATION] live_term_bin (%0d) != last_proc_term_bin (%0d) at epoch reopen!",
                               live_term_bin, last_proc_term_bin);

                    // Verify AXI-Stream valid/data/last stability across normal ready=0 stalls
                    if (sim_stalled_d1 && normal_send_allowed) begin
                        if ((m_axis_eth_tvalid !== 1'b1) ||
                            (m_axis_eth_tdata  !== sim_held_tdata) ||
                            (m_axis_eth_tlast  !== sim_held_tlast))
                            $fatal(1, "[REASSEMBLY AXI STALL VIOLATION] Output mutated while stalled by m_axis_eth_tready=0!");
                    end
                    if (normal_send_allowed && m_axis_eth_tvalid && (!eff_eth_tready)) begin
                        sim_stalled_d1 <= 1'b1;
                        sim_held_tdata <= m_axis_eth_tdata;
                        sim_held_tlast <= m_axis_eth_tlast;
                    end else begin
                        sim_stalled_d1 <= 1'b0;
                    end
                end
            end
            // synthesis translate_on
        end
    endgenerate

    always @(*) begin
        asm_valid_in      = 1'b0;
        asm_data_in       = 32'd0;
        asm_last_in       = 1'b0;
        m_axis_eth_tvalid = 1'b0;
        m_axis_eth_tdata  = 32'd0;
        m_axis_eth_tlast  = 1'b0;

        case (dr_state)
            DR_PRE0: begin
                m_axis_eth_tvalid = 1'b1;
                m_axis_eth_tdata  = preamble_sfd_wire[63:32]; // 32'h5555_5555
                m_axis_eth_tlast  = 1'b0;
            end
            DR_PRE1: begin
                m_axis_eth_tvalid = 1'b1;
                m_axis_eth_tdata  = preamble_sfd_wire[31:0];  // 32'h5555_55D5
                m_axis_eth_tlast  = 1'b0;
            end
            DR_DATA: begin
                m_axis_eth_tvalid = 1'b1;
                m_axis_eth_tdata  = head_buf_word[31:0];
                m_axis_eth_tlast  = head_buf_word[32];
                asm_valid_in      = eff_eth_tready;
                asm_data_in       = head_buf_word[31:0];
                asm_last_in       = head_buf_word[32];
            end
            default: begin
                // Includes DR_IDLE and DR_IPG: m_axis_eth_tvalid held strictly low
                m_axis_eth_tvalid = 1'b0;
                m_axis_eth_tdata  = 32'd0;
                m_axis_eth_tlast  = 1'b0;
            end
        endcase
    end

    eth_preamble_gen u_eth_preamble_gen (
        .preamble_sfd (preamble_sfd_wire)
    );

    // [Rev 3.0 - Fix B02] Retained for structural hierarchy compatibility with exact port bindings;
    // active egress stream is driven exclusively by the stall-safe DR_PRE0/DR_PRE1/DR_DATA/DR_IPG FSM above.
    mux_eth_32 u_mux_eth_32 (
        .clk           (clk),
        .rst_n         (rst_n),
        .preamble_sfd  (preamble_sfd_wire),
        .asm_data_in   (asm_data_in),
        .asm_valid_in  (asm_valid_in),
        .asm_last_in   (asm_last_in),
        .eth_data_out  (mux_eth_data_out),
        .eth_valid_out (mux_eth_valid_out),
        .eth_last_out  (mux_eth_last_out)
    );

endmodule
