`timescale 1ns / 100ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Align verified MGMT data with the registered unique-delivery decision.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : frame_demultiplexer
Description  : Data Plane Frame Router (1908-Byte / 477-Word Payload).
               Routes verified payloads based on rx_frame_type[1:0]:
               - 2'b00 (IDLE): Routed to idle_discard.v
               - 2'b10 (MGMT): Routed to mgmt_extraction.v
               - 2'b01 (DATA): Routed to arq_rx_reorder_ddr4_wrapper.v

               Module Function & Parameter Basis:
               - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder
                 -> fso_ethernet_deframer -> deframer.
                 * SIM_MODE != 0 (Standalone Simulation Mode, Default = 1):
                   Preserves 100% cycle-identical baseline routing and keeps
                   standalone unit testbenches unaffected when optional Batch 2
                   admission/deferred-NAK ports are left unconnected.
                 * SIM_MODE == 0 (Hardware / Recovery Mode): Forwards atomic
                   word-478 DATA commit metadata ('data_commit_valid',
                   'data_commit_txfn', 'data_commit_has_ab', 'data_commit_seq')
                   to 'u_arq_rx_reorder' and returns synchronous window
                   admission ('reorder_will_accept', 'reorder_is_dup') plus
                   deferred out-of-window NAK handshaking ('reorder_oow_nak_*')
                   to 'arq_rx_controller' with zero added datapath latency.

Revision History:
  - Rev 1.0 (Initial) : 3-way verified payload router (IDLE discard, MGMT
    telemetry extraction, and 16-slot Selective Repeat DATA reorder wrapper).
  - Rev 1.1 (2026-11-12 KST) : [Batch 2 Tahap 5B - Reorder-ACK Admission & Deferred-NAK Wiring]
    Added parameter 'SIM_MODE' (default 1) and structural interconnect ports
    propagating atomic DATA commit metadata and window admission / deferred-NAK
    handshake signals between 'deframer' / 'arq_rx_controller' and
    'u_arq_rx_reorder' without altering the 32-bit 477-word payload datapath.
===========================================================================
*/

module frame_demultiplexer #(
    parameter integer SIM_MODE = 1,
    parameter integer FILTER_MGMT_DUPLICATES = 0
)(
    input  wire        clk,
    input  wire        rst_n,

    // Verified 1908-Byte Payload from deframer_payload
    input  wire [31:0] s_axis_pld_tdata,
    input  wire        s_axis_pld_tvalid,
    input  wire        s_axis_pld_tlast,

    // Header Context & Control Inputs
    input  wire [1:0]  rx_frame_type,
    input  wire [15:0] rx_txfn,
    input  wire        non_data_seq_adv,
    input  wire [15:0] non_data_txfn,
    input  wire        mgmt_extract_enable,

    // Batch 2 Tahap 5B Atomic DATA Commit & Window Admission / Deferred-NAK Ports (SIM_MODE == 0)
    input  wire        data_commit_valid,
    input  wire [15:0] data_commit_txfn,
    input  wire        data_commit_has_ab,
    input  wire [9:0]  data_commit_seq,
    output wire        reorder_will_accept,
    output wire        reorder_is_dup,
    output wire        reorder_oow_nak_valid,
    output wire [15:0] reorder_oow_nak_txfn,
    input  wire        reorder_oow_nak_accept,

    // In-Order 1908-Byte DATA Output to ethernet_frame_reassembly
    output wire [31:0] m_axis_data_tdata,
    output wire        m_axis_data_tvalid,
    output wire        m_axis_data_tlast,
    input  wire        m_axis_data_tready,

    // Extracted MGMT Telemetry Outputs
    output wire [5:0]  mgmt_rx_phy_ts_sec,
    output wire [39:0] mgmt_rx_phy_ts_picosec,
    output wire [5:0]  mgmt_tx_phy_ts_sec,
    output wire [39:0] mgmt_tx_phy_ts_picosec,
    output wire [63:0] mgmt_range_meters,
    output wire [31:0] mgmt_range_ts_sec,
    output wire [39:0] mgmt_range_ts_picosec,
    output wire        mgmt_ts_valid,
    output wire        mgmt_telemetry_valid,

    // Diagnostic Counters
    output wire [15:0] expected_txfn,
    output wire [15:0] idle_frame_cnt,
    output wire [15:0] mgmt_frame_cnt
);

    wire is_idle = (rx_frame_type == 2'b00);
    wire is_data = (rx_frame_type == 2'b01);
    wire is_mgmt = (rx_frame_type == 2'b10);

    // 1. IDLE Frame Termination (2'b00)
    idle_discard u_idle_discard (
        .clk               (clk),
        .rst_n             (rst_n),
        .s_axis_idle_tdata (is_idle ? s_axis_pld_tdata : 32'd0),
        .s_axis_idle_tvalid(s_axis_pld_tvalid && is_idle),
        .s_axis_idle_tlast (s_axis_pld_tlast  && is_idle),
        .idle_frame_cnt    (idle_frame_cnt),
        .idle_byte_cnt     ()
    );

    wire [31:0] mgmt_data;
    wire mgmt_valid, mgmt_last;
    generate
        if (FILTER_MGMT_DUPLICATES) begin : gen_mgmt_gate
            reg [31:0] data_q;
            reg valid_q, last_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    data_q  <= 32'd0;
                    valid_q <= 1'b0;
                    last_q  <= 1'b0;
                end else begin
                    data_q  <= s_axis_pld_tdata;
                    valid_q <= s_axis_pld_tvalid && is_mgmt;
                    last_q  <= s_axis_pld_tlast && is_mgmt;
                end
            end
            assign mgmt_data  = data_q;
            assign mgmt_valid = valid_q && mgmt_extract_enable;
            assign mgmt_last  = last_q && mgmt_extract_enable;
        end else begin : gen_legacy_mgmt
            assign mgmt_data  = is_mgmt ? s_axis_pld_tdata : 32'd0;
            assign mgmt_valid = s_axis_pld_tvalid && is_mgmt;
            assign mgmt_last  = s_axis_pld_tlast && is_mgmt;
        end
    endgenerate

    // 2. MGMT Frame Telemetry Extraction (2'b10)
    mgmt_extraction u_mgmt_extraction (
        .clk                     (clk),
        .rst_n                   (rst_n),
        .s_axis_mgmt_tdata       (mgmt_data),
        .s_axis_mgmt_tvalid      (mgmt_valid),
        .s_axis_mgmt_tlast       (mgmt_last),
        .mgmt_rx_phy_ts_sec      (mgmt_rx_phy_ts_sec),
        .mgmt_rx_phy_ts_picosec  (mgmt_rx_phy_ts_picosec),
        .mgmt_tx_phy_ts_sec      (mgmt_tx_phy_ts_sec),
        .mgmt_tx_phy_ts_picosec  (mgmt_tx_phy_ts_picosec),
        .mgmt_range_meters       (mgmt_range_meters),
        .mgmt_range_ts_sec       (mgmt_range_ts_sec),
        .mgmt_range_ts_picosec   (mgmt_range_ts_picosec),
        .mgmt_ts_valid           (mgmt_ts_valid),
        .mgmt_telemetry_valid    (mgmt_telemetry_valid),
        .mgmt_frame_cnt          (mgmt_frame_cnt)
    );

    // 3. Selective Repeat ARQ Reorder Buffer for DATA Frames (2'b01)
    arq_rx_reorder_ddr4_wrapper #(
        .SIM_MODE               (SIM_MODE)
    ) u_arq_rx_reorder (
        .clk                    (clk),
        .rst_n                  (rst_n),
        .s_axis_data_tdata      (is_data ? s_axis_pld_tdata : 32'd0),
        .s_axis_data_tvalid     (s_axis_pld_tvalid && is_data),
        .s_axis_data_tlast      (s_axis_pld_tlast  && is_data),
        .rx_txfn_in             (rx_txfn),
        .non_data_seq_adv       (non_data_seq_adv),
        .non_data_txfn          (non_data_txfn),
        .data_commit_valid      (data_commit_valid),
        .data_commit_txfn       (data_commit_txfn),
        .data_commit_has_ab     (data_commit_has_ab),
        .data_commit_seq        (data_commit_seq),
        .reorder_will_accept    (reorder_will_accept),
        .reorder_is_dup         (reorder_is_dup),
        .reorder_oow_nak_valid  (reorder_oow_nak_valid),
        .reorder_oow_nak_txfn   (reorder_oow_nak_txfn),
        .reorder_oow_nak_accept (reorder_oow_nak_accept),
        .m_axis_ord_tdata       (m_axis_data_tdata),
        .m_axis_ord_tvalid      (m_axis_data_tvalid),
        .m_axis_ord_tlast       (m_axis_data_tlast),
        .m_axis_ord_tready      (m_axis_data_tready),
        .expected_txfn          (expected_txfn),
        .arq_holdoff_frames_out (),
        .in_order_drained_cnt   (),
        .out_of_order_buffered_cnt(),
        .s_axis_tdata           (32'd0),
        .s_axis_tvalid          (1'b0),
        .s_axis_tlast           (1'b0),
        .s_axis_tready          (),
        .m_axis_tdata           (),
        .m_axis_tvalid          (),
        .m_axis_tlast           (),
        .m_axis_tready          (1'b1)
    );

endmodule
