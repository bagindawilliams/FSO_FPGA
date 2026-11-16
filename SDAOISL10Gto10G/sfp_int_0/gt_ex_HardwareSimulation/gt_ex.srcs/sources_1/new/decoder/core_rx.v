`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: WiComAI Lab, Kookmin University
// Engineer: Williamsyah Baginda Miraj & Giovanni Dwi
// Create Date: 12/28/2025 06:04:20 PM
// Module Name: core_rx
// Description: FEC Reception Core (Demux Preamble -> LPC Dec -> Descrambler -> 
//              FEC_Demux -> RS Header & Payload Decoders).
//
// Module Function & Parameter Basis:
//   - Operates entirely in the continuous 200.0 MHz baseband clock domain
//     (clk_logic) with strictly intra-frame state (zero ARQ session storage).
//   - SIM_MODE : Inherited from SDAOISL10Gto10G_top -> sda_decoder.
//     * SIM_MODE != 1 (Standalone Simulation Mode): Hard-bypasses pipe_flush_req
//       and propagates SIM_MODE to demux_preamble_128 for 100% cycle-identical
//       baseline operation.
//     * SIM_MODE == 0 (Hardware / Recovery Mode): Drives all seven intra-frame
//       sub-modules with a glitch-free registered reset (core_sub_rst_n) when
//       pipe_flush_req is asserted by sda_decoder, clearing residual partial
//       FEC/demux words and dropping link_locked cleanly during link faults
//       without altering RS/LPC GF(2^8) math or adding LUT-driven async resets.
//
// Revision Note:
//   - Updated hierarchy:
//     1) demux_preamble_128
//     2) preamble_sda_decoder
//     3) lpc_dec_top (4 x lpc_dec)
//     4) descrambler
//     5) FEC_Demux (renamed from separator / FEC_separator)
//     6) rs_decoder & rs_decoder_64
//   - Rev 1.1 (2026-11-11 KST) : [Batch 2 Tahap 2B - Explicit SIM_MODE Propagation & Registered Core Flush]
//     Added parameter 'SIM_MODE', input 'pipe_flush_req', and output
//     'core_flush_busy' to connect demux_preamble_128 and flush all transient
//     200 MHz FEC/demux stages cleanly under sda_decoder coordination with
//     zero unconnected ports.
//////////////////////////////////////////////////////////////////////////////////

module core_rx #(
    parameter integer SIM_MODE = 1
)(
    input               clk,
    input               rst_n,
    input               pipe_flush_req,
    output              core_flush_busy,
    input               en,
    input   [127:0]     data_in,      // 128-bit from rx_gth_logic (CDC 3)
    output              header_dv,    // 16 cycles @ 8-bit (16-Byte Decoded Header)
    output  [7:0]       header,
    output              payload_dv,   // 239 cycles @ 64-bit (1912-Byte Decoded Payload)
    output  [63:0]      payload,
    output              link_locked   // Optical Preamble 72-bit lock status
);

    wire core_sub_rst_n;
    wire eff_en;
    wire raw_header_dv;
    wire raw_payload_dv;

    generate
        if (SIM_MODE != 0) begin : gen_sim_core_rx_passthru
            assign core_sub_rst_n  = rst_n;
            assign eff_en          = en;
            assign header_dv       = raw_header_dv;
            assign payload_dv      = raw_payload_dv;
            assign core_flush_busy = 1'b0;
        end else begin : gen_hw_core_rx_flush
            // Registered glitch-free sub-module reset + 2-cycle post-release settle guard
            reg       core_rst_n_reg = 1'b0;
            reg [1:0] core_settle_r  = 2'b00;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    core_rst_n_reg <= 1'b0;
                    core_settle_r  <= 2'b00;
                end else if (pipe_flush_req) begin
                    core_rst_n_reg <= 1'b0;
                    core_settle_r  <= 2'b00;
                end else begin
                    core_rst_n_reg <= 1'b1;
                    core_settle_r  <= {core_settle_r[0], core_rst_n_reg};
                end
            end

            wire flush_active = pipe_flush_req || (!core_rst_n_reg) || (!core_settle_r[1]);

            assign core_sub_rst_n  = core_rst_n_reg;
            assign eff_en          = en && (!flush_active);
            assign header_dv       = raw_header_dv  && (!flush_active);
            assign payload_dv      = raw_payload_dv && (!flush_active);
            assign core_flush_busy = flush_active;
        end
    endgenerate

    // 1. Demux Preamble & LPC Wires
    wire [71:0] preamble_extracted;
    wire        preamble_valid;
    wire [95:0] lpc_data_raw;
    wire        lpc_valid_raw;

    // 2. LPC Decoder -> Descrambler Wires
    wire        lpc_dv;
    wire [63:0] lpc;

    // 3. Descrambler -> FEC_Demux Wires
    wire        descrambler_dv;
    wire [63:0] descrambled_data;

    // 4. FEC_Demux -> RS Decoders Wires
    wire        rs_head_dv;
    wire [7:0]  rs_head;
    wire        rs_load_dv;
    wire [63:0] rs_load;

    // --- 1. INSTANSIASI DEMULTIPLEXER 128-BIT ---
    demux_preamble_128 #(
        .SIM_MODE           (SIM_MODE)
    ) demux_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .cdc_data_in        (data_in),
        .cdc_valid_in       (eff_en),
        .preamble_extracted (preamble_extracted),
        .preamble_valid     (preamble_valid),
        .lpc_data_out       (lpc_data_raw),
        .lpc_valid_out      (lpc_valid_raw)
    );

    // --- 2. INSTANSIASI PREAMBLE SDA DECODER ---
    preamble_sda_decoder preamble_sda_decoder_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .preamble_in        (preamble_extracted),
        .preamble_valid_in  (preamble_valid),
        .link_locked_out    (link_locked)
    );

    // --- 3. INSTANSIASI LPC(24,16) DECODER TOP (96-bit -> 64-bit) ---
    lpc_dec_top lpc_dec_top_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .en                 (lpc_valid_raw),
        .data_in            (lpc_data_raw),
        .flag               (lpc_dv),
        .data_out           (lpc)
    );

    // --- 4. INSTANSIASI PRBS DESCRAMBLER (64-bit, 259 Siklus) ---
    descrambler descrambler_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .en                 (lpc_dv),
        .data_in            (lpc),
        .flag               (descrambler_dv),
        .data_out           (descrambled_data)
    );

    // --- 5. INSTANSIASI FEC_DEMUX (259x64b -> 32x8b Hdr + 255x64b Pld) ---
    FEC_Demux fec_demux_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .en                 (descrambler_dv),
        .data_in            (descrambled_data),
        .header_dv          (rs_head_dv),
        .header             (rs_head),
        .payload_dv         (rs_load_dv),
        .payload            (rs_load)
    );

    // --- 6. INSTANSIASI RS(32,16) HEADER DECODER ---
    rs_decoder #(33) rs_decoder_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .en                 (rs_head_dv),
        .data_in            (rs_head),
        .flag               (raw_header_dv),
        .data_out           (header)
    );

    // --- 7. INSTANSIASI 8xRS(255,239) PAYLOAD DECODER ---
    rs_decoder_64 rs_decoder_64_inst (
        .clk                (clk),
        .rst_n              (core_sub_rst_n),
        .en                 (rs_load_dv),
        .data_in            (rs_load),
        .flag               (raw_payload_dv),
        .data_out           (payload)
    );

endmodule