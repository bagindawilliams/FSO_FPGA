`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Roll back an aborted uncommitted packet in the direct ingress configuration.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : packaging_and_segmentation
Description  : Ethernet Payload Segmentation and Zero-Padding Engine.
               Slices incoming Ethernet packets into fixed 1900-Byte 
               segments (475 words x 32-bit) and pads short packets with 
               zeros up to the 1900-Byte boundary.
               
               Revision Notes:
               - Separated 'fifo_ram' array write from the asynchronous reset 
                 block so Vivado infers Distributed LUTRAM cleanly.
               - Connected 'seg_valid_bytes' to 'valid_byte_cnt' to resolve 
                 unconnected output warnings.
               - [Rev 2.0 - 2026-10-27 04:34 KST - Target B6.1 Audit Fix]:
                 Added segment-level valid Ethernet byte tracking.
               - [Rev 2.1 - 2026-10-28 13:56 KST - Internal Audit Fix #5]:
                 Added exact s_axis_tlast packet-length descriptor tracking (pkt_len_fifo).
               - [Rev 2.2 - 2026-10-28 14:55 KST - Store-and-Segment Multi-Packet Fix]:
                 Eliminated dual-block writes to 'pkt_len_fifo' and added Store-and-Segment
                 completion gating (pkt_complete_in_fifo) for IPv4 and non-IPv4 packets.
               - [Rev 2.3 - 2026-10-29 12:39 KST - Inclusive Cycle Byte Count Alignment]:
                 Added combinational '+ 11'd4' on active S_PASS words so 'seg_valid_bytes'
                 reports 1900 B (instead of 1896 B) on the 475th word when m_axis_tlast == 1.
               - [Rev 2.5 - 2026-10-29 16:42 KST - Audit Fix R12 - Byte-Accurate Partial Tail & Super-Jumbo Hold]:
                 1. Added 's_axis_tkeep_bytes [2:0]' (1..4 valid bytes, defaulting to 4 
                    when unconnected) and stored it in 'fifo_ram[35:33]' so non-multiple-of-4 
                    packets (65B, 66B, 67B, 1518B, 1901B) accumulate exact byte counts.
                 2. Raised store-and-segment pre-buffer fallback threshold from 500 to 950 
                    words (3,800 Bytes).
               - [Rev 2.6 - 2026-10-30 00:55 KST - Audit Fix N07 - 14-Bit Super-Jumbo Length Handshake]:
                 Expanded 'fifo_ram' depth to 2048 words and added upper 3-bit transfer.
               - [Rev 2.8 - 2026-10-30 11:30 KST - Audit Fix A01, A04, A05 & A18]:
                 1. [Fix A18 & A01]: Widened 'seg_valid_bytes' port to 14 bits ([13:0]).
                 2. [Fix A04]: Expanded 'pkt_len_fifo' to 128 entries with 'pkt_desc_cnt [7:0]'.
                 3. [Fix A05]: Expanded 'fifo_ram' to 4096 words (16,384 Bytes) and waited
                    strictly for completed packet descriptors.
               - [Rev 2.9 - 2026-10-30 18:05 KST - Audit Fix B03 - 1904-Byte Continuation Segment Capacity]:
                 1. When slicing a Continuation Segment whose remaining packet byte count 
                    exceeds 1,900 Bytes ('in_cont_seg && (cont_rem_bytes_reg > 14'd1900)', 
                    such as 3,804B, 4,096B, 7,200B, 7,204B, and 8,192B), the segmenter 
                    emits 476 words (1,904 Bytes) of contiguous Ethernet data from 'fifo_ram'
                    and subtracts 1,904 Bytes from 'cont_rem_bytes_reg', matching SDA OISL 
                    Table 2-18 (4B Payload Header + 1904B Continuation Data = 1908B).
                 2. For initial segments ('!in_cont_seg') and continuation segments with 
                    'cont_rem_bytes_reg <= 14'd1900' (such as the 2,000B = 1900B + 100B 
                    demo profile), retains 475 words per segment with zero regression on 
                    tb_eth_rx_front_end_top.v, tb_fso_payload.v, or frontend_lengths.sv.
               - [Rev D.1 - 2026-11-14 KST - Candidate D Routed Timing Refactor]:
                 1. Added one elastic output register carrying data, valid, last,
                    and segment-byte metadata as one coherent transaction.
                 2. Advance the segmentation engine only when the output register
                    can accept a transaction. Hold all output fields during stalls.
                 3. Preserved all port/parameter definitions, FIFO depth constants,
                    1900/1904-Byte segment rules, and partial-tail accounting.
                    The output stage adds one initial clock cycle and one in-flight
                    record while retaining one accepted word per clock after fill.
               - [Rev E.1 - 2026-11-14 KST - Candidate E Byte-Count Timing Refactor]:
                 1. Split the byte accumulator into a three-bit low sum and an
                    independently precomputed upper increment. Late FIFO metadata
                    selects the upper result instead of entering its carry chain.
                 2. Preserved cycle timing, the Candidate D elastic output stage,
                    all parameter/depth values, and modulo-14-bit byte accounting.
                    No storage, interface, or transaction latency was added.
               - [Rev F.1 - 2026-11-14 KST - Candidate F FIFO Head Timing Refactor]:
                 1. Added a coherent read-head cache for data, last, and byte count.
                    Write-through forwarding covers an empty FIFO and a simultaneous
                    final-word consume/new-word write without an extra interface cycle.
                 2. The cache duplicates the current RAM head. It does not consume a
                    FIFO credit or increase the accepted packet/word capacity. The
                    original read pointer and counters advance at the same event.
                 3. Registered the exact existing word/descriptor admission predicates
                    alongside their counters. The 4080-word and 120-descriptor limits,
                    full-boundary refusal, and simultaneous push/pop behavior remain.
                 4. Preserved all ports, parameters, RAM dimensions, segment rules,
                    and Candidate D output elasticity. Added no transaction latency.
               - [Rev G.1 - 2026-11-15 KST - Candidate G Independent FIFO Prefetch]:
                 1. Added a coherent cached successor to the current RAM head.
                    The single RAM read uses a registered rd_ptr + 2 address that
                    is independent of downstream readiness and the consume signal.
                 2. On consume, the current head takes the cached successor while
                    the successor refills from RAM. Explicit write-through cases
                    retain empty, one-word and two-word simultaneous-transfer behavior.
                 3. Both cached words remain counted in the original FIFO. Added
                    49 redundant state bits, no queue credit, no interface cycle,
                    and no change to ports, parameters, memory dimensions or rules.
===========================================================================
*/

module packaging_and_segmentation #(
    parameter MAX_WORDS = 475, // 475 words x 4 Bytes = 1900 Bytes on Initial Segment
    parameter USE_S_BAD = 0
)(
    input  wire        clk,
    input  wire        rst_n,

    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,
    input  wire [2:0]  s_axis_tkeep_bytes, // Optional 1..4 valid byte count (defaults to 4)

    output reg  [31:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    output reg         m_axis_tlast,
    input  wire        m_axis_tready,
    input  wire        s_axis_tuser_bad,
    output wire [13:0] seg_valid_bytes     // [Rev 2.8 - Fix A18] Full 14-bit length metadata
);

    // Default to 4 valid bytes if s_axis_tkeep_bytes is left unconnected (1'bz / 1'bx / 0)
    wire [2:0] in_word_bytes = ((^s_axis_tkeep_bytes === 1'bx) || (s_axis_tkeep_bytes == 3'd0)) ?
                               3'd4 : s_axis_tkeep_bytes;

    // [Rev 2.8 - Fix A05] 4096-Word Elastic FIFO (16,384 Bytes) for up to 16KB Super-Jumbo frames
    (* ram_style = "distributed" *) reg [35:0] fifo_ram [0:4095];
    reg [11:0] wr_ptr;
    reg [11:0] rd_ptr;
    reg [12:0] fifo_count;

    // [Rev 2.8 - Fix A04] 128-Entry Packet Length Descriptor FIFO with explicit occupancy counter
    (* ram_style = "distributed" *) reg [13:0] pkt_len_fifo [0:127];
    reg [6:0]  len_wr_ptr;
    reg [6:0]  len_rd_ptr;
    reg [7:0]  pkt_desc_cnt;
    reg [13:0] wr_pkt_byte_acc;

    // [Rev F.1] These redundant predicates describe the current counters exactly.
    // They remove the counter decode from the upstream acceptance path without
    // admitting a write on a cycle on which the original interface was full.
    reg fifo_full_reg;
    reg desc_full_reg;

    wire fifo_empty      = (fifo_count == 13'd0);
    wire fifo_full       = fifo_full_reg;
    wire desc_full       = desc_full_reg;
    assign s_axis_tready = (!fifo_full) && (!desc_full);

    reg [11:0] packet_start_ptr;
    reg [12:0] uncommitted_words;
    wire input_transfer = s_axis_tvalid && s_axis_tready;
    wire abort_packet = USE_S_BAD && input_transfer && s_axis_tlast && s_axis_tuser_bad;
    wire write_en = input_transfer && !abort_packet;
    wire read_en;
    wire [12:0] rollback_count = fifo_count - uncommitted_words - {12'd0, read_en};
    wire pkt_complete_in_fifo = (pkt_desc_cnt != 8'd0);

    // Uncommitted words always form a suffix of the FIFO. The read side
    // consumes only described packets, so it cannot enter the rolled-back suffix.
    generate if (USE_S_BAD) begin : gen_direct_abort
        always @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                packet_start_ptr <= 12'd0;
                uncommitted_words <= 13'd0;
            end else if (input_transfer) begin
                if (s_axis_tlast) begin
                    if (!abort_packet)
                        packet_start_ptr <= wr_ptr + 12'd1;
                    uncommitted_words <= 13'd0;
                end else begin
                    uncommitted_words <= uncommitted_words + 13'd1;
                end
            end
        end
    end endgenerate

    // Purely Synchronous RAM Write (Strictly Single-Driver for both LUTRAMs)
    always @(posedge clk) begin
        if (write_en) begin
            fifo_ram[wr_ptr] <= {in_word_bytes, s_axis_tlast, s_axis_tdata};
            if (s_axis_tlast) begin
                pkt_len_fifo[len_wr_ptr] <= wr_pkt_byte_acc + {11'd0, in_word_bytes};
            end
        end
    end

    // Write Pointer, Packet Length Accumulator, and FIFO Occupancy Counter
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr          <= 12'd0;
            fifo_count      <= 13'd0;
            len_wr_ptr      <= 7'd0;
            wr_pkt_byte_acc <= 14'd0;
            fifo_full_reg   <= 1'b0;
        end else begin
            if (write_en) begin
                wr_ptr <= wr_ptr + 12'd1;
                if (s_axis_tlast) begin
                    len_wr_ptr      <= len_wr_ptr + 7'd1;
                    wr_pkt_byte_acc <= 14'd0;
                end else begin
                    wr_pkt_byte_acc <= wr_pkt_byte_acc + {11'd0, in_word_bytes};
                end
            end
            if (abort_packet) begin
                wr_ptr          <= packet_start_ptr;
                wr_pkt_byte_acc <= 14'd0;
                fifo_count      <= rollback_count;
                fifo_full_reg   <= (rollback_count >= 13'd4080);
            end else if (write_en && !read_en) begin
                fifo_count <= fifo_count + 13'd1;
                fifo_full_reg <= (fifo_count >= 13'd4079);
            end else if (!write_en && read_en) begin
                fifo_count <= fifo_count - 13'd1;
                fifo_full_reg <= (fifo_count >= 13'd4081);
            end
        end
    end

    // Segmentation & Padding FSM
    localparam S_PASS = 1'b0;
    localparam S_PAD  = 1'b1;

    reg         state;
    reg  [8:0]  word_cnt;
    reg  [13:0] active_seg_bytes;
    reg         in_cont_seg;
    reg  [13:0] cont_rem_bytes_reg;
    // [Rev D.1] The original segmentation engine produces an internal transaction.
    // An elastic register owns that complete transaction until downstream accepts it.
    reg  [31:0] next_axis_tdata;
    reg         next_axis_tvalid;
    reg         next_axis_tlast;
    reg  [13:0] output_seg_valid_bytes;
    wire        output_slot_ready = !m_axis_tvalid || m_axis_tready;

    // [Rev G.1] Cache the current RAM head and its immediate successor. Both
    // records remain owned by fifo_count; neither cache adds a queue credit.
    // The sole RAM read always uses the registered address rd_ptr + 2. A late
    // downstream-ready/read_en decision therefore cannot enter its address cone.
    reg [35:0] head_word_reg;
    reg        head_word_valid;
    reg [11:0] next_rd_ptr;
    reg [35:0] successor_word_reg;
    reg        successor_word_valid;
    reg [11:0] after_next_rd_ptr;

    wire        current_write_forward = write_en && (wr_ptr == rd_ptr);
    wire        head_write_forward = write_en && (wr_ptr == next_rd_ptr);
    wire        successor_write_forward = write_en && (wr_ptr == after_next_rd_ptr);
    wire [35:0] successor_ram_word = fifo_ram[after_next_rd_ptr];
    wire        current_has_successor = (fifo_count > 13'd1);
    wire        successor_has_following = (fifo_count > 13'd2);

    // Cache payloads need no reset value. Their validity tracks the original
    // queue occupancy, and reset clears both valid bits. Preserve the original
    // RAM write process above, including its existing behavior while reset is low.
    always @(posedge clk) begin
        if (rst_n) begin
            if (read_en) begin
                // With one queued word and simultaneous push/pop, the new head
                // is the incoming write. Otherwise the successor was prefetched.
                if (head_write_forward)
                    head_word_reg <= {in_word_bytes, s_axis_tlast, s_axis_tdata};
                else if (current_has_successor)
                    head_word_reg <= successor_word_reg;

                // The address and RAM data are computed before read_en. At the
                // two-word boundary a simultaneous write bypasses the old RAM
                // contents at rd_ptr + 2, preserving read/write collision semantics.
                if (successor_write_forward)
                    successor_word_reg <= {in_word_bytes, s_axis_tlast, s_axis_tdata};
                else if (successor_has_following)
                    successor_word_reg <= successor_ram_word;
            end else begin
                // An empty head or missing successor becomes available exactly
                // on its original RAM write edge. No additional fill cycle is used.
                if (current_write_forward)
                    head_word_reg <= {in_word_bytes, s_axis_tlast, s_axis_tdata};
                if (head_write_forward)
                    successor_word_reg <= {in_word_bytes, s_axis_tlast, s_axis_tdata};
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            head_word_valid      <= 1'b0;
            successor_word_valid <= 1'b0;
            next_rd_ptr          <= 12'd1;
            after_next_rd_ptr    <= 12'd2;
        end else begin
            if (read_en) begin
                next_rd_ptr          <= next_rd_ptr + 12'd1;
                after_next_rd_ptr    <= after_next_rd_ptr + 12'd1;
                head_word_valid      <= head_write_forward || current_has_successor;
                successor_word_valid <= successor_write_forward || successor_has_following;
            end else begin
                if (current_write_forward)
                    head_word_valid <= 1'b1;
                if (head_write_forward)
                    successor_word_valid <= 1'b1;
            end
        end
    end

    wire [35:0] rd_data       = head_word_reg;
    wire [2:0]  rd_word_bytes = (rd_data[35:33] == 3'd0) ? 3'd4 : rd_data[35:33];

    wire [13:0] head_pkt_total_bytes = in_cont_seg ? cont_rem_bytes_reg :
                                       (pkt_complete_in_fifo ? pkt_len_fifo[len_rd_ptr] : 14'd2000);
    wire        seg_data_ready       = !fifo_empty && (in_cont_seg || pkt_complete_in_fifo);

    // [Rev 2.9 - Fix B03] Use 476 words (1904 Bytes) when a continuation segment carries >1900B;
    // otherwise use 475 words (MAX_WORDS = 1900 Bytes) for initial segments and <=1900B continuations.
    wire        use_1904b_cont_seg   = in_cont_seg && (cont_rem_bytes_reg > 14'd1900);
    wire [8:0]  seg_max_words        = use_1904b_cont_seg ? 9'd476 : MAX_WORDS[8:0];
    wire [13:0] seg_byte_capacity    = use_1904b_cont_seg ? 14'd1904 : 14'd1900;

    assign read_en      = (state == S_PASS) && seg_data_ready && output_slot_ready;
    wire   desc_push_en = write_en && s_axis_tlast;
    wire   desc_pop_en  = read_en && rd_data[32];

    // [Rev 2.8 - Fix A04] Dedicated Packet Descriptor Occupancy Counter
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pkt_desc_cnt <= 8'd0;
            desc_full_reg <= 1'b0;
        end else begin
            if (desc_push_en && !desc_pop_en) begin
                pkt_desc_cnt <= pkt_desc_cnt + 8'd1;
                desc_full_reg <= (pkt_desc_cnt >= 8'd119);
            end else if (!desc_push_en && desc_pop_en) begin
                pkt_desc_cnt <= pkt_desc_cnt - 8'd1;
                desc_full_reg <= (pkt_desc_cnt >= 8'd121);
            end
        end
    end

    // [Rev E.1] Compute the upper increment independently of the LUTRAM output.
    // For every three-bit byte count, the low sum generates at most one carry.
    // This is the same modulo-14-bit sum as active_seg_bytes + rd_word_bytes,
    // including encoded counts 5..7; the interface's normal count range is 1..4.
    wire [3:0]  seg_byte_low_sum = {1'b0, active_seg_bytes[2:0]} +
                                  {1'b0, rd_word_bytes};
    wire [10:0] seg_byte_upper_increment = active_seg_bytes[13:3] + 11'd1;
    wire [13:0] seg_byte_sum = {
        (seg_byte_low_sum[3] ? seg_byte_upper_increment : active_seg_bytes[13:3]),
        seg_byte_low_sum[2:0]
    };

    // Accumulate exact rd_word_bytes (1..4) on each S_PASS word.
    wire [13:0] cur_seg_valid_bytes = (state == S_PASS && next_axis_tvalid) ?
                                      ((word_cnt == 9'd0) ? {11'd0, rd_word_bytes} :
                                                            seg_byte_sum) :
                                      active_seg_bytes;

    // [Rev 2.9] Drive clean 14-bit packet/continuation byte length on word_cnt == 0
    wire [13:0] next_seg_valid_bytes = (state == S_PASS && word_cnt == 9'd0) ?
                             (seg_data_ready ? head_pkt_total_bytes : 14'd2000) :
                             cur_seg_valid_bytes;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= S_PASS;
            word_cnt           <= 9'd0;
            rd_ptr             <= 12'd0;
            len_rd_ptr         <= 7'd0;
            active_seg_bytes   <= 14'd0;
            in_cont_seg        <= 1'b0;
            cont_rem_bytes_reg <= 14'd0;
        end else begin
            // [Rev D.1] A producer transfer commits into the owned output slot.
            // The FIFO/descriptor may advance while downstream is stalled only
            // when that slot was empty; no second record can overwrite it.
            if (next_axis_tvalid && output_slot_ready) begin
                if (state == S_PASS) begin
                    rd_ptr           <= rd_ptr + 12'd1;
                    active_seg_bytes <= cur_seg_valid_bytes;

                    if (rd_data[32]) begin
                        // End of Ethernet packet (s_axis_tlast == 1): pop descriptor FIFO
                        len_rd_ptr         <= len_rd_ptr + 7'd1;
                        in_cont_seg        <= 1'b0;
                        cont_rem_bytes_reg <= 14'd0;
                        if (word_cnt == seg_max_words - 9'd1) begin
                            word_cnt <= 9'd0;
                        end else begin
                            word_cnt <= word_cnt + 9'd1;
                            state    <= S_PAD;
                        end
                    end else if (word_cnt == seg_max_words - 9'd1) begin
                        // Reached segment boundary (1900B initial or 1904B continuation) without tlast
                        word_cnt           <= 9'd0;
                        in_cont_seg        <= 1'b1;
                        cont_rem_bytes_reg <= head_pkt_total_bytes - seg_byte_capacity;
                    end else begin
                        word_cnt <= word_cnt + 9'd1;
                    end
                end else if (state == S_PAD) begin
                    if (word_cnt == MAX_WORDS - 1) begin
                        word_cnt <= 9'd0;
                        state    <= S_PASS;
                    end else begin
                        word_cnt <= word_cnt + 9'd1;
                    end
                end
            end
        end
    end

    always @(*) begin
        if (state == S_PASS) begin
            next_axis_tvalid = seg_data_ready;
            next_axis_tdata  = next_axis_tvalid ? rd_data[31:0] : 32'd0;
            next_axis_tlast  = next_axis_tvalid && (word_cnt == seg_max_words - 9'd1);
        end else begin
            next_axis_tvalid = 1'b1;
            next_axis_tdata  = 32'd0;
            next_axis_tlast  = (word_cnt == MAX_WORDS - 1);
        end
    end

    // [Rev D.1] Register the complete output record to terminate the LUTRAM read
    // and byte-count arithmetic path before the downstream CDC FIFO interface.
    // Simultaneous consume/refill preserves one-word-per-cycle throughput.
    assign seg_valid_bytes = output_seg_valid_bytes;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axis_tdata          <= 32'd0;
            m_axis_tvalid         <= 1'b0;
            m_axis_tlast          <= 1'b0;
            output_seg_valid_bytes <= 14'd2000;
        end else if (output_slot_ready) begin
            m_axis_tdata          <= next_axis_tdata;
            m_axis_tvalid         <= next_axis_tvalid;
            m_axis_tlast          <= next_axis_tlast;
            output_seg_valid_bytes <= next_seg_valid_bytes;
        end
    end

endmodule
