`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Export registered telemetry events at the protocol boundary.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Description  : SDA Encoder Grand Top Module.

Module Function & Parameter Basis:
  - SIM_MODE : Single-switch system mode inherited from SDAOISL10Gto10G_top
    and propagated automatically to ethernet_fso_framer, x_gth_logic,
    x_logic_gth, and error_inject.
    * SIM_MODE == 1 (Standalone Simulation Mode): Hard-bypasses TX recovery
      gating and drain-to-sink logic so baseline Mode 0/1/2 timing and
      scoreboards remain 100% cycle-identical to Rev 3.3.
    * SIM_MODE == 0 (Hardware / Recovery Mode): Retains the 32+4 Gray-coded
      ARQ/Peer feedback FIFOs and u_eth_fso_framer under session rst_n while
      enforcing the 5-point Batch 2 TX Drain-to-Sink & Byte-0 Restart contract:
        1. Drops tx_link_ready immediately on !gth_tx_ready to halt new frame
           launches under the unified tx_launch_accepted contract.
        2. Allows tx0_clk (clk_gth) to recover while keeping physical CDC 1
           inputs closed, draining any already-launched frame to a local sink
           strictly on full handshake (frame_end_accepted = framer_fso_tvalid
           && framer_fso_tready && framer_fso_tlast) until both
           !tx_frame_in_flight and !snapshot_wr_busy are proven.
        3. Executes a 4-phase return-to-zero flush across CDC 1, core_tx,
           mux_gearbox_128, and CDC 2 while holding tx_pipe_xfer_ready = 0 to
           flush gth64b66b_tx elastic pointers.
        4. Pre-arms downstream pipe_xfer_en and tx_pipe_xfer_ready before
           re-opening tx_link_ready so the first post-recovery frame always
           starts cleanly at Byte 0 (72'h77AD5B5843641E2E26).

Revision History:
  - Rev 1.0 (Initial) : SDA Encoder top-level integration.
  - Rev 2.2 (2026-10-28 14:55 KST) : Added 'seg_valid_bytes [10:0]' input port 
    and forwarded it to u_eth_fso_framer for dynamic packet length encapsulation.
  - Rev 2.5 (2026-10-29 16:42 KST) : [Audit Fix R19 - ARQ Feedback CDC Synchronizer]
    Added 2-stage (* ASYNC_REG = "TRUE" *) synchronizer registers (arq_rxfn_sync1/2,
    arq_ack_sync1/2, arq_valid_sync1/2) in the clk_gth domain to safely transfer the
    closed-loop ARQ feedback transaction from the receiver clock domain.
  - Rev 2.7 (2026-10-30 01:55 KST) : [Audit Fix N05 & N06 - Coherent Edge-Qualified CDC & Peer ACK Routing]
    1. [Fix N06]: Upgraded ARQ feedback CDC from independent bit sampling to a 
       3-stage edge-qualified coherent capture: when the synchronized valid signal 
       rises (arq_valid_sync2 && !arq_valid_sync3), the settled 16-bit frame number 
       and ACK bit are atomically latched into 'arq_rxfn_coherent' and 'arq_ack_coherent'
       alongside a 1-cycle 'arq_valid_pulse'.
    2. [Fix N05]: Added optional 'peer_rxfn_in', 'peer_ack_in', and 'peer_ack_valid_in'
       ports with matching coherent CDC synchronization to support independent local 
       and remote peer ARQ feedback paths in u_eth_fso_framer.
  - Rev 2.8 (2026-10-30 11:45 KST) : [Audit Fix A09 & A18 - Toggle-Handshake CDC Event Capture & 14-Bit Metadata]
    1. [Fix A09]: Upgraded the ARQ feedback CDC interface to an Event-Driven Toggle 
       Synchronizer with Source Holding Latches ('src_arq_toggle', 'src_arq_rxfn_hold', 
       'src_arq_ack_hold' triggered on posedge rx_ack_valid_in).
    2. [Fix A18]: Widened 'seg_valid_bytes' port to 14 bits ([13:0]) to match 
       eth_rx_front_end_top.v and ethernet_fso_framer.v with zero width warnings.
  - Rev 2.9 (2026-10-30 18:25 KST) : [Audit Fix B14 - 4-Entry Event Ring Buffer CDC]
    Upgraded the ARQ feedback CDC from a 1-bit toggle to a 4-Entry Event Ring Buffer 
    ('src_arq_rxfn_q[0:3]', 'src_arq_ack_q[0:3]', and 3-bit write pointer 'src_arq_wr_ptr')
    synchronized across 2 (* ASYNC_REG = "TRUE" *) stages into 'clk_gth' and drained 
    sequentially by 'dst_arq_rd_ptr'.
  - Rev 3.0 (2026-10-30 23:35 KST) : [Audit Fix B14 - 16-Entry Gray-Coded Async FIFO & Continuous Read-Pointer Return]
    Expanded the ARQ and Peer feedback CDC queues from 4 entries to 16 entries 
    ('src_arq_rxfn_q[0:15]', 'src_arq_ack_q[0:15]') with 5-bit Gray-coded write and 
    read pointers ('src_arq_wr_gray', 'dst_arq_rd_gray').
  - Rev 3.1 (2026-10-31 14:00 KST) : [Audit Fix OISL-CDC-001 (B14 / D05) - Synchronous Source-Clock 32+4 CDC FIFO & Readiness Handshake]
    1. [Fix OISL-CDC-001 Clocking]: Replaced control-edge clocking ('posedge arq_valid_clean')
       and combinational clock muxing ('src_sync_clk') with true source-clock
       synchronous capture under the explicit contract '1 valid cycle = 1 event'.
    2. [Fix OISL-CDC-001 Capacity & Strict Ordering]: Sized each CDC channel to a 32-Entry
       6-bit Gray-coded Async FIFO backed by a 4-Entry Source Pending Buffer ('arq_pend_*',
       'peer_pend_*') with strict oldest-first priority.
    3. [Fix OISL-CDC-001 Reset Readiness Handshake & Flush Telemetry]: Implemented dual-domain
       post-reset readiness handshaking ('src_local_ready' <-> 'dst_local_ready') and
       persistent non-empty flush counters.
  - Rev 3.2 (2026-11-01 15:49 KST) : [Baseline C02 - Explicit RX Feedback Clock Domain & ARQ Timer Propagation]
    1. Added dedicated 'clk_feedback' input port (connected to rx0_clk at top level)
       and 2-stage per-domain reset synchronizers ('feedback_reset_sync' -> 'feedback_rst_n'
       and 'feedback_dst_reset_sync' -> 'feedback_dst_rst_n') for the 32-entry feedback FIFOs.
    2. Propagated explicit ARQ timer parameters (ARQ_SIM_SCALE_ENABLE, ARQ_HOLDOFF_CFG,
       ARQ_HOLDOFF_MULT, ARQ_MAX_RETX, ARQ_HOLDOFF_TICKS) to u_eth_fso_framer.
  - Rev 3.3 (2026-11-06 17:45 KST) : [Explicit Per-Frame Error Injector Enable Tie-High]
    Connected explicit 'injector_frame_err_en' wire (default 1'b1) to '.frame_err_en'
    on u_error_injector, preserving 100% identical baseline behavior in Mode 0 and
    Mode 1 while allowing frame-boundary channel error gating in Mode 2 simulation.
  - Rev 3.4 (2026-11-11 KST) : [Batch 2 Tahap 3C - 5-Condition TX Drain-to-Sink, Snapshot Proof & Byte-0 Pipe Flush]
    1. Added input 'gth_tx_ready' and output 'tx_pipe_xfer_ready' while keeping
       the 32+4 Gray feedback CDC FIFOs untouched under session 'rst_n'.
    2. Implemented the 6-state 200 MHz TX recovery coordinator paired with a
       'clk_gth' drain-to-sink & snapshot-quiesce handshake ('frame_end_accepted',
       '!tx_frame_in_flight', and '!snapshot_wr_busy') and glitch-free registered
       FEC/gearbox sub-module reset ('tx_fec_sub_rst_n') so interrupted frames
       finish recording all 478 words to ARQ RAM before flushing CDC 1 -> CDC 2.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Use the existing TX-domain reset-release chain for session-scoped
    framer, injector, and quiesce logic. Drive crossing transfer permissions
    from coordinator registers; preserve the retained ARQ state contract.
    Validation: local regression only; Vivado and hardware approval pending.

    [Rev E.1 - 2026-11-14 KST - ETRI Timing Candidate E]
    Insert one hardware-only, same-clock reset distribution stage after the
    existing two-stage TX feedback reset synchronizer. The destination
    feedback FIFO, session framer/ARQ, injector and quiesce logic share the
    additional release cycle. Preserve asynchronous assertion, the retained
    ARQ state across optical-only recovery and simulation-mode timing.
    MAX_FANOUT applies only to the new distribution register. The original
    ASYNC_REG stages, parameters, ports and queue capacities are unchanged.
    Validation: portable reset/transaction regression; routed recovery and
    physical fan-out must be checked in the Candidate E implementation.

    [Rev I.1 - 2026-11-15 KST - ETRI Timing Candidate I]
    Reduce the physical fan-out objective of the existing TX feedback reset
    distribution register from 128 to 32 to target the twelve routed TX
    recovery tails observed in Candidate H. This attribute-only experiment
    preserves the reset equations, asynchronous assertion and release cycle.
    The original ASYNC_REG chain, ports, parameters and protocol are unchanged.
    Validation: Candidate H/I reset regression; physical replication and
    recovery slack require the Candidate I routed implementation report.
===========================================================================
*/

module sda_encoder #(
    parameter SIM_MODE             = 1,
    parameter LOOPBACK_ARQ_DIRECT  = 1,
    parameter ARQ_SIM_SCALE_ENABLE = (SIM_MODE != 0),
    parameter [7:0]  ARQ_HOLDOFF_CFG   = 8'd255,
    parameter integer ARQ_HOLDOFF_MULT = 16,
    parameter [2:0]  ARQ_MAX_RETX      = 3'd5,
    parameter [15:0] ARQ_HOLDOFF_TICKS = 16'd500
)(
    input  wire        clk_feedback, // RX domain: local CRC and peer header feedback
    input  wire        clk_logic,    // 200.0 MHz Source Logic Clock
    input  wire        clk_gth,      // 312.5 / 322.265625 MHz GTH TX Clock
    input  wire        rst_n,

    // Batch 2 Physical TX Readiness & Elastic Streamer Gate (SIM_MODE == 0)
    input  wire        gth_tx_ready,
    output wire        tx_pipe_xfer_ready,

    input  wire [31:0] s_axis_eth_tdata,
    input  wire        s_axis_eth_tvalid,
    input  wire        s_axis_eth_tlast,
    output wire        s_axis_eth_tready,
    input  wire [13:0] seg_valid_bytes,  // [Rev 2.8 - Fix A18] Full 14-bit length metadata

    input  wire        mgmt_trigger_1hz,
    input  wire [5:0]  rx_phy_ts_sec,
    input  wire [39:0] rx_phy_ts_picosec,
    input  wire [5:0]  tx_phy_ts_sec,
    input  wire [39:0] tx_phy_ts_picosec,
    input  wire [63:0] range_meters,
    input  wire [31:0] range_ts_sec,
    input  wire [39:0] range_ts_picosec,
    input  wire        ts_valid,
    input  wire [5:0]  tod_seconds_in, 
    input  wire [3:0]  fcch_opcode,    
    input  wire [15:0] fcch_pl,        

    // Local RX CRC Feedback (or shared loopback feedback)
    input  wire [15:0] rx_rxfn_in,      
    input  wire        rx_ack_in,       
    input  wire        rx_ack_valid_in,

    // Optional Remote Peer Header ACK Feedback
    input  wire [15:0] peer_rxfn_in,
    input  wire        peer_ack_in,
    input  wire        peer_ack_valid_in,

    output wire [31:0] tx_fso_data_out,
    output wire        tx_fso_valid_out,
    output wire [1:0]  telemetry_launch_events,
    output wire        eth_data_error_flag
);

    // =======================================================
    // [Rev 3.1 & Rev 3.2 - Fix OISL-CDC-001] 32-ENTRY GRAY-CODED ASYNC FIFO
    // + 4-ENTRY STRICT-ORDER SOURCE PENDING BUFFER + PER-DOMAIN RESET SYNC
    // Retained strictly under session rst_n across optical/QPLL recoveries!
    // =======================================================
    function [5:0] bin2gray6(input [5:0] b);
        begin
            bin2gray6 = (b >> 1) ^ b;
        end
    endfunction

    // Asynchronous assertion, synchronous release in each feedback clock domain.
    (* ASYNC_REG = "TRUE" *) reg [1:0] feedback_reset_sync, feedback_dst_reset_sync;
    always @(posedge clk_feedback or negedge rst_n)
        if (!rst_n) feedback_reset_sync <= 2'b00;
        else        feedback_reset_sync <= {feedback_reset_sync[0], 1'b1};

    always @(posedge clk_gth or negedge rst_n)
        if (!rst_n) feedback_dst_reset_sync <= 2'b00;
        else        feedback_dst_reset_sync <= {feedback_dst_reset_sync[0], 1'b1};

    wire feedback_rst_n     = feedback_reset_sync[1];
    wire feedback_dst_rst_n;
    // [Rev E.1] Distribute the qualified TX-domain session release locally.
    // Keep all destination feedback and framer consumers in the same epoch.
    // This is a normally timed distribution stage, not an ASYNC_REG stage.
    // [Rev I.1] The value 32 is a physical fan-out objective, not a protocol
    // setting. No reset stage or reset timing is added by this attribute change.
    generate
        if (SIM_MODE == 0) begin : gen_hw_feedback_reset_distribution
            (* MAX_FANOUT = 32 *) reg feedback_dst_rst_n_reg = 1'b0;
            always @(posedge clk_gth or negedge feedback_dst_reset_sync[1]) begin
                if (!feedback_dst_reset_sync[1]) feedback_dst_rst_n_reg <= 1'b0;
                else                            feedback_dst_rst_n_reg <= 1'b1;
            end
            assign feedback_dst_rst_n = feedback_dst_rst_n_reg;
        end else begin : gen_sim_feedback_reset_distribution
            assign feedback_dst_rst_n = feedback_dst_reset_sync[1];
        end
    endgenerate
    // [Rev S2.1] Reuse the existing TX-domain session release for TX consumers.
    wire gth_session_rst_n = (SIM_MODE != 0) ? rst_n : feedback_dst_rst_n;

    wire        arq_valid_clean  = (rx_ack_valid_in === 1'b1);
    wire [15:0] arq_rxfn_clean   = (^rx_rxfn_in === 1'bx) ? 16'd0 : rx_rxfn_in;
    wire        arq_ack_clean    = (rx_ack_in === 1'b1);

    wire        peer_valid_clean = (peer_ack_valid_in === 1'b1);
    wire [15:0] peer_rxfn_clean  = (^peer_rxfn_in === 1'bx) ? 16'd0 : peer_rxfn_in;
    wire        peer_ack_clean   = (peer_ack_in === 1'b1);

    // Dual-Domain Readiness Handshake & Return Gray Read-Pointer Synchronizers
    reg        src_local_ready;
    reg        dst_local_ready;

    (* ASYNC_REG = "TRUE" *) reg src_sees_dst_ready_s1, src_sees_dst_ready_s2;
    (* ASYNC_REG = "TRUE" *) reg dst_sees_src_ready_s1, dst_sees_src_ready_s2;

    wire src_fifo_ready = src_local_ready && src_sees_dst_ready_s2;
    wire dst_fifo_ready = dst_local_ready && dst_sees_src_ready_s2;

    reg [5:0] dst_arq_rd_bin,  dst_arq_rd_gray;
    reg [5:0] dst_peer_rd_bin, dst_peer_rd_gray;

    (* ASYNC_REG = "TRUE" *) reg [5:0] src_arq_rd_gray_s1,  src_arq_rd_gray_s2;
    (* ASYNC_REG = "TRUE" *) reg [5:0] src_peer_rd_gray_s1, src_peer_rd_gray_s2;

    always @(posedge clk_feedback or negedge feedback_rst_n) begin
        if (!feedback_rst_n) begin
            src_local_ready       <= 1'b0;
            src_sees_dst_ready_s1 <= 1'b0;
            src_sees_dst_ready_s2 <= 1'b0;
            src_arq_rd_gray_s1    <= 6'd0;
            src_arq_rd_gray_s2    <= 6'd0;
            src_peer_rd_gray_s1   <= 6'd0;
            src_peer_rd_gray_s2   <= 6'd0;
        end else begin
            src_local_ready       <= 1'b1;
            src_sees_dst_ready_s1 <= dst_local_ready;
            src_sees_dst_ready_s2 <= src_sees_dst_ready_s1;
            src_arq_rd_gray_s1    <= dst_arq_rd_gray;
            src_arq_rd_gray_s2    <= src_arq_rd_gray_s1;
            src_peer_rd_gray_s1   <= dst_peer_rd_gray;
            src_peer_rd_gray_s2   <= src_peer_rd_gray_s1;
        end
    end

    // 1. Source 32-Slot Main Event FIFO + 4-Slot Ordered Pending Buffer (Local RX Feedback)
    reg [5:0]  src_arq_wr_bin;
    reg [5:0]  src_arq_wr_gray;
    reg [15:0] src_arq_rxfn_q [0:31];
    reg        src_arq_ack_q  [0:31];

    reg [15:0] arq_pend_rxfn_q [0:3];
    reg        arq_pend_ack_q  [0:3];
    reg [1:0]  arq_pend_wr_ptr;
    reg [1:0]  arq_pend_rd_ptr;
    reg [2:0]  arq_pend_count;

    reg [15:0] arq_cdc_overflow_cnt;
    reg [15:0] arq_cdc_nonempty_flush_cnt = 16'd0; // Persistent across reset flushes
    integer    q_i;

    // Standard 6-bit Gray-code FIFO Full Comparison (MSBs [5:4] inverted, LSBs [3:0] equal)
    wire       src_arq_full      = !src_fifo_ready ||
                                   (src_arq_wr_gray == {~src_arq_rd_gray_s2[5:4], src_arq_rd_gray_s2[3:0]});
    wire [5:0] src_arq_next_bin  = src_arq_wr_bin + 6'd1;
    wire       arq_had_queued    = (src_arq_wr_gray != src_arq_rd_gray_s2) || (arq_pend_count > 3'd0);

    always @(posedge clk_feedback or negedge feedback_rst_n) begin
        if (!feedback_rst_n) begin
            if (arq_had_queued)
                arq_cdc_nonempty_flush_cnt <= arq_cdc_nonempty_flush_cnt + 16'd1;
            src_arq_wr_bin       <= 6'd0;
            src_arq_wr_gray      <= 6'd0;
            arq_pend_wr_ptr      <= 2'd0;
            arq_pend_rd_ptr      <= 2'd0;
            arq_pend_count       <= 3'd0;
            arq_cdc_overflow_cnt <= 16'd0;
            for (q_i = 0; q_i < 32; q_i = q_i + 1) begin
                src_arq_rxfn_q[q_i] <= 16'd0;
                src_arq_ack_q[q_i]  <= 1'b0;
            end
            for (q_i = 0; q_i < 4; q_i = q_i + 1) begin
                arq_pend_rxfn_q[q_i] <= 16'd0;
                arq_pend_ack_q[q_i]  <= 1'b0;
            end
        end else begin
            // [Rev 3.1 - Fix OISL-CDC-001 Poin 4.1]: Strict Oldest-First Priority
            if (arq_pend_count > 3'd0) begin
                if (!src_arq_full) begin
                    src_arq_rxfn_q[src_arq_wr_bin[4:0]] <= arq_pend_rxfn_q[arq_pend_rd_ptr];
                    src_arq_ack_q[src_arq_wr_bin[4:0]]  <= arq_pend_ack_q[arq_pend_rd_ptr];
                    src_arq_wr_bin                      <= src_arq_next_bin;
                    src_arq_wr_gray                     <= bin2gray6(src_arq_next_bin);
                    arq_pend_rd_ptr                     <= arq_pend_rd_ptr + 2'd1;

                    if (arq_valid_clean) begin
                        arq_pend_rxfn_q[arq_pend_wr_ptr] <= arq_rxfn_clean;
                        arq_pend_ack_q[arq_pend_wr_ptr]  <= arq_ack_clean;
                        arq_pend_wr_ptr                  <= arq_pend_wr_ptr + 2'd1;
                    end else begin
                        arq_pend_count <= arq_pend_count - 3'd1;
                    end
                end else if (arq_valid_clean) begin
                    if (arq_pend_count < 3'd4) begin
                        arq_pend_rxfn_q[arq_pend_wr_ptr] <= arq_rxfn_clean;
                        arq_pend_ack_q[arq_pend_wr_ptr]  <= arq_ack_clean;
                        arq_pend_wr_ptr                  <= arq_pend_wr_ptr + 2'd1;
                        arq_pend_count                   <= arq_pend_count + 3'd1;
                    end else begin
                        arq_cdc_overflow_cnt <= arq_cdc_overflow_cnt + 16'd1;
                    end
                end
            end else if (arq_valid_clean) begin
                if (!src_arq_full) begin
                    src_arq_rxfn_q[src_arq_wr_bin[4:0]] <= arq_rxfn_clean;
                    src_arq_ack_q[src_arq_wr_bin[4:0]]  <= arq_ack_clean;
                    src_arq_wr_bin                      <= src_arq_next_bin;
                    src_arq_wr_gray                     <= bin2gray6(src_arq_next_bin);
                end else begin
                    arq_pend_rxfn_q[arq_pend_wr_ptr] <= arq_rxfn_clean;
                    arq_pend_ack_q[arq_pend_wr_ptr]  <= arq_ack_clean;
                    arq_pend_wr_ptr                  <= arq_pend_wr_ptr + 2'd1;
                    arq_pend_count                   <= 3'd1;
                end
            end
        end
    end

    // 2. Source 32-Slot Main Event FIFO + 4-Slot Ordered Pending Buffer (Remote Peer Header ACK)
    reg [5:0]  src_peer_wr_bin;
    reg [5:0]  src_peer_wr_gray;
    reg [15:0] src_peer_rxfn_q [0:31];
    reg        src_peer_ack_q  [0:31];

    reg [15:0] peer_pend_rxfn_q [0:3];
    reg        peer_pend_ack_q  [0:3];
    reg [1:0]  peer_pend_wr_ptr;
    reg [1:0]  peer_pend_rd_ptr;
    reg [2:0]  peer_pend_count;

    reg [15:0] peer_cdc_overflow_cnt;
    reg [15:0] peer_cdc_nonempty_flush_cnt = 16'd0;
    integer    p_i;

    wire       src_peer_full     = !src_fifo_ready ||
                                   (src_peer_wr_gray == {~src_peer_rd_gray_s2[5:4], src_peer_rd_gray_s2[3:0]});
    wire [5:0] src_peer_next_bin = src_peer_wr_bin + 6'd1;
    wire       peer_had_queued   = (src_peer_wr_gray != src_peer_rd_gray_s2) || (peer_pend_count > 3'd0);

    always @(posedge clk_feedback or negedge feedback_rst_n) begin
        if (!feedback_rst_n) begin
            if (peer_had_queued)
                peer_cdc_nonempty_flush_cnt <= peer_cdc_nonempty_flush_cnt + 16'd1;
            src_peer_wr_bin       <= 6'd0;
            src_peer_wr_gray      <= 6'd0;
            peer_pend_wr_ptr      <= 2'd0;
            peer_pend_rd_ptr      <= 2'd0;
            peer_pend_count       <= 3'd0;
            peer_cdc_overflow_cnt <= 16'd0;
            for (p_i = 0; p_i < 32; p_i = p_i + 1) begin
                src_peer_rxfn_q[p_i] <= 16'd0;
                src_peer_ack_q[p_i]  <= 1'b0;
            end
            for (p_i = 0; p_i < 4; p_i = p_i + 1) begin
                peer_pend_rxfn_q[p_i] <= 16'd0;
                peer_pend_ack_q[p_i]  <= 1'b0;
            end
        end else begin
            if (peer_pend_count > 3'd0) begin
                if (!src_peer_full) begin
                    src_peer_rxfn_q[src_peer_wr_bin[4:0]] <= peer_pend_rxfn_q[peer_pend_rd_ptr];
                    src_peer_ack_q[src_peer_wr_bin[4:0]]  <= peer_pend_ack_q[peer_pend_rd_ptr];
                    src_peer_wr_bin                       <= src_peer_next_bin;
                    src_peer_wr_gray                      <= bin2gray6(src_peer_next_bin);
                    peer_pend_rd_ptr                      <= peer_pend_rd_ptr + 2'd1;

                    if (peer_valid_clean) begin
                        peer_pend_rxfn_q[peer_pend_wr_ptr] <= peer_rxfn_clean;
                        peer_pend_ack_q[peer_pend_wr_ptr]  <= peer_ack_clean;
                        peer_pend_wr_ptr                   <= peer_pend_wr_ptr + 2'd1;
                    end else begin
                        peer_pend_count <= peer_pend_count - 3'd1;
                    end
                end else if (peer_valid_clean) begin
                    if (peer_pend_count < 3'd4) begin
                        peer_pend_rxfn_q[peer_pend_wr_ptr] <= peer_rxfn_clean;
                        peer_pend_ack_q[peer_pend_wr_ptr]  <= peer_ack_clean;
                        peer_pend_wr_ptr                   <= peer_pend_wr_ptr + 2'd1;
                        peer_pend_count                    <= peer_pend_count + 3'd1;
                    end else begin
                        peer_cdc_overflow_cnt <= peer_cdc_overflow_cnt + 16'd1;
                    end
                end
            end else if (peer_valid_clean) begin
                if (!src_peer_full) begin
                    src_peer_rxfn_q[src_peer_wr_bin[4:0]] <= peer_rxfn_clean;
                    src_peer_ack_q[src_peer_wr_bin[4:0]]  <= peer_ack_clean;
                    src_peer_wr_bin                       <= src_peer_next_bin;
                    src_peer_wr_gray                      <= bin2gray6(src_peer_next_bin);
                end else begin
                    peer_pend_rxfn_q[peer_pend_wr_ptr] <= peer_rxfn_clean;
                    peer_pend_ack_q[peer_pend_wr_ptr]  <= peer_ack_clean;
                    peer_pend_wr_ptr                   <= peer_pend_wr_ptr + 2'd1;
                    peer_pend_count                    <= 3'd1;
                end
            end
        end
    end

    // 3. 2-Stage Gray-Pointer Destination Synchronizers & In-Order Drain in clk_gth
    (* ASYNC_REG = "TRUE" *) reg [5:0] arq_wr_gray_s1,  arq_wr_gray_s2;
    (* ASYNC_REG = "TRUE" *) reg [5:0] peer_wr_gray_s1, peer_wr_gray_s2;

    reg [15:0] arq_rxfn_coherent;
    reg        arq_ack_coherent;
    reg        arq_valid_pulse;

    reg [15:0] peer_rxfn_coherent;
    reg        peer_ack_coherent;
    reg        peer_valid_pulse;

    wire       dst_arq_empty    = !dst_fifo_ready || (dst_arq_rd_gray  == arq_wr_gray_s2);
    wire       dst_peer_empty   = !dst_fifo_ready || (dst_peer_rd_gray == peer_wr_gray_s2);
    wire [5:0] dst_arq_next_rd  = dst_arq_rd_bin  + 6'd1;
    wire [5:0] dst_peer_next_rd = dst_peer_rd_bin + 6'd1;

    always @(posedge clk_gth or negedge feedback_dst_rst_n) begin
        if (!feedback_dst_rst_n) begin
            dst_local_ready       <= 1'b0;
            dst_sees_src_ready_s1 <= 1'b0;
            dst_sees_src_ready_s2 <= 1'b0;

            arq_wr_gray_s1        <= 6'd0;
            arq_wr_gray_s2        <= 6'd0;
            dst_arq_rd_bin        <= 6'd0;
            dst_arq_rd_gray       <= 6'd0;
            arq_rxfn_coherent     <= 16'd0;
            arq_ack_coherent      <= 1'b0;
            arq_valid_pulse       <= 1'b0;

            peer_wr_gray_s1       <= 6'd0;
            peer_wr_gray_s2       <= 6'd0;
            dst_peer_rd_bin       <= 6'd0;
            dst_peer_rd_gray      <= 6'd0;
            peer_rxfn_coherent    <= 16'd0;
            peer_ack_coherent     <= 1'b0;
            peer_valid_pulse      <= 1'b0;
        end else begin
            dst_local_ready       <= 1'b1;
            dst_sees_src_ready_s1 <= src_local_ready;
            dst_sees_src_ready_s2 <= dst_sees_src_ready_s1;

            // Synchronize 6-bit Gray write pointers into clk_gth domain
            arq_wr_gray_s1  <= src_arq_wr_gray;
            arq_wr_gray_s2  <= arq_wr_gray_s1;
            peer_wr_gray_s1 <= src_peer_wr_gray;
            peer_wr_gray_s2 <= peer_wr_gray_s1;

            if (!dst_arq_empty) begin
                arq_rxfn_coherent <= src_arq_rxfn_q[dst_arq_rd_bin[4:0]];
                arq_ack_coherent  <= src_arq_ack_q[dst_arq_rd_bin[4:0]];
                arq_valid_pulse   <= 1'b1;
                dst_arq_rd_bin    <= dst_arq_next_rd;
                dst_arq_rd_gray   <= bin2gray6(dst_arq_next_rd);
            end else begin
                arq_valid_pulse   <= 1'b0;
            end

            if (!dst_peer_empty) begin
                peer_rxfn_coherent <= src_peer_rxfn_q[dst_peer_rd_bin[4:0]];
                peer_ack_coherent  <= src_peer_ack_q[dst_peer_rd_bin[4:0]];
                peer_valid_pulse   <= 1'b1;
                dst_peer_rd_bin    <= dst_peer_next_rd;
                dst_peer_rd_gray   <= bin2gray6(dst_peer_next_rd);
            end else begin
                peer_valid_pulse   <= 1'b0;
            end
        end
    end

    // =======================================================
    // INTERNAL TX PIPELINE INTERCONNECT & RECOVERY WIRES
    // =======================================================
    wire [7:0]   framer_hdr_tdata; 
    wire         framer_hdr_tvalid;
    wire         framer_hdr_tlast;
    wire         framer_hdr_tready;

    wire [31:0]  framer_fso_tdata;
    wire         framer_fso_tvalid;
    wire         framer_fso_tlast;
    wire         framer_fso_tready;

    wire         tx_frame_in_flight_w;
    wire         snapshot_wr_busy_w;
    wire         tx_link_ready_w;

    wire         cdc1_ready_flag;
    wire         cdc1_header_write_ready;
    wire         cdc1_stage_open, cdc1_header_admit, cdc1_payload_ready, cdc1_stage_pending;
    wire [7:0]   cdc1_stage_header;
    wire [31:0]  cdc1_stage_payload;
    wire         cdc1_en_head_w;
    wire         cdc1_en_load_w;
    wire         cdc1_flush_req_w;
    wire         cdc1_flush_ack_w;
    wire         cdc1_busy_w;

    wire         cdc2_flush_req_w;
    wire         cdc2_flush_ack_w;
    wire         cdc2_busy_w;

    wire         pipe_xfer_en_w;
    wire         tx_fec_sub_rst_n;

    wire         cdc1_hdr_dv;
    wire [7:0]   cdc1_hdr_data;
    wire         cdc1_load_dv;
    wire [63:0]  cdc1_load_data;
    wire         eff_cdc1_hdr_dv;
    wire         eff_cdc1_load_dv;

    wire         fec_valid;
    wire [95:0]  fec_data;

    wire [71:0]  preamble_data;

    wire         gb_valid;
    wire [127:0] gb_data;
    wire [15:0]  gb_keep;
    wire         eff_gb_valid;

    wire         cdc2_valid;
    wire [31:0]  cdc2_data;

    // [Rev 3.3] Explicit per-frame error injector enable (default 1'b1 preserves baseline Mode 0 & Mode 1)
    wire         injector_frame_err_en = 1'b1;

    // =======================================================
    // [Rev 3.4] 5-CONDITION TX DRAIN-TO-SINK & PIPE FLUSH COORDINATOR
    // =======================================================
    generate
        if (SIM_MODE != 0) begin : gen_sim_tx_coord_bypass
            assign tx_link_ready_w    = 1'b1;
            assign cdc1_stage_open    = 1'b1;
            assign framer_hdr_tready  = cdc1_header_admit;
            assign framer_fso_tready  = cdc1_payload_ready;
            assign pipe_xfer_en_w     = 1'b1;
            assign cdc1_flush_req_w   = 1'b0;
            assign cdc2_flush_req_w   = 1'b0;
            assign tx_fec_sub_rst_n   = rst_n;
            assign eff_cdc1_hdr_dv    = cdc1_hdr_dv;
            assign eff_cdc1_load_dv   = cdc1_load_dv;
            assign eff_gb_valid       = gb_valid;
            assign tx_pipe_xfer_ready = 1'b1;
        end else begin : gen_hw_tx_coord_fsm
            // 1. clk_gth (tx0_clk) Drain-to-Sink & Snapshot-Quiesce Handshake
            (* ASYNC_REG = "TRUE" *) reg [1:0] gth_tx_rdy_gth_s  = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] tx_open_gth_s     = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] quiesce_req_gth_s = 2'b00;

            reg       tx_open_cmd_logic   = 1'b0;
            reg       quiesce_req_logic   = 1'b0;
            reg [2:0] quiesce_cnt_gth     = 3'd0;
            reg       framer_quiesced_lvl = 1'b0;
            reg [15:0] sink_drained_frames = 16'd0;

            (* keep = "true", max_fanout = 8 *) wire normal_tx_open_gth = gth_tx_rdy_gth_s[1] && tx_open_gth_s[1];

            // Handshake-based frame end tracking into local sink
            wire frame_end_accepted = framer_fso_tvalid && framer_fso_tready && framer_fso_tlast;

            always @(posedge clk_gth or negedge gth_session_rst_n) begin
                if (!gth_session_rst_n) begin
                    gth_tx_rdy_gth_s    <= 2'b00;
                    tx_open_gth_s       <= 2'b00;
                    quiesce_req_gth_s   <= 2'b00;
                    quiesce_cnt_gth     <= 3'd0;
                    framer_quiesced_lvl <= 1'b0;
                    sink_drained_frames <= 16'd0;
                end else begin
                    gth_tx_rdy_gth_s  <= {gth_tx_rdy_gth_s[0],  gth_tx_ready};
                    tx_open_gth_s     <= {tx_open_gth_s[0],     tx_open_cmd_logic};
                    quiesce_req_gth_s <= {quiesce_req_gth_s[0], quiesce_req_logic};

                    if ((!normal_tx_open_gth) && frame_end_accepted) begin
                        sink_drained_frames <= sink_drained_frames + 16'd1;
                    end

                    // Prove active frame drained AND 478-word RAM snapshot completed!
                    if (!quiesce_req_gth_s[1]) begin
                        quiesce_cnt_gth     <= 3'd0;
                        framer_quiesced_lvl <= 1'b0;
                    end else if (!normal_tx_open_gth &&
                                 !tx_frame_in_flight_w && !snapshot_wr_busy_w &&
                                 !framer_hdr_tvalid    && !framer_fso_tvalid && !cdc1_stage_pending) begin
                        if (quiesce_cnt_gth >= 3'd3) begin
                            framer_quiesced_lvl <= 1'b1;
                        end else begin
                            quiesce_cnt_gth <= quiesce_cnt_gth + 3'd1;
                        end
                    end else begin
                        quiesce_cnt_gth     <= 3'd0;
                        framer_quiesced_lvl <= 1'b0;
                    end
                end
            end

            // When !normal_tx_open_gth: close CDC 1 inputs, halt new launches via
            // tx_link_ready = 0, and provide sink tready ONLY to drain an already
            // in-flight frame so its 478-word snapshot completes cleanly!
            assign tx_link_ready_w   = normal_tx_open_gth;
            assign cdc1_stage_open   = normal_tx_open_gth;
            assign framer_hdr_tready = normal_tx_open_gth ? cdc1_header_admit : tx_frame_in_flight_w;
            assign framer_fso_tready = normal_tx_open_gth ? cdc1_payload_ready : tx_frame_in_flight_w;

            // 2. clk_logic (200 MHz) Glitch-Free FEC Sub-Module Reset & Coordinator FSM
            (* ASYNC_REG = "TRUE" *) reg [1:0] gth_tx_rdy_logic_s = 2'b00;
            (* ASYNC_REG = "TRUE" *) reg [1:0] framer_quiesced_s  = 2'b00;

            always @(posedge clk_logic or negedge rst_n) begin
                if (!rst_n) begin
                    gth_tx_rdy_logic_s <= 2'b00;
                    framer_quiesced_s  <= 2'b00;
                end else begin
                    gth_tx_rdy_logic_s <= {gth_tx_rdy_logic_s[0], gth_tx_ready};
                    framer_quiesced_s  <= {framer_quiesced_s[0],  framer_quiesced_lvl};
                end
            end

            wire phy_tx_up_sync       = gth_tx_rdy_logic_s[1];
            wire framer_quiesced_sync = framer_quiesced_s[1];

            reg       fec_flush_reg  = 1'b1;
            reg       fec_rst_n_reg  = 1'b0;
            reg [1:0] fec_settle_r   = 2'b00;

            always @(posedge clk_logic or negedge rst_n) begin
                if (!rst_n) begin
                    fec_rst_n_reg <= 1'b0;
                    fec_settle_r  <= 2'b00;
                end else if (fec_flush_reg) begin
                    fec_rst_n_reg <= 1'b0;
                    fec_settle_r  <= 2'b00;
                end else begin
                    fec_rst_n_reg <= 1'b1;
                    fec_settle_r  <= {fec_settle_r[0], fec_rst_n_reg};
                end
            end

            wire fec_flush_busy_w = fec_flush_reg || (!fec_rst_n_reg) || (!fec_settle_r[1]);

            localparam [2:0] TXC_WAIT_LINK  = 3'd0;
            localparam [2:0] TXC_WAIT_DRAIN = 3'd1;
            localparam [2:0] TXC_FLUSH_REQ  = 3'd2;
            localparam [2:0] TXC_FLUSH_RTZ  = 3'd3;
            localparam [2:0] TXC_ARM_PIPE   = 3'd4;
            localparam [2:0] TXC_ACTIVE     = 3'd5;

            reg [2:0] txc_state        = TXC_WAIT_LINK;
            reg [4:0] link_qual_cnt    = 5'd0;
            reg [3:0] arm_pipe_cnt     = 4'd0;
            reg       flush_req_reg    = 1'b0;
            reg       pipe_xfer_en_reg = 1'b0;
            reg       tx_pipe_rdy_reg  = 1'b0;

            always @(posedge clk_logic or negedge rst_n) begin
                if (!rst_n) begin
                    txc_state         <= TXC_WAIT_LINK;
                    link_qual_cnt     <= 5'd0;
                    arm_pipe_cnt      <= 4'd0;
                    flush_req_reg     <= 1'b0;
                    fec_flush_reg     <= 1'b1;
                    pipe_xfer_en_reg  <= 1'b0;
                    tx_pipe_rdy_reg   <= 1'b0;
                    tx_open_cmd_logic <= 1'b0;
                    quiesce_req_logic <= 1'b0;
                end else begin
                    case (txc_state)
                        TXC_WAIT_LINK: begin
                            tx_open_cmd_logic <= 1'b0;
                            pipe_xfer_en_reg  <= 1'b0;
                            tx_pipe_rdy_reg   <= 1'b0;
                            flush_req_reg     <= 1'b0;
                            fec_flush_reg     <= 1'b1;
                            quiesce_req_logic <= 1'b0;
                            arm_pipe_cnt      <= 4'd0;

                            // Wait for tx0_clk / gth_tx_ready to settle for 16 cycles
                            if (!phy_tx_up_sync) begin
                                link_qual_cnt <= 5'd0;
                            end else if (!cdc1_flush_ack_w && !cdc2_flush_ack_w && !framer_quiesced_sync) begin
                                if (link_qual_cnt >= 5'd15) begin
                                    link_qual_cnt     <= 5'd0;
                                    quiesce_req_logic <= 1'b1;
                                    txc_state         <= TXC_WAIT_DRAIN;
                                end else begin
                                    link_qual_cnt     <= link_qual_cnt + 5'd1;
                                end
                            end
                        end

                        TXC_WAIT_DRAIN: begin
                            // Wait for clk_gth to prove any active frame finished frame_end_accepted
                            // into local sink AND all 478 snapshot words committed to ARQ RAM!
                            tx_open_cmd_logic <= 1'b0;
                            pipe_xfer_en_reg  <= 1'b0;
                            tx_pipe_rdy_reg   <= 1'b0;
                            if (!phy_tx_up_sync) begin
                                quiesce_req_logic <= 1'b0;
                                txc_state         <= TXC_WAIT_LINK;
                            end else if (framer_quiesced_sync) begin
                                flush_req_reg <= 1'b1;
                                fec_flush_reg <= 1'b1;
                                txc_state     <= TXC_FLUSH_REQ;
                            end
                        end

                        TXC_FLUSH_REQ: begin
                            // Hold 4-phase flush_req until BOTH CDC 1 and CDC 2 confirm completion
                            tx_open_cmd_logic <= 1'b0;
                            pipe_xfer_en_reg  <= 1'b0;
                            tx_pipe_rdy_reg   <= 1'b0;
                            if (!phy_tx_up_sync) begin
                                flush_req_reg     <= 1'b0;
                                quiesce_req_logic <= 1'b0;
                                txc_state         <= TXC_WAIT_LINK;
                            end else if (cdc1_flush_ack_w && cdc2_flush_ack_w) begin
                                flush_req_reg     <= 1'b0;
                                fec_flush_reg     <= 1'b0;
                                quiesce_req_logic <= 1'b0;
                                txc_state         <= TXC_FLUSH_RTZ;
                            end
                        end

                        TXC_FLUSH_RTZ: begin
                            // Wait for complete 4-phase return-to-zero across CDC 1, FEC, CDC 2 & Quiesce
                            flush_req_reg <= 1'b0;
                            fec_flush_reg <= 1'b0;
                            if (!phy_tx_up_sync) begin
                                txc_state <= TXC_WAIT_LINK;
                            end else if (!cdc1_flush_ack_w && !cdc2_flush_ack_w &&
                                         !cdc1_busy_w && !cdc2_busy_w &&
                                         !fec_flush_busy_w && !framer_quiesced_sync) begin
                                pipe_xfer_en_reg <= 1'b1;
                                tx_pipe_rdy_reg  <= 1'b1;
                                arm_pipe_cnt     <= 4'd0;
                                txc_state        <= TXC_ARM_PIPE;
                            end
                        end

                        TXC_ARM_PIPE: begin
                            // Pre-open CDC 1, CDC 2, and gth64b66b_tx for 8 clk_logic cycles (40 ns)
                            // BEFORE releasing tx_open_cmd_logic so Byte 0 of Frame #1 enters an open pipe!
                            if (!phy_tx_up_sync) begin
                                pipe_xfer_en_reg  <= 1'b0;
                                tx_pipe_rdy_reg   <= 1'b0;
                                tx_open_cmd_logic <= 1'b0;
                                fec_flush_reg     <= 1'b1;
                                txc_state         <= TXC_WAIT_LINK;
                            end else if (arm_pipe_cnt >= 4'd7) begin
                                tx_open_cmd_logic <= 1'b1;
                                txc_state         <= TXC_ACTIVE;
                            end else begin
                                arm_pipe_cnt      <= arm_pipe_cnt + 4'd1;
                            end
                        end

                        TXC_ACTIVE: begin
                            if (!phy_tx_up_sync) begin
                                tx_open_cmd_logic <= 1'b0;
                                pipe_xfer_en_reg  <= 1'b0;
                                tx_pipe_rdy_reg   <= 1'b0;
                                fec_flush_reg     <= 1'b1;
                                link_qual_cnt     <= 5'd0;
                                txc_state         <= TXC_WAIT_LINK;
                            end else begin
                                pipe_xfer_en_reg  <= 1'b1;
                                tx_pipe_rdy_reg   <= 1'b1;
                                tx_open_cmd_logic <= 1'b1;
                            end
                        end

                        default: txc_state <= TXC_WAIT_LINK;
                    endcase
                end
            end

            // [Rev S2.1] Register all exported transfer permissions at their
            // source; destination synchronizers provide the crossing boundary.
            assign pipe_xfer_en_w     = pipe_xfer_en_reg;
            assign cdc1_flush_req_w   = flush_req_reg;
            assign cdc2_flush_req_w   = flush_req_reg;
            assign tx_fec_sub_rst_n   = fec_rst_n_reg;
            assign eff_cdc1_hdr_dv    = cdc1_hdr_dv  && (!fec_flush_busy_w);
            assign eff_cdc1_load_dv   = cdc1_load_dv && (!fec_flush_busy_w);
            assign eff_gb_valid       = gb_valid     && (!fec_flush_busy_w);
            assign tx_pipe_xfer_ready = tx_pipe_rdy_reg;
        end
    endgenerate

    ethernet_fso_framer #(
        .SIM_MODE             (SIM_MODE),
        .LOOPBACK_ARQ_DIRECT  (LOOPBACK_ARQ_DIRECT),
        .ARQ_SIM_SCALE_ENABLE (ARQ_SIM_SCALE_ENABLE),
        .ARQ_HOLDOFF_CFG      (ARQ_HOLDOFF_CFG),
        .ARQ_HOLDOFF_MULT     (ARQ_HOLDOFF_MULT),
        .ARQ_MAX_RETX         (ARQ_MAX_RETX),
        .ARQ_HOLDOFF_TICKS    (ARQ_HOLDOFF_TICKS)
    ) u_eth_fso_framer (
        .clk                 (clk_gth),
        .rst_n               (gth_session_rst_n),
        .tx_link_ready       (tx_link_ready_w),
        .tx_frame_in_flight  (tx_frame_in_flight_w),
        .snapshot_wr_busy    (snapshot_wr_busy_w),
        .s_axis_eth_tdata    (s_axis_eth_tdata),
        .s_axis_eth_tvalid   (s_axis_eth_tvalid),
        .s_axis_eth_tlast    (s_axis_eth_tlast),
        .s_axis_eth_tready   (s_axis_eth_tready),
        .seg_valid_bytes     (seg_valid_bytes),
        .mgmt_trigger_1hz    (mgmt_trigger_1hz),
        .rx_phy_ts_sec       (rx_phy_ts_sec),
        .rx_phy_ts_picosec   (rx_phy_ts_picosec),
        .tx_phy_ts_sec       (tx_phy_ts_sec),
        .tx_phy_ts_picosec   (tx_phy_ts_picosec),
        .range_meters        (range_meters),
        .range_ts_sec        (range_ts_sec),
        .range_ts_picosec    (range_ts_picosec),
        .ts_valid            (ts_valid),
        .tod_seconds_in      (tod_seconds_in),
        .fcch_opcode         (fcch_opcode),
        .fcch_pl             (fcch_pl),
        .rx_rxfn_in          (arq_rxfn_coherent),
        .rx_ack_in           (arq_ack_coherent),
        .rx_ack_valid_in     (arq_valid_pulse),
        .peer_rxfn_in        (peer_rxfn_coherent),
        .peer_ack_in         (peer_ack_coherent),
        .peer_ack_valid_in   (peer_valid_pulse),
        .m_axis_hdr_tdata    (framer_hdr_tdata),
        .m_axis_hdr_tvalid   (framer_hdr_tvalid),
        .m_axis_hdr_tlast    (framer_hdr_tlast),
        .m_axis_hdr_tready   (framer_hdr_tready),
        .m_axis_fso_tdata    (framer_fso_tdata),
        .m_axis_fso_tvalid   (framer_fso_tvalid),
        .m_axis_fso_tlast    (framer_fso_tlast),
        .m_axis_fso_tready   (framer_fso_tready),
        .eth_data_error_flag (eth_data_error_flag),
        .telemetry_launch_events (telemetry_launch_events)
    );

    // DATA/IDLE/MGMT/RETX all cross this local registered credit boundary.
    // When link ownership is revoked, the original coordinator drains the
    // framer/snapshot to its sink. The next epoch must start with empty queues.
    k9_cdc1_ingress u_cdc1_ingress (
        .clk(clk_gth), .rst_n(gth_session_rst_n), .epoch_open(cdc1_stage_open),
        .header_byte(framer_hdr_tdata), .header_valid(framer_hdr_tvalid),
        .header_admit(cdc1_header_admit), .payload_word(framer_fso_tdata),
        .payload_valid(framer_fso_tvalid), .payload_ready(cdc1_payload_ready),
        .head_out(cdc1_stage_header), .head_valid(cdc1_en_head_w), .head_ready(cdc1_header_write_ready),
        .load_out(cdc1_stage_payload), .load_valid(cdc1_en_load_w), .load_ready(cdc1_ready_flag),
        .pending(cdc1_stage_pending)
    );

    x_gth_logic #(
        .SIM_MODE            (SIM_MODE)
    ) u_cdc_tx_1 (
        .clk_gth             (clk_gth),
        .clk_logic           (clk_logic),
        .rst_n               (rst_n),
        .pipe_xfer_en        (pipe_xfer_en_w),
        .flush_req           (cdc1_flush_req_w),
        .flush_ack           (cdc1_flush_ack_w),
        .cdc1_busy           (cdc1_busy_w),
        .en_head             (cdc1_en_head_w),
        .en_load             (cdc1_en_load_w),
        .header_in           (cdc1_stage_header), 
        .payload_in          (cdc1_stage_payload),
        .cdc_ready           (cdc1_ready_flag),
        .header_write_ready  (cdc1_header_write_ready),
        .header_dv           (cdc1_hdr_dv),
        .header              (cdc1_hdr_data),
        .payload_dv          (cdc1_load_dv),
        .payload             (cdc1_load_data)
    );

    core_tx u_encoder_fec (
        .clk                 (clk_logic),
        .rst_n               (tx_fec_sub_rst_n),
        .en_head             (eff_cdc1_hdr_dv),
        .en_load             (eff_cdc1_load_dv),
        .header              (cdc1_hdr_data),
        .payload             (cdc1_load_data),
        .flag                (fec_valid),
        .data_out            (fec_data)
    );

    preamble_gen u_preamble_gen (
        .preamble_out        (preamble_data)
    );

    mux_gearbox_128 u_mux_gearbox (
        .clk                 (clk_logic),
        .rst_n               (tx_fec_sub_rst_n),
        .preamble_data       (preamble_data),
        .lpc_data            (fec_data),
        .lpc_valid           (fec_valid),
        .cdc_data            (gb_data),
        .cdc_valid           (gb_valid),
        .cdc_keep            (gb_keep)
    );

    x_logic_gth #(
        .SIM_MODE            (SIM_MODE)
    ) u_cdc_tx_2 (
        .clk_gth             (clk_gth),
        .clk_logic           (clk_logic),
        .rst_n               (rst_n),
        .pipe_xfer_en        (pipe_xfer_en_w),
        .flush_req           (cdc2_flush_req_w),
        .flush_ack           (cdc2_flush_ack_w),
        .cdc2_busy           (cdc2_busy_w),
        .en                  (1'b1),
        .data_in             (gb_data),
        .data_in_dv          (eff_gb_valid),
        .cdc_keep            (gb_keep),
        .flag                (cdc2_valid),
        .data_out            (cdc2_data)
    );

    error_inject #(
        .SIM_MODE            (SIM_MODE)
    ) u_error_injector (
        .clk                 (clk_gth),
        .rst_n               (gth_session_rst_n),
        .en                  (cdc2_valid),
        .data_in             (cdc2_data),
        .frame_err_en        (injector_frame_err_en),
        .flag                (tx_fso_valid_out),
        .data_out            (tx_fso_data_out)
    );

endmodule

// GTH TX clock only. The header producer is a VALID-only, 16-byte burst.
// header_admit is sampled by the frame scheduler before launch. It cannot
// stop header bytes mid-CRC, so reserve room for the whole burst at launch.
// The native CDC has separate header/payload FIFOs and pairs complete frames
// by their independent 16-byte/478-word commit counters in the read domain.
module k9_cdc1_ingress (
    input wire clk, rst_n, epoch_open,
    input wire [7:0] header_byte,
    input wire header_valid,
    output wire header_admit,
    input wire [31:0] payload_word,
    input wire payload_valid,
    output wire payload_ready,
    output wire [7:0] head_out,
    output wire head_valid,
    input wire head_ready,
    output wire [31:0] load_out,
    output wire load_valid,
    input wire load_ready,
    output wire pending
);
    (* ram_style = "distributed" *) reg [7:0] header_queue [0:15];
    reg [3:0] head_write_ptr, head_read_ptr;
    reg [4:0] header_count;
    reg output_valid_q, skid_valid_q;
    reg [31:0] output_word_q, skid_word_q;

    assign pending = (header_count != 0) || output_valid_q || skid_valid_q;
    assign payload_ready = epoch_open && !skid_valid_q;
    assign header_admit = payload_ready && (header_count == 0);
    assign head_valid = epoch_open && (header_count != 0);
    assign head_out = header_queue[head_read_ptr];
    assign load_valid = epoch_open && output_valid_q;
    assign load_out = output_word_q;

    wire push_head = epoch_open && header_valid;
    wire pop_head = head_valid && head_ready;
    wire push_load = payload_valid && payload_ready;
    wire pop_load = load_valid && load_ready;

    always @(posedge clk) begin
        if (push_head) header_queue[head_write_ptr] <= header_byte;
        if (pop_load && skid_valid_q) output_word_q <= skid_word_q;
        else if (push_load && (!output_valid_q || pop_load)) output_word_q <= payload_word;
        if (push_load && output_valid_q && !pop_load) skid_word_q <= payload_word;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            head_write_ptr <= 0;
            head_read_ptr <= 0;
            header_count <= 0;
            output_valid_q <= 0;
            skid_valid_q <= 0;
        end else if (!epoch_open) begin
            head_write_ptr <= 0;
            head_read_ptr <= 0;
            header_count <= 0;
            output_valid_q <= 0;
            skid_valid_q <= 0;
        end else begin
            if (push_head) head_write_ptr <= head_write_ptr + 1'b1;
            if (pop_head) head_read_ptr <= head_read_ptr + 1'b1;
            case ({push_head,pop_head})
                2'b10: header_count <= header_count + 1'b1;
                2'b01: header_count <= header_count - 1'b1;
                default: ;
            endcase
            if (pop_load) begin
                output_valid_q <= skid_valid_q || push_load;
                skid_valid_q <= 1'b0;
            end else if (push_load) begin
                output_valid_q <= 1'b1;
                skid_valid_q <= output_valid_q;
            end
        end
    end
    // synthesis translate_off
    always @(posedge clk) begin
        if (rst_n && push_head && (header_count == 16) && !pop_head)
            $fatal(1, "CDC1 header burst exceeds reserved 16 bytes");
    end
    // synthesis translate_on
endmodule
