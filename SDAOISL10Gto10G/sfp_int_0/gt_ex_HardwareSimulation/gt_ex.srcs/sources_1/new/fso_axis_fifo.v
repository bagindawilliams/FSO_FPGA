`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Description  : FSO AXI-Stream Synchronous FIFO.
               Configurable depth. Designed to be instantiated as:
               - fifo_data  (Buffers normal Payload traffic)
               - fifo_idle  (Buffers PRBS Idle traffic)
               - fifo_mgmt  (Buffers Telemetry/PNT traffic)
Revision Notes:
               - Separated the 'mem' array write operation into a dedicated 
                 'always @(posedge clk)' block without asynchronous reset so 
                 Vivado infers Distributed LUTRAM cleanly.
               - Candidate E.1 (2026-11-14 KST): Registered full/empty status
                 is updated from accepted transfers on the same clock edge as
                 occupancy. This removes the occupancy comparator from the
                 combinational valid/ready path without changing capacity,
                 first-word availability, or the full-boundary handshake.
               - Candidate J.1 (2026-11-15 KST): Prepare the first two queued
                 words in local registers, including TLAST. Empty, one-word
                 and two-word simultaneous-transfer bypasses retain the exact
                 first-word and full-boundary handshake. A lockstep lookahead
                 pointer supplies the refill address without a late +2 adder.
                 The original RAM, capacity, pointer arithmetic and unused
                 parameter aliases are unchanged. Unsupported depth/width
                 combinations retain the original asynchronous-read branch.
                 Four-state simulation retains the original read observation
                 after an unknown control event until the next reset.
                 Validation: differential RTL and directed boundary tests;
                 inferred resources and physical timing require Vivado review.
===========================================================================
*/

module fso_axis_fifo #(
    parameter DATA_WIDTH = 32,
    parameter FIFO_DEPTH = 1024,
    parameter ADDR_WIDTH = 10,
    parameter DEPTH      = FIFO_DEPTH,
    parameter PTR_WIDTH  = ADDR_WIDTH
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // AXI-Stream Slave (Write Side)
    input  wire [DATA_WIDTH-1:0] s_axis_tdata,
    input  wire                  s_axis_tvalid,
    input  wire                  s_axis_tlast,
    output wire                  s_axis_tready,

    // AXI-Stream Master (Read Side)
    output wire [DATA_WIDTH-1:0] m_axis_tdata,
    output wire                  m_axis_tvalid,
    output wire                  m_axis_tlast,
    input  wire                  m_axis_tready
);

    (* ram_style = "distributed" *) reg [DATA_WIDTH:0] mem [0:FIFO_DEPTH-1];

    reg [ADDR_WIDTH-1:0] wr_ptr;
    reg [ADDR_WIDTH-1:0] rd_ptr;
    reg [ADDR_WIDTH:0]   count;

    // [Candidate E.1] Status describes the current occupancy, not a delayed
    // observation of it. Boundary predicates use the pre-edge count and the
    // accepted transfer pair below; simultaneous read/write leaves both flags
    // unchanged. DATA, IDLE, and MGMT retain the same cycle-level interface.
    reg full;
    reg empty;

    assign s_axis_tready = !full;
    assign m_axis_tvalid = !empty;

    wire [DATA_WIDTH:0] head_word = mem[rd_ptr];
    // [Rev J.1] Retain head_word as the legacy observation for diagnostic
    // simulation and non-power-of-two parameterizations. In the normal
    // hardware branch it does not drive the public data path.

    wire wr_en = s_axis_tvalid && s_axis_tready;
    wire rd_en = m_axis_tvalid && m_axis_tready;

    // [Rev J.1] Cache storage mirrors existing queue words; it does not add
    // capacity. The specialization follows the original fixed-width pointer
    // wrap and deliberately leaves other depth/address combinations unchanged.
    generate
        if ((ADDR_WIDTH > 0) && (FIFO_DEPTH == (2 ** ADDR_WIDTH))) begin : gen_head_cache
            reg [DATA_WIDTH:0] head_cache_q;
            reg [DATA_WIDTH:0] next_head_cache_q;
            reg [ADDR_WIDTH-1:0] refill_rd_ptr;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    head_cache_q      <= {(DATA_WIDTH+1){1'b0}};
                    next_head_cache_q <= {(DATA_WIDTH+1){1'b0}};
                    // Assignment truncation intentionally matches rd_ptr+2.
                    refill_rd_ptr     <= 2;
                end else begin
                    if (rd_en) begin
                        refill_rd_ptr <= refill_rd_ptr + 1'b1;
                        if (count == 1) begin
                            if (wr_en)
                                head_cache_q <= {s_axis_tlast, s_axis_tdata};
                            else
                                head_cache_q <= {(DATA_WIDTH+1){1'b0}};
                        end else begin
                            head_cache_q <= next_head_cache_q;
                        end
                        if (count >= 3)
                            next_head_cache_q <= mem[refill_rd_ptr];
                        else if ((count == 2) && wr_en)
                            next_head_cache_q <= {s_axis_tlast, s_axis_tdata};
                    end else if (wr_en) begin
                        if (count == 0)
                            head_cache_q <= {s_axis_tlast, s_axis_tdata};
                        else if (count == 1)
                            next_head_cache_q <= {s_axis_tlast, s_axis_tdata};
                    end
                end
            end

`ifndef SYNTHESIS
            // [Rev J.1] Unknown accepted-transfer controls can advance one
            // legacy pointer while the exact case statement holds occupancy.
            // Such diagnostic states are outside the binary cache invariant.
            // Preserve the original four-state memory observation thereafter;
            // this compatibility path is absent from synthesized hardware.
            reg cache_control_tainted;
            wire cache_control_unknown =
                (^{wr_en, rd_en, count, full, empty}) === 1'bx;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    cache_control_tainted <= 1'b0;
                else if (cache_control_unknown)
                    cache_control_tainted <= 1'b1;
            end
            assign m_axis_tdata = (cache_control_tainted || cache_control_unknown) ?
                (m_axis_tvalid ? head_word[DATA_WIDTH-1:0] : {DATA_WIDTH{1'b0}}) :
                head_cache_q[DATA_WIDTH-1:0];
            assign m_axis_tlast = (cache_control_tainted || cache_control_unknown) ?
                (m_axis_tvalid ? head_word[DATA_WIDTH] : 1'b0) : head_cache_q[DATA_WIDTH];
`else
            // The normalized head is zero whenever the reachable FIFO is empty.
            assign m_axis_tdata = head_cache_q[DATA_WIDTH-1:0];
            assign m_axis_tlast = head_cache_q[DATA_WIDTH];
`endif
        end else begin : gen_legacy_head_read
            assign m_axis_tdata = m_axis_tvalid ? head_word[DATA_WIDTH-1:0] : {DATA_WIDTH{1'b0}};
            assign m_axis_tlast = m_axis_tvalid ? head_word[DATA_WIDTH] : 1'b0;
        end
    endgenerate

    // Purely Synchronous RAM Write
    always @(posedge clk) begin
        if (wr_en) begin
            mem[wr_ptr] <= {s_axis_tlast, s_axis_tdata};
        end
    end

    // Pointer and Occupancy Control Logic
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= {ADDR_WIDTH{1'b0}};
            rd_ptr <= {ADDR_WIDTH{1'b0}};
            count  <= {(ADDR_WIDTH+1){1'b0}};
            full   <= 1'b0;
            empty  <= 1'b1;
        end else begin
            if (wr_en) begin
                wr_ptr <= wr_ptr + 1'b1;
            end
            if (rd_en) begin
                rd_ptr <= rd_ptr + 1'b1;
            end
            case ({wr_en, rd_en})
                2'b10: begin
                    count <= count + 1'b1;
                    full  <= (count == (FIFO_DEPTH - 1));
                    empty <= 1'b0;
                end
                2'b01: begin
                    count <= count - 1'b1;
                    full  <= 1'b0;
                    empty <= (count == 1);
                end
                default: begin
                    count <= count;
                    full  <= full;
                    empty <= empty;
                end
            endcase
        end
    end

endmodule