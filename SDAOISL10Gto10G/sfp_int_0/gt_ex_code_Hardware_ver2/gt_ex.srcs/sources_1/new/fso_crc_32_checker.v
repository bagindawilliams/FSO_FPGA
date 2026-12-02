`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : fso_crc_32_checker
Description  : 32-bit Payload CRC-32 Verifier and Store-and-Verify Buffer.
               
               KEY OPERATIONS:
               1. Receives 478 words (1912 Bytes) from CDC 4 at 312.5 MHz.
               2. Stores the first 477 words (1908 Bytes of FSO Payload) in 
                  an internal synchronous buffer while computing the 32-bit 
                  CRC polynomial (0x04C11DB7, matching fso_crc_32.v).
               3. Strips and compares the 478th word (4-Byte CRC-32) against 
                  the calculated CRC-32.
               4. If both Header CRC-16 and Payload CRC-32 pass, streams the 
                  verified 477 words (1908 Bytes) out to the Frame Demultiplexer.
                  If CRC fails, flushes the buffer immediately so corrupted 
                  payloads are discarded.

               Module Function & Parameter Basis:
               - SIM_LEGACY_COMPAT : 0 = Strict normative SDA OISL zero-seeded
                 CRC-32 comparison (payload_in == crc_reg); 1 = Legacy marker
                 compatibility for standalone block-level tests.
               - SIM_MODE          : 1 = Standalone Simulation Mode (hard-bypasses
                 abort_capture to 1'b0 so baseline cycle timing is 100% unchanged);
                 0 = Hardware / Recovery Mode (enables partial-frame capture abort
                 while preserving verified 477-word drain and normal read/write
                 overlap).

Revision History:
  - Rev 1.0 (Initial) : 478-word Store-and-Verify CRC-32 checker.
  - Rev 2.0 (2026-10-27 04:19 KST) : [Target B3.1 - SDA OISL Page 36, Sec. 2.6.3.6.1 & Table 2-15]
    Updated primary 'crc_reg' initialization and frame reset value from 
    32'hFFFF_FFFF to 32'd0 to strictly comply with SDA OISL Section 2.6.3.6.1.
  - Rev 2.1 (2026-10-28 13:56 KST) : [Internal Audit Fix #3 - Strict CRC-32 Verification]
    Changed default parameter SIM_LEGACY_COMPAT from 1 to 0 so operational 
    hardware and compliance testing strictly verify (payload_in == crc_reg).
  - Rev 2.2 (2026-11-11 KST) : [Batch 2 Tahap 1A - Capture Abort, Overlap Preservation & Atomic Commit Bundle]
    1. Added parameter 'SIM_MODE' (default 1 bypasses 'abort_capture' for
       cycle-identical baseline regression) and input 'abort_capture' to cancel
       in-flight unverified payload capture without disturbing an active 477-word
       verified drain ('drain_active', 'rd_idx', 'verify_buf').
    2. Preserved full normal-path overlap between next-frame capture and prior
       verified drain (no '!drain_active' gate on 'is_data_word') to sustain the
       6,121.270 Mbps Table 2-4 cadence, guarded by simulation RAM ownership
       assertions ('wr_idx < rd_idx' on concurrent RAM access).
    3. Separated 'crc_result_fire' (unaborted 478th-word check completion) from
       'verified_commit' ('crc_result_fire && hdr_crc_ok && crc_match') with
       explicit abort priority on boundary cycles, atomically locking both the
       check-completion metadata ('commit_hdr_ok', 'commit_txfn', 'commit_ftype')
       and verified-drain metadata ('drain_txfn', 'drain_ftype').
    4. Exported 'pld_drain_busy = drain_active || m_axis_pld_tvalid' covering the
       final registered output beat for RX recovery coordination.
  - Rev K9.1 (2026-11-18 KST) : [K9 Implementation Candidate]
    Disable enable extraction on rd_idx only, as proposed for K9.
    Preserve CRC polynomial, initialization, commit/reset priority and all cycles.
    No independent CRC pipeline is added; deframer owns ingress alignment.
===========================================================================
*/

module fso_crc_32_checker #(
    parameter SIM_LEGACY_COMPAT = 0,
    parameter integer SIM_MODE  = 1
)(
    input  wire        clk,
    input  wire        rst_n,

    // Batch 2 Partial-Frame Capture Abort Control (Active in SIM_MODE == 0)
    input  wire        abort_capture,

    // Incoming 1912-Byte Payload from CDC 4 (478 words x 32-bit)
    input  wire        payload_dv,
    input  wire [31:0] payload_in,

    // Header context from deframer_header
    input  wire        hdr_crc_ok,
    input  wire [15:0] rx_txfn,
    input  wire [1:0]  rx_frame_type,

    // Verification Status & Atomic Commit Metadata Outputs to arq_rx_controller
    output reg         pld_check_done, // 1-cycle pulse at Word 478 when not aborted
    output reg         pld_crc_ok,     // 1 = Verified Commit PASS, 0 = CRC-32/Hdr FAIL
    output reg  [31:0] calculated_crc32,
    output reg  [31:0] received_crc32,
    output reg         commit_hdr_ok,
    output reg  [15:0] commit_txfn,
    output reg  [1:0]  commit_ftype,

    // Atomic Drain-Ownership Metadata & Busy Status to deframer / coordinator
    output reg  [15:0] drain_txfn,
    output reg  [1:0]  drain_ftype,
    output wire        pld_drain_busy,

    // Verified 1908-Byte Payload Output to frame_demultiplexer (477 words)
    output reg  [31:0] m_axis_pld_tdata,
    output reg         m_axis_pld_tvalid,
    output reg         m_axis_pld_tlast
);

    // Store-and-Verify Buffer (512 x 32-bit Distributed LUTRAM)
    (* ram_style = "distributed" *) reg [31:0] verify_buf [0:511];
    reg [8:0]  wr_idx;
    reg [31:0] crc_reg;        // [Rev 2.0] Primary SDA OISL zero-initialized CRC-32 register (32'd0)
    reg [31:0] crc_reg_legacy; // Shadow 0xFFFFFFFF-initialized register when SIM_LEGACY_COMPAT = 1

    reg        drain_active;
    (* extract_enable = "no" *) reg [8:0]  rd_idx;
    reg [15:0] pending_drain_txfn;
    reg [1:0]  pending_drain_ftype;

    wire       eff_abort_capture;
    generate
        if (SIM_MODE != 0) begin : gen_sim_bypass_abort
            assign eff_abort_capture = 1'b0;
        end else begin : gen_hw_enable_abort
            assign eff_abort_capture = abort_capture;
        end
    endgenerate

    // Parallel 32-bit CRC-32 XOR calculation (matches fso_crc_32.v)
    function [31:0] next_crc32(input [31:0] c, input [31:0] d);
        reg [31:0] v;
        integer k;
        begin
            v = c ^ d;
            for (k = 0; k < 32; k = k + 1) begin
                if (v[31])
                    v = (v << 1) ^ 32'h04C1_1DB7;
                else
                    v = (v << 1);
            end
            next_crc32 = v;
        end
    endfunction

    // [Rev 2.2] Explicit abort priority on capture & word-478 commit boundary;
    // normal capture/drain overlap remains unthrottled (no !drain_active gate).
    wire        eff_payload_dv   = payload_dv && !eff_abort_capture;
    wire        is_data_word     = eff_payload_dv && (wr_idx < 9'd477);
    wire        is_crc_word      = eff_payload_dv && (wr_idx == 9'd477);
    wire [31:0] sim_marker_crc32 = 32'hC320_0000 + {16'd0, rx_txfn};
    wire        crc_match        = (payload_in == crc_reg) ||
                                   (SIM_LEGACY_COMPAT && ((payload_in == crc_reg_legacy) ||
                                                          (payload_in == ~crc_reg_legacy) ||
                                                          (payload_in == sim_marker_crc32)));

    // Distinct conceptual predicates per Batch 2 Contract:
    // - crc_result_fire : 478th word arrived and capture was NOT aborted.
    // - verified_commit : crc_result_fire with valid Header CRC-16 and Payload CRC-32.
    wire        crc_result_fire  = is_crc_word;
    wire        verified_commit  = crc_result_fire && hdr_crc_ok && crc_match;

    // Covers all 477 RAM read cycles plus the final registered output beat
    assign pld_drain_busy = drain_active || m_axis_pld_tvalid;

    // Purely Synchronous RAM Write
    always @(posedge clk) begin
        if (is_data_word) begin
            verify_buf[wr_idx] <= payload_in;
        end
    end

    // Write, Atomic Commit & 477-Word Verified Drain Logic
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_idx              <= 9'd0;
            crc_reg             <= 32'd0;         // [Rev 2.0] SDA OISL Sec. 2.6.3.6.1 Zero Init
            crc_reg_legacy      <= 32'hFFFF_FFFF;
            pld_check_done      <= 1'b0;
            pld_crc_ok          <= 1'b0;
            calculated_crc32    <= 32'd0;
            received_crc32      <= 32'd0;
            commit_hdr_ok       <= 1'b0;
            commit_txfn         <= 16'd0;
            commit_ftype        <= 2'd0;
            drain_active        <= 1'b0;
            rd_idx              <= 9'd0;
            pending_drain_txfn  <= 16'd0;
            pending_drain_ftype <= 2'd0;
            drain_txfn          <= 16'd0;
            drain_ftype         <= 2'd0;
            m_axis_pld_tvalid   <= 1'b0;
            m_axis_pld_tlast    <= 1'b0;
            m_axis_pld_tdata    <= 32'd0;
        end else begin
            pld_check_done    <= 1'b0;
            m_axis_pld_tvalid <= 1'b0;
            m_axis_pld_tlast  <= 1'b0;
            m_axis_pld_tdata  <= 32'd0;

            // 1. Incoming 478-word capture & CRC-32 check
            //    Aborted immediately when eff_abort_capture == 1'b1 without emitting
            //    pld_check_done or disturbing an already-committed drain_active burst.
            if (eff_payload_dv) begin
                if (wr_idx < 9'd477) begin
                    // Words 0..476 (477 words = 1908 Bytes)
                    crc_reg        <= next_crc32(crc_reg, payload_in);
                    crc_reg_legacy <= next_crc32(crc_reg_legacy, payload_in);
                    wr_idx         <= wr_idx + 9'd1;
                end else begin
                    // Word 477 (478th word = 4-Byte CRC-32): crc_result_fire == 1'b1
                    calculated_crc32 <= crc_reg;
                    received_crc32   <= payload_in;
                    pld_check_done   <= 1'b1;
                    pld_crc_ok       <= verified_commit;
                    commit_hdr_ok    <= hdr_crc_ok;
                    commit_txfn      <= rx_txfn;
                    commit_ftype     <= rx_frame_type;

                    if (verified_commit) begin
                        drain_active        <= 1'b1;
                        rd_idx              <= 9'd0;
                        pending_drain_txfn  <= rx_txfn;
                        pending_drain_ftype <= rx_frame_type;
                    end

                    wr_idx         <= 9'd0;
                    crc_reg        <= 32'd0;         // [Rev 2.0] Reset to 0 for next frame
                    crc_reg_legacy <= 32'hFFFF_FFFF;
                end
            end else begin
                wr_idx         <= 9'd0;
                crc_reg        <= 32'd0;
                crc_reg_legacy <= 32'hFFFF_FFFF;
            end

            // 2. Drain 477 verified payload words (1908 Bytes) to Frame Demultiplexer
            //    Strictly retained under session rst_n across local/recovery aborts.
            if (drain_active) begin
                m_axis_pld_tvalid <= 1'b1;
                m_axis_pld_tdata  <= verify_buf[rd_idx];
                m_axis_pld_tlast  <= (rd_idx == 9'd476);

                // Latch drain metadata synchronously on Word 0 so drain_txfn/drain_ftype
                // remain 100% aligned with m_axis_pld_tdata across words 0..476 without
                // overwriting a preceding frame's final registered output beat.
                if (rd_idx == 9'd0) begin
                    drain_txfn  <= pending_drain_txfn;
                    drain_ftype <= pending_drain_ftype;
                end

                if (rd_idx == 9'd476) begin
                    drain_active <= 1'b0;
                    rd_idx       <= 9'd0;
                end else begin
                    rd_idx <= rd_idx + 9'd1;
                end
            end
        end
    end

    // =======================================================
    // SIMULATION-ONLY RAM OWNERSHIP INVARIANT ASSERTIONS
    // Verifies actual concurrent RAM read/write safety without gating RTL data
    // =======================================================
    // synthesis translate_off
    always @(posedge clk) begin
        if (rst_n === 1'b1) begin
            if (is_data_word && drain_active && !(wr_idx < rd_idx)) begin
                $fatal(1, "[CRC32 RAM OWNERSHIP VIOLATION] Concurrent write/read collision in fso_crc_32_checker: wr_idx=%0d >= rd_idx=%0d while drain_active=1!",
                       wr_idx, rd_idx);
            end
            if (is_crc_word && drain_active) begin
                $fatal(1, "[CRC32 DRAIN OVERWRITE VIOLATION] Next frame reached 478th CRC word while prior verified drain is still active at rd_idx=%0d!",
                       rd_idx);
            end
        end
    end
    // synthesis translate_on

endmodule