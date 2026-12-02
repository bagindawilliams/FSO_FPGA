`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Normalize START and qualify TERM or atomic abort.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : xgmii_rx_parser
Description  : 32-bit IEEE 802.3ae XGMII Receive Frame Delimiter Parser.
               Detects the XGMII Start control character (/S/ = 0xFB on Lane 0)
               and Terminate control character (/T/ = 0xFD on any lane) to 
               convert raw XGMII words into an AXI-Stream frame.

               Revision Notes:
               - Preserved original XGMII /S/ (0xFB) and /T/ (0xFD) detection
                 state machine.
               - Standardized port interface (clk, rst_n, xgmii_rxd, xgmii_rxc,
                 m_axis_tdata, m_axis_tvalid, m_axis_tlast) to match 
                 eth_rx_front_end_top.v without port mismatch errors.
- Rev 2.3 (2026-10-29 12:39 KST) : [Audit Fix F04 - Partial Terminal Word Preservation]
    Preserved 100% of original ports and lookahead architecture. When Terminate (/T/)
    occurs in lane 1, 2, or 3 (xgmii_rxc != 4'b0000 && xgmii_rxc[0] == 1'b0), the 1..3
    valid Ethernet data bytes preceding /T/ are now flushed on the next cycle with 
    m_axis_tlast = 1'b1 instead of being discarded.
- Rev 2.5 (2026-10-29 16:42 KST) : [Audit Fix R12 - Exact Valid Byte Count Sideband]
    Added 'm_axis_tkeep_bytes [2:0]' output (1..4 valid bytes per beat) so downstream 
    eth_preamble_remover and packaging_and_segmentation track exact byte lengths for 
    non-multiple-of-4 Ethernet packets (e.g., 65B, 66B, 67B, 1518B, 1901B).
===========================================================================
*/

module xgmii_rx_parser #(
    parameter MIN_FRAME_BYTES = 64,
    parameter NORMALIZE_START_LANES = 1
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] xgmii_rxd,
    input  wire [3:0]  xgmii_rxc,
    output reg  [31:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    output reg         m_axis_tlast,
    output reg  [2:0]  m_axis_tkeep_bytes,
    output reg         m_axis_tuser_bad
);
    wire [31:0] rxd;
    wire [3:0] rxc;

    // The configured 32-bit PCS normally presents START on lane 0. This
    // aligner also accepts raw byte-packed START after idle on lanes 1..3.
    generate
        if (NORMALIZE_START_LANES != 0) begin : gen_align
            reg [1:0] start_lane;
            reg [31:0] raw_data_q, aligned_data_q;
            reg [3:0] raw_ctrl_q, aligned_ctrl_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    start_lane <= 2'd0;
                    raw_data_q <= 32'h0707_0707;
                    raw_ctrl_q <= 4'hf;
                    aligned_data_q <= 32'h0707_0707;
                    aligned_ctrl_q <= 4'hf;
                end else begin
                    raw_data_q <= xgmii_rxd;
                    raw_ctrl_q <= xgmii_rxc;
                    case (start_lane)
                        2'd0: begin
                            aligned_data_q <= raw_data_q;
                            aligned_ctrl_q <= raw_ctrl_q;
                        end
                        2'd1: begin
                            aligned_data_q <= {xgmii_rxd[7:0], raw_data_q[31:8]};
                            aligned_ctrl_q <= {xgmii_rxc[0], raw_ctrl_q[3:1]};
                        end
                        2'd2: begin
                            aligned_data_q <= {xgmii_rxd[15:0], raw_data_q[31:16]};
                            aligned_ctrl_q <= {xgmii_rxc[1:0], raw_ctrl_q[3:2]};
                        end
                        2'd3: begin
                            aligned_data_q <= {xgmii_rxd[23:0], raw_data_q[31:24]};
                            aligned_ctrl_q <= {xgmii_rxc[2:0], raw_ctrl_q[3]};
                        end
                    endcase
                    case (xgmii_rxc)
                        4'b0001: if (xgmii_rxd[7:0] == 8'hfb) start_lane <= 2'd0;
                        4'b0011: if (xgmii_rxd[15:0] == 16'hfb07) start_lane <= 2'd1;
                        4'b0111: if (xgmii_rxd[23:0] == 24'hfb0707) start_lane <= 2'd2;
                        4'b1111: if (xgmii_rxd == 32'hfb070707) start_lane <= 2'd3;
                        default: begin end
                    endcase
                end
            end
            assign rxd = aligned_data_q;
            assign rxc = aligned_ctrl_q;
        end else begin : gen_lane0
            assign rxd = xgmii_rxd;
            assign rxc = xgmii_rxc;
        end
    endgenerate

    localparam [15:0] MIN_STREAM_BYTES = MIN_FRAME_BYTES + 8;
    reg in_frame;
    reg [15:0] frame_bytes;
    reg [31:0] prev_data;
    reg flush_tail_pending;
    reg [31:0] tail_data_reg;
    reg [2:0] tail_bytes_reg;

    wire is_start_word = (rxc == 4'b0001) && (rxd[7:0] == 8'hfb);
    wire term0 = (rxc == 4'b1111) && (rxd == 32'h070707fd);
    wire term1 = (rxc == 4'b1110) && (rxd[31:8] == 24'h0707fd);
    wire term2 = (rxc == 4'b1100) && (rxd[31:16] == 16'h07fd);
    wire term3 = (rxc == 4'b1000) && (rxd[31:24] == 8'hfd);
    wire legal_term = term0 || term1 || term2 || term3;
    wire [2:0] tail_bytes = {1'b0, term2 || term3, term1 || term3};
    wire minimum_met = (frame_bytes >= MIN_STREAM_BYTES) ||
                       (frame_bytes + {13'd0, tail_bytes} >= MIN_STREAM_BYTES);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in_frame           <= 1'b0;
            frame_bytes        <= 16'd0;
            prev_data          <= 32'd0;
            flush_tail_pending <= 1'b0;
            tail_data_reg      <= 32'd0;
            tail_bytes_reg     <= 3'd4;
            m_axis_tdata       <= 32'd0;
            m_axis_tvalid      <= 1'b0;
            m_axis_tlast       <= 1'b0;
            m_axis_tkeep_bytes <= 3'd4;
            m_axis_tuser_bad   <= 1'b0;
        end else begin
            m_axis_tvalid      <= 1'b0;
            m_axis_tlast       <= 1'b0;
            m_axis_tkeep_bytes <= 3'd4;
            m_axis_tuser_bad   <= 1'b0;
            flush_tail_pending <= 1'b0;

            if (flush_tail_pending) begin
                m_axis_tdata       <= tail_data_reg;
                m_axis_tvalid      <= 1'b1;
                m_axis_tlast       <= 1'b1;
                m_axis_tkeep_bytes <= tail_bytes_reg;
            end

            if (in_frame) begin
                m_axis_tdata  <= prev_data;
                m_axis_tvalid <= 1'b1;
                if (rxc == 4'b0000) begin
                    prev_data <= rxd;
                    if (frame_bytes < MIN_STREAM_BYTES)
                        frame_bytes <= frame_bytes + 16'd4;
                end else begin
                    in_frame <= 1'b0;
                    if (legal_term && minimum_met && !term0) begin
                        flush_tail_pending <= 1'b1;
                        tail_data_reg <= {
                            term3 ? rxd[23:16] : 8'd0,
                            (term2 || term3) ? rxd[15:8] : 8'd0,
                            rxd[7:0]
                        };
                        tail_bytes_reg <= tail_bytes;
                    end else begin
                        m_axis_tlast <= 1'b1;
                        m_axis_tuser_bad <= !legal_term || !minimum_met;
                    end
                end
            end

            // A new START can simultaneously close a truncated frame.
            if (is_start_word) begin
                in_frame    <= 1'b1;
                frame_bytes <= 16'd4;
                prev_data   <= {rxd[31:8], 8'h55};
            end
        end
    end
endmodule
