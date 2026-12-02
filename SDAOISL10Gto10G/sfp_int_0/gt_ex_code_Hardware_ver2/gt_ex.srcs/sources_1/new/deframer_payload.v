`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : deframer_payload
Description  : Payload Deframer Sub-Top Module.
               Wraps fso_crc_32_checker to validate the 1912-Byte Payload, 
               strip the 4-Byte CRC-32 trailer, and forward the 1908-Byte 
               verified payload to the Frame Demultiplexer.

               Module Function & Parameter Basis:
               - SIM_MODE : Propagates system mode (1 = Standalone Simulation
                 baseline bypass; 0 = Hardware / Recovery Mode) to
                 u_crc32_checker and routes atomic commit/drain metadata and
                 pld_drain_busy status to the parent deframer module.

Revision History:
  - Rev 1.0 (Initial) : Structural sub-top wrapper around fso_crc_32_checker.
  - Rev 1.1 (2026-11-11 KST) : [Batch 2 Tahap 1A - Explicit Capture Abort & Atomic Metadata Wiring]
    Added parameter 'SIM_MODE', inputs 'abort_capture' and 'rx_frame_type',
    and outputs 'commit_hdr_ok', 'commit_txfn', 'commit_ftype', 'drain_txfn',
    'drain_ftype', and 'pld_drain_busy' to connect u_crc32_checker with zero
    unconnected control ports.
===========================================================================
*/

module deframer_payload #(
    parameter integer SIM_MODE = 1
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        abort_capture,
    input  wire        payload_dv,
    input  wire [31:0] payload_in,
    input  wire        hdr_crc_ok,
    input  wire [15:0] rx_txfn,
    input  wire [1:0]  rx_frame_type,

    output wire        pld_check_done,
    output wire        pld_crc_ok,
    output wire        commit_hdr_ok,
    output wire [15:0] commit_txfn,
    output wire [1:0]  commit_ftype,
    output wire [15:0] drain_txfn,
    output wire [1:0]  drain_ftype,
    output wire        pld_drain_busy,
    output wire [31:0] m_axis_pld_tdata,
    output wire        m_axis_pld_tvalid,
    output wire        m_axis_pld_tlast
);

    fso_crc_32_checker #(
        .SIM_LEGACY_COMPAT (0),
        .SIM_MODE          (SIM_MODE)
    ) u_crc32_checker (
        .clk               (clk),
        .rst_n             (rst_n),
        .abort_capture     (abort_capture),
        .payload_dv        (payload_dv),
        .payload_in        (payload_in),
        .hdr_crc_ok        (hdr_crc_ok),
        .rx_txfn           (rx_txfn),
        .rx_frame_type     (rx_frame_type),
        .pld_check_done    (pld_check_done),
        .pld_crc_ok        (pld_crc_ok),
        .calculated_crc32  (),
        .received_crc32    (),
        .commit_hdr_ok     (commit_hdr_ok),
        .commit_txfn       (commit_txfn),
        .commit_ftype      (commit_ftype),
        .drain_txfn        (drain_txfn),
        .drain_ftype       (drain_ftype),
        .pld_drain_busy    (pld_drain_busy),
        .m_axis_pld_tdata  (m_axis_pld_tdata),
        .m_axis_pld_tvalid (m_axis_pld_tvalid),
        .m_axis_pld_tlast  (m_axis_pld_tlast)
    );

endmodule