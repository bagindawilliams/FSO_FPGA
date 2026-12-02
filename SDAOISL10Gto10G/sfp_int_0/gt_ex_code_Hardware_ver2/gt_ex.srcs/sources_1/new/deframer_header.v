`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : deframer_header
Description  : Header Deframer Sub-Top Module.
               Integrates fso_crc_16_checker and header_parser to validate 
               and unpack the 16-Byte SDA OISL Header at 312.5 MHz.

               Module Function & Parameter Basis:
               - SIM_MODE : 1 = Standalone Simulation Mode (direct passthrough
                 of rst_n and header_dv with zero added registers);
                 0 = Hardware / Recovery Mode (gates incoming header_dv
                 immediately on abort_ingress and drives sub-module reset via
                 glitch-free registered hdr_sub_rst_n to clear partial <16-byte
                 header counters without LUT-driven async-reset DRC warnings).

Revision History:
  - Rev 1.0 (Initial) : Integration of fso_crc_16_checker and header_parser.
  - Rev 1.1 (2026-11-11 KST) : [Batch 2 Tahap 1A - Glitch-Free Partial Header Abort]
    Added parameter 'SIM_MODE', input 'abort_ingress', and output
    'hdr_abort_busy' so partial header byte counters reset cleanly to byte 0
    during optical/transceiver recovery without emitting false 'hdr_check_done'
    pulses while keeping 'SIM_MODE != 0' 100% cycle-identical to baseline.
===========================================================================
*/

module deframer_header #(
    parameter integer SIM_MODE = 1
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        abort_ingress,
    input  wire        header_dv,
    input  wire [7:0]  header_in,

    output wire        hdr_abort_busy,
    output wire        hdr_check_done,
    output wire        hdr_crc_ok,
    output wire [15:0] rx_txfn,
    output wire [15:0] rx_rxfn,
    output wire        rx_ack,
    output wire        rx_ack_valid,
    output wire [1:0]  rx_frame_type,
    output wire [39:0] rx_tx_ts,
    output wire [5:0]  rx_tod_sec,
    output wire [2:0]  rx_ts_applies,
    output wire [3:0]  rx_fcch_op,
    output wire [15:0] rx_fcch_pl,
    output wire [15:0] rx_hdr_crc16
);

    wire sub_rst_n;
    wire eff_header_dv;
    wire raw_hdr_check_done;

    generate
        if (SIM_MODE != 0) begin : gen_sim_hdr_passthru
            assign sub_rst_n      = rst_n;
            assign eff_header_dv  = header_dv;
            assign hdr_check_done = raw_hdr_check_done;
            assign hdr_abort_busy = 1'b0;
        end else begin : gen_hw_hdr_abort
            // Glitch-free FF-driven reset release avoids Vivado LUTAR-1 warnings
            reg hdr_sub_rst_n;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    hdr_sub_rst_n <= 1'b0;
                else if (abort_ingress)
                    hdr_sub_rst_n <= 1'b0;
                else
                    hdr_sub_rst_n <= 1'b1;
            end

            assign sub_rst_n      = hdr_sub_rst_n;
            assign eff_header_dv  = header_dv && !abort_ingress && hdr_sub_rst_n;
            assign hdr_check_done = raw_hdr_check_done && !abort_ingress && hdr_sub_rst_n;
            assign hdr_abort_busy = abort_ingress || !hdr_sub_rst_n;
        end
    endgenerate

    fso_crc_16_checker u_crc16_checker (
        .clk            (clk),
        .rst_n          (sub_rst_n),
        .en             (eff_header_dv),
        .data_in        (header_in),
        .hdr_check_done (raw_hdr_check_done),
        .hdr_crc_ok     (hdr_crc_ok),
        .calculated_crc (),
        .received_crc   ()
    );

    header_parser u_header_parser (
        .clk              (clk),
        .rst_n            (sub_rst_n),
        .en               (eff_header_dv),
        .data_in          (header_in),
        .rx_txfn          (rx_txfn),
        .rx_rxfn          (rx_rxfn),
        .rx_ack           (rx_ack),
        .rx_ack_valid     (rx_ack_valid),
        .rx_frame_type    (rx_frame_type),
        .rx_tx_ts         (rx_tx_ts),
        .rx_tod_sec       (rx_tod_sec),
        .rx_ts_applies    (rx_ts_applies),
        .rx_fcch_op       (rx_fcch_op),
        .rx_fcch_pl       (rx_fcch_pl),
        .rx_hdr_crc16     (rx_hdr_crc16),
        .hdr_parsed_valid ()
    );

endmodule