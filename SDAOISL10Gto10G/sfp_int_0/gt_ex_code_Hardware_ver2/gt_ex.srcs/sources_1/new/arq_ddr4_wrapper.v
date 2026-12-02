// 21 Nov 2026. Registered TX replay BRAM command and credit-reserved response FIFO.
// Revision history below describes the parent design; this revision permits extra latency.
// Revision K7, 17 November 2026.
// Introduce cycle-preserving TX prefetch/output buffering with previous-write forwarding.
// Public ports, parameters, protocol and externally visible cycle counts are unchanged.
`timescale 1ns / 1ps
// [Rev K.8 - 2026-11-17] Registered-slot head read removes CAM from speculative BRAM addressing. No interface cycle or frame-length change.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : arq_ddr4_wrapper
Description  : Circular Frame-Indexed ARQ Retransmission Memory Wrapper.
               Sniffs and stores outgoing 1912-Byte FSO DATA frames (478 words 
               x 32-bit, including the 4-Byte FSO CRC-32) indexed by TXFN, and 
               re-emits them upon retransmission requests from arq_tx_controller.

               Revision Notes:
               1. Changed 's_axis_tready' to an input port so it monitors the 
                  upstream FIFO handshake in fso_payload.v without creating a 
                  multi-driven net against fifo_data.s_axis_tready.
               2. Separated 'ram_storage' array read/write operations into a 
                  dedicated synchronous 'always @(posedge clk)' block for 
                  clean Block RAM (BRAM) inference.
               3. [Rev 2.0 - 2026-10-27 04:19 KST - Target B3.2 Audit Fix]:
                  Updated terminal word index (LAST_WORD_IDX) from 9'd476 
                  (477 words = 1908 Bytes) to 9'd477 (478 words = 1912 Bytes) 
                  in both the Write and Read state machines. Because 
                  fso_payload.v sniffs the stream AFTER fso_crc_32.v (which 
                  appends the 4-Byte CRC-32 as the 478th word per SDA OISL 
                  Figure 2-7 & Figure 2-17), storing and reading all 478 words 
                  ensures the 4-Byte CRC-32 trailer is preserved intact during 
                  ARQ retransmissions.
               4. [Rev 2.5 - 2026-10-29 15:19 KST - Audit Fix R10 & R04]:
                  - [Fix R10]: Added BRAM read clock-enable gating ('rd_ce') coupled 
                    strictly to AXI-Stream output acceptance (m_axis_tvalid && m_axis_tready)
                    so that arbitrary downstream backpressure stalls (arq_ram_stalls.sv) 
                    preserve all 478 words, 0 mismatches, and exact m_axis_tlast alignment.
                  - [Fix R04]: Provided both 'writing_state' and 'is_writing' alias 
                    for full testbench backward compatibility.
               5. [Rev 2.8 - 2026-10-30 11:45 KST - Audit Fix A07 - 16-Slot Associative CAM Mapping]:
                  Added a 16-entry associative tag table ('slot_txfn_tag[0:15]' and 
                  'slot_tag_valid[0:15]') that maps the full 16-bit 'ddr4_addr' (TXFN) 
                  to a free physical BRAM slot on 'ddr4_write_req', looks up the matching 
                  physical slot on 'ddr4_read_req', and frees the slot on 'ddr4_delete_req'.
               6. [Rev 2.9 - 2026-10-30 18:25 KST - Audit Fix B11 - Non-Colliding Read/Write/Delete Tag Guard]:
                  Guarded 'ddr4_delete_req' tag clearing with '(!ddr4_write_req && !ddr4_read_req)'
                  so that a simultaneous read or write operation never corrupts the active 
                  slot tag, working in tandem with arq_tx_controller's 1-cycle deferred 
                  delete queue (arq_ack_retx_shared_address.sv).
               7. [Rev E.1 - 2026-11-14 KST - Registered Retransmission Read Start]:
                  Replaced the serial sixteen-entry CAM priority chain with a
                  balanced lowest-index encoder. Captured the selected read slot
                  before enabling the BRAM read port, adding one clock to the
                  first retransmission word while retaining one accepted word
                  per clock thereafter. The pending read belongs to the active
                  transaction and is cancelled by reset. The frame length, RAM
                  depth, allocation preference, and delete arbitration are unchanged.
                  Verification: local transaction regressions; routed timing pending.
               8. [Rev H.1 - 2026-11-15 KST - Local Associative Tag Write Grants]:
                  Write each tag entry using a local one-hot allocation grant,
                  removing the selected-slot encode/decode round trip from the
                  tag write enable. Preserve the actual allocation priority:
                  existing lowest-index match, direct slot when free, lowest
                  free slot, and direct fallback when full. The registered
                  write/read slot pointers retain their original selection.
                  No register, queue capacity, read latency or visible cycle
                  is added. Unknown-value simulation uses the original encoded
                  selector to retain legacy four-state write semantics.
                  Validation: local G/H state/transaction equivalence and
                  allocation boundaries; routed timing is not yet verified.
               9. [Rev I.1 - 2026-11-15 KST - Non-Cascaded BRAM Mapping Request]:
                  Limit inferred RAM cascade height to one to avoid the long
                  vertical cascade observed in the Candidate H read path.
                  Retain the original memory array, synchronous read/write
                  process, read-start boundary, backpressure and reset behavior.
                  No head-word mirror, prefetch stage or output cycle is added.
                  The attribute requests a physical mapping only. The actual
                  RAM organization, resource use and timing require Vivado
                  synthesis and implementation evidence.
               10. [Rev J.1 - 2026-11-15 KST - Local Stall Isolation]:
                  Read the next requested BRAM address speculatively without
                  the downstream ready signal in the RAM enable. An unreset
                  local hold word and selector preserve the visible output on
                  every original non-read edge, including invalid/reset cycles.
                  Every original rd_ce edge samples RAM freshly, preserving
                  direct-memory initialization and read-first collision behavior.
                  The command boundary, FSM, counters, TLAST, RAM and accepted
                  beats retain their original cycles. No delayed busy signal is
                  introduced. Mapping, extra read activity and the new output
                  mux require synthesis and routed timing review.
===========================================================================
*/

module arq_ddr4_wrapper #(
    parameter DATA_WIDTH    = 32,
    parameter MAX_FRAMES    = 16,
    parameter LAST_WORD_IDX = 9'd477 // 0..477 = 478 words = 1912 Bytes (includes 4B CRC-32)
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Control Signals from arq_tx_controller
    input  wire                  ddr4_write_req,
    input  wire                  ddr4_read_req,
    input  wire                  ddr4_delete_req,
    input  wire [15:0]           ddr4_addr,

    // Passive Sniffer Input (Connected to CRC-32 Output Stream)
    input  wire [DATA_WIDTH-1:0] s_axis_tdata,
    input  wire                  s_axis_tvalid,
    input  wire                  s_axis_tlast,
    input  wire                  s_axis_tready,

    // Retransmit AXI-Stream Output to fso_payload_mux (Path 11)
    output reg  [DATA_WIDTH-1:0] m_axis_tdata,
    output reg                   m_axis_tvalid,
    output reg                   m_axis_tlast,
    input  wire                  m_axis_tready
);

    // 16 Slots x 512 Words x 32-bit = 8192 Words (32 KB Internal Block RAM)
    // [Rev I.1] Preserve the storage contract while limiting physical cascading.
    (* ram_style = "block", cascade_height = 1 *) reg [DATA_WIDTH-1:0] ram_storage [0:8191];

    /*
    ===========================================================================
    [NOTE FOR HARDWARE DDR4 MIG EXPANSION ON ALINX AXKU062 (BANK 44/45/46)]
    When scaling window capacity to 13,377..16,320 frames (~25.6 MB TX Buffer):
      - TX Buffer Physical Base Address : 32'h0000_0000
      - Direct 2KB Slot Byte Address    : {5'd0, ddr4_addr[15:0], 11'd0}
    ===========================================================================
    */

    // [Rev 2.8 / Rev 2.9 - Fix A07 & B11] 16-Slot Associative CAM Table
    reg [15:0] slot_tag_valid;
    reg [15:0] slot_txfn_tag [0:15]; // [Rev K13.1] Native slice CE eliminates 256 D-LUT loads

    wire [15:0] cam_hit_mask;
    wire [15:0] cam_free_mask = ~slot_tag_valid;
    wire        wr_hit_found = |cam_hit_mask;
    wire        wr_free_found = |cam_free_mask;
    wire        rd_hit_found = wr_hit_found;
    wire [3:0]  wr_hit_slot;
    wire [3:0]  wr_free_slot;
    wire [3:0]  rd_hit_slot = wr_hit_slot;

    // [Rev E.1] Evaluate tag matches in parallel. Each reduction selects the
    // lower half first, preserving the original lowest matching/free index.
    function [3:0] lowest_slot16;
        input [15:0] mask;
        reg [7:0] half_mask;
        reg [3:0] quarter_mask;
        reg [1:0] pair_mask;
        begin
            lowest_slot16[3] = !(|mask[7:0]);
            half_mask = lowest_slot16[3] ? mask[15:8] : mask[7:0];
            lowest_slot16[2] = !(|half_mask[3:0]);
            quarter_mask = lowest_slot16[2] ? half_mask[7:4] : half_mask[3:0];
            lowest_slot16[1] = !(|quarter_mask[1:0]);
            pair_mask = lowest_slot16[1] ? quarter_mask[3:2] : quarter_mask[1:0];
            lowest_slot16[0] = !pair_mask[0];
        end
    endfunction

    genvar cam_slot;
    generate
        for (cam_slot = 0; cam_slot < 16; cam_slot = cam_slot + 1) begin : gen_cam_match
            assign cam_hit_mask[cam_slot] = slot_tag_valid[cam_slot] &&
                                           (slot_txfn_tag[cam_slot] == ddr4_addr);
        end
    endgenerate
    assign wr_hit_slot = wr_hit_found ? lowest_slot16(cam_hit_mask) : ddr4_addr[3:0];
    assign wr_free_slot = wr_free_found ? lowest_slot16(cam_free_mask) : ddr4_addr[3:0];

    // [Rev H.1] Actual policy: matching slot first, then direct-free, first-free, fallback.
    wire [3:0] alloc_wr_slot = wr_hit_found ? wr_hit_slot :
                               (!slot_tag_valid[ddr4_addr[3:0]]) ? ddr4_addr[3:0] :
                               wr_free_found ? wr_free_slot : ddr4_addr[3:0];

    wire [3:0] lookup_rd_slot = rd_hit_found ? rd_hit_slot : ddr4_addr[3:0];

    // [Rev H.1] The tag write enable stays in the one-hot domain. The encoded
    // allocation above is still required by write_slot_ptr; it is not decoded
    // again to update the associative table. Direct-free preference is resolved
    // independently of the lowest-free grants.
    wire [15:0] direct_slot_mask;
    wire [15:0] direct_free_mask = direct_slot_mask & cam_free_mask;
    wire direct_free_found = |direct_free_mask;
    wire [15:0] first_hit_mask, first_free_mask;
    wire [15:0] alloc_wr_grant;
    genvar tag_entry;
    generate
        for (tag_entry = 0; tag_entry < 16; tag_entry = tag_entry + 1) begin : gen_local_tag_write
            assign direct_slot_mask[tag_entry] = (ddr4_addr[3:0] == tag_entry);
            if (tag_entry == 0) begin : gen_first
                assign first_hit_mask[tag_entry] = cam_hit_mask[tag_entry];
                assign first_free_mask[tag_entry] = cam_free_mask[tag_entry];
            end else begin : gen_later
                assign first_hit_mask[tag_entry] = cam_hit_mask[tag_entry] &&
                                                   !(|cam_hit_mask[tag_entry-1:0]);
                assign first_free_mask[tag_entry] = cam_free_mask[tag_entry] &&
                                                    !(|cam_free_mask[tag_entry-1:0]);
            end
            wire local_alloc = first_hit_mask[tag_entry] ||
                                (!wr_hit_found &&
                                 (direct_free_mask[tag_entry] ||
                                  (!direct_free_found && first_free_mask[tag_entry]) ||
                                  (!wr_free_found && direct_slot_mask[tag_entry])));
`ifndef SYNTHESIS
            // A partially unknown legacy encoded index performs no array write.
            // Use that exact index in four-state simulation when CAM inputs
            // are unknown, rather than changing X/Z propagation by factoring.
            assign alloc_wr_grant[tag_entry] =
                ((^ddr4_addr === 1'bx) || (^slot_tag_valid === 1'bx) ||
                 (^cam_hit_mask === 1'bx)) ? (alloc_wr_slot == tag_entry) : local_alloc;
`else
            assign alloc_wr_grant[tag_entry] = local_alloc;
`endif
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    slot_tag_valid[tag_entry] <= 1'b0;
                    slot_txfn_tag[tag_entry] <= 16'd0;
                end else begin
                    if (ddr4_delete_req && !ddr4_write_req && !ddr4_read_req &&
                        slot_tag_valid[tag_entry] && (slot_txfn_tag[tag_entry] == ddr4_addr))
                        slot_tag_valid[tag_entry] <= 1'b0;
                    if (ddr4_write_req && alloc_wr_grant[tag_entry]) begin
                        slot_tag_valid[tag_entry] <= 1'b1;
                        slot_txfn_tag[tag_entry] <= ddr4_addr;
                    end
                end
            end
        end
    endgenerate

    reg [3:0] write_slot_ptr;
    reg [8:0] write_word_ptr;
    reg       writing_state;
    wire      is_writing = writing_state;

    reg       reading_state;   // holds command ownership until the accepted final beat
    reg [3:0] read_slot_ptr;
    reg [8:0] read_word_ptr;   // externally consumed word, retained for debug probes

    wire        stream_handshake = s_axis_tvalid && s_axis_tready;
    wire        ram_wr_en        = writing_state && stream_handshake;
    wire [12:0] wr_ram_addr      = {write_slot_ptr, write_word_ptr};

    // Every issued read owns one of four response positions until the sink
    // accepts that word. BRAM sees only a registered slot, word and enable.
    reg [8:0] bram_rd_word_q;
    wire [12:0] bram_rd_addr_q = {read_slot_ptr, bram_rd_word_q};
    reg bram_rd_en_q;
    reg [2:0] reserved_q;
    wire start_read_now = ddr4_read_req && !reading_state;
    wire issue_next = reading_state && (bram_rd_word_q != LAST_WORD_IDX) &&
                      (reserved_q < 3'd4);
    wire output_beat = m_axis_tvalid && m_axis_tready;

    // A single synchronous BRAM read captures this address. Read and write
    // on the same sampling edge have read-first semantics in the RTL model.
    reg [DATA_WIDTH-1:0] ram_read_q;
    reg response_valid_q, response_last_q;
    always @(posedge clk) begin
        if (ram_wr_en) ram_storage[wr_ram_addr] <= s_axis_tdata;
        if (bram_rd_en_q) ram_read_q <= ram_storage[bram_rd_addr_q];
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bram_rd_en_q <= 1'b0;
            bram_rd_word_q <= 9'd0;
            read_slot_ptr <= 4'd0;
            reading_state <= 1'b0;
            read_word_ptr <= 9'd0;
            reserved_q <= 3'd0;
            response_valid_q <= 1'b0;
            response_last_q <= 1'b0;
        end else begin
            bram_rd_en_q <= start_read_now || issue_next;
            response_valid_q <= bram_rd_en_q;
            if (bram_rd_en_q) response_last_q <= (bram_rd_word_q == LAST_WORD_IDX);
            if (start_read_now) begin
                bram_rd_word_q <= 9'd0;
                read_slot_ptr <= lookup_rd_slot;
                reading_state <= 1'b1;
            end else if (issue_next) begin
                bram_rd_word_q <= bram_rd_word_q + 9'd1;
            end
            case ({start_read_now || issue_next, output_beat})
                2'b10: reserved_q <= reserved_q + 3'd1;
                2'b01: reserved_q <= reserved_q - 3'd1;
                default: ;
            endcase
            if (output_beat) begin
                if (m_axis_tlast) begin
                    reading_state <= 1'b0;
                    read_word_ptr <= 9'd0;
                end else read_word_ptr <= read_word_ptr + 9'd1;
            end
        end
    end

    // Response FIFO with registered output. A return bypasses the array
    // directly to the output when it is the next word. During backpressure
    // both TLAST and data at the head remain stable. No array reset is needed.
    (* ram_style = "distributed" *) reg [DATA_WIDTH:0] responses [0:3];
    reg [1:0] response_wr_ptr_q, response_rd_ptr_q;
    reg [2:0] response_count_q;
    wire [1:0] next_response_rd_ptr = response_rd_ptr_q + 2'd1;
    wire [DATA_WIDTH:0] returning_beat = {response_last_q, ram_read_q};
    wire promote_queued = output_beat && (response_count_q > 1);
    wire promote_return = response_valid_q && ((response_count_q == 0) ||
                          (output_beat && (response_count_q == 1)));
    always @(posedge clk) begin
        if (response_valid_q) responses[response_wr_ptr_q] <= returning_beat;
        if (promote_queued)
            m_axis_tdata <= responses[next_response_rd_ptr][DATA_WIDTH-1:0];
        else if (promote_return)
            m_axis_tdata <= ram_read_q;
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            response_wr_ptr_q <= 2'd0;
            response_rd_ptr_q <= 2'd0;
            response_count_q <= 3'd0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast <= 1'b0;
        end else begin
            if (response_valid_q) response_wr_ptr_q <= response_wr_ptr_q + 2'd1;
            if (output_beat) response_rd_ptr_q <= next_response_rd_ptr;
            case ({response_valid_q, output_beat})
                2'b10: begin
                    response_count_q <= response_count_q + 3'd1;
                    m_axis_tvalid <= 1'b1;
                end
                2'b01: begin
                    response_count_q <= response_count_q - 3'd1;
                    m_axis_tvalid <= (response_count_q > 1);
                end
                default: ;
            endcase
            if (promote_queued)
                m_axis_tlast <= responses[next_response_rd_ptr][DATA_WIDTH];
            else if (promote_return)
                m_axis_tlast <= response_last_q;
            else if (output_beat) m_axis_tlast <= 1'b0;
        end
    end

    // Write Sniffer & Associative CAM Tag Manager FSM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            writing_state  <= 1'b0;
            write_slot_ptr <= 4'd0;
            write_word_ptr <= 9'd0;
        end else begin
            // [Rev H.1] Tag updates use the local grants above; transaction
            // ownership and word progress retain their original clock edge.
            if (ddr4_write_req) begin
                writing_state                 <= 1'b1;
                write_slot_ptr                <= alloc_wr_slot;
                write_word_ptr                <= 9'd0;
            end else if (ram_wr_en) begin
                if (s_axis_tlast || (write_word_ptr == LAST_WORD_IDX)) begin
                    writing_state  <= 1'b0;
                    write_word_ptr <= 9'd0;
                end else begin
                    write_word_ptr <= write_word_ptr + 9'd1;
                end
            end
        end
    end

endmodule
