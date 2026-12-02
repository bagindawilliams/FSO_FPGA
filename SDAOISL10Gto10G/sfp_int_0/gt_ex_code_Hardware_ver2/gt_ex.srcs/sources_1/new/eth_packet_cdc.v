`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Add optional byte remainder and terminal abort to the packet descriptor.
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : eth_packet_cdc
Description  : Store-and-Forward Packet Admission and Clock-Domain Crossing 
               (CDC) Bridge for 10G Ethernet Ingress and Egress Datapaths.
               Buffers complete Ethernet packets in an asynchronous data FIFO 
               paired with a packet descriptor FIFO ({bad_flag, word_count}).
               Only complete descriptors release packet data at the destination, 
               while rejected or oversize packets are discarded cleanly and 
               counted without emitting partial frames.

               Architectural & Parameter Foundation:
               - DATA_WIDTH               : Payload bus width (35b on Ingress, 32b on Egress).
               - DATA_DEPTH               : Asynchronous data FIFO depth (4096 words).
               - MAX_PACKET_WORDS         : Maximum legal packet length (512 words).
               - END_ON_VALID_GAP         : 0 = frame ends on (s_valid && s_last),
                                            1 = frame ends on falling edge of s_valid.
               - OUTPUT_PACKET_GAP_CYCLES : Minimum destination clock (m_clk) cycles
                                            with m_valid held low after the last word
                                            of an emitted packet (0 = disabled for Ingress,
                                            4 = enabled for Egress so xgmii_tx_formatter
                                            completes 1 cycle /T/ + 3 cycles IPG_WAIT).
               - USE_S_READY_HANDSHAKE    : Explicit handshake integration switch:
                                            * 0 (Default / Legacy Callers & SIM_MODE == 1
                                              compatible): Preserves the Rev 1.1 s_valid packet
                                              admission model after reset completion.
                                              Rev S2.1 adds causal reset/busy inhibition.
                                            * 1 (Hardware Egress Mode / SIM_MODE == 0):
                                              Drives all word writes, packet state, descriptor
                                              commits, and error accounting strictly from
                                              accepted beats (s_fire = s_valid && s_ready),
                                              validates s_last completeness across END_ON_VALID_GAP,
                                              reconciles partial FIFO words via bad-descriptor
                                              discard, and stretches synchronous source_reset
                                              to 16 s_clk cycles with per-domain busy outputs.

               Revision Notes:
               1. [Rev 1.0 - Baseline]: Initial store-and-forward packet admission 
                  and CDC bridge implementation inside eth_tx_back_end_top.v.
               2. [Rev 1.1 - 2026-11-04 11:05 KST - Clean File Separation & Egress Gap]:
                  - Extracted eth_packet_cdc into a standalone module file to 
                    comply with the 1-file-per-module ETRI handover standard.
                  - Added parameter OUTPUT_PACKET_GAP_CYCLES (default 0) and 
                    destination-domain gap counter (output_packet_gap_count, 
                    output_packet_gap_active) triggered on (m_valid && m_ready && m_last).
                  - Kept a single unified FIFO read enable signal (take_word) for both 
                    data_queue.rd_en and remaining word count decrement, and preserved 
                    the original reset_all contract per Audit review.
               3. [Rev 1.2 - 2026-11-11 KST - Batch 2 Tahap 4A - Accepted-Beat s_fire Handshake & Reset Busy]:
                  - Preserved END_ON_VALID_GAP = 1 and full baseline can_admit margins
                    while adding explicit parameter USE_S_READY_HANDSHAKE (default 0)
                    and output-only ports (s_ready, s_rst_busy, m_rst_busy) so legacy
                    callers (eth_rx_front_end_top) have zero unconnected input ports.
                  - Under USE_S_READY_HANDSHAKE == 1, gated all source-side writes,
                    counters, and overflow accounting on s_fire = s_valid && s_ready,
                    validated final-beat s_last prior to valid-gap completion (discarding
                    truncated FIFO words via bad descriptors), and enforced a 16-cycle
                    synchronous source_reset pulse with causal s_rst_busy / m_rst_busy.
               4. [Rev 1.3 - 2026-11-11 KST - Batch 2 Tahap 5A Fix - Valid-Gap Completion Qualification]:
                  - Qualified post-last overrun detection with 's_fire'
                    ('extra_after_last = in_packet && s_fire && pkt_saw_last') so
                    'pkt_saw_last == 1' on the subsequent 's_valid == 0' valid-gap
                    'finish' cycle marks completed packets cleanly as 'final_bad = 0'
                    instead of false-flagging 'selected_bad'.

    [Rev S2.1 - 2026-11-14 KST - ETRI Integration Candidate]
    Make the XPM reset pin strictly source-clocked and release interface
    reset guards in their respective domains. Both admission modes now
    retain a reset request until a complete source-clock pulse and causal
    busy release complete. Prevent pre-reset packet replay while the source
    clock is stopped; preserve each mode's post-reset admission semantics.
    Validation: local regression only; Vivado and hardware approval pending.
    [Rev E.1 - 2026-11-14 KST - Candidate E Destination Status Timing]
    Cache the nonzero and last-word predicates with the remaining-word count.
    Update both predicates atomically on descriptor load and accepted word drain.
    This removes the wide counter decode from the downstream FIFO read-enable
    cone without changing descriptor admission, packet gaps, or transfer cycles.
    Two destination-domain status registers are added; no packet capacity,
    interface parameter, FIFO depth, or transaction latency is changed.
    [Rev K12.1 - 2026-11-23 KST - Zero-CARRY8 Handshake Finish Gate]
    Maintain coherent 1-bit written_nonzero_q, pre-increment written_plus_one
    outside write_word, and evaluate END_ON_VALID_GAP finish predicates directly
    on registered packet state (where finish implies s_valid==0, s_fire==0).
    Eliminates wr_rst_busy -> 2x CARRY8 -> descriptor_reg[*]/CE (-0.450 ns).
===========================================================================
*/

module eth_packet_cdc #(
    parameter integer DATA_WIDTH               = 32,
    parameter integer DATA_DEPTH               = 4096,
    parameter integer MAX_PACKET_WORDS         = 512,
    parameter integer END_ON_VALID_GAP         = 1,
    parameter integer OUTPUT_PACKET_GAP_CYCLES = 0,
    parameter integer USE_S_READY_HANDSHAKE    = 0,
    parameter integer CARRY_LAST_REM_MOD4      = 0,
    parameter integer USE_S_BAD                = 0
)(
    input  wire                          s_clk,
    input  wire                          s_rst_n,
    input  wire                          m_clk,
    input  wire                          m_rst_n,

    // Source Packet Stream
    input  wire [DATA_WIDTH-1:0]         s_data,
    input  wire                          s_valid,
    input  wire                          s_last,

    // Destination Packet Stream
    output wire [DATA_WIDTH-1:0]         m_data,
    output wire                          m_valid,
    output wire                          m_last,
    input  wire                          m_ready,

    // Diagnostic Telemetry & Occupancy Counters
    output reg  [31:0]                   dropped_packets,
    output reg  [31:0]                   overflow_words,
    output reg  [31:0]                   underflow_count,
    output wire [$clog2(DATA_DEPTH):0]   source_occupancy,

    // Batch 2 Handshake & Per-Domain Reset Busy Outputs (Output-only for legacy compatibility)
    output wire                          s_ready,
    output wire                          s_rst_busy,
    output wire                          m_rst_busy,
    input  wire                          s_bad,
    input  wire [1:0]                    s_rem_mod4,
    output wire [1:0]                    m_rem_mod4
);

    // =========================================================================
    // 1. LOCAL PARAMETERS AND INTERNAL SIGNAL DECLARATIONS
    // =========================================================================
    localparam integer CW = $clog2(DATA_DEPTH) + 1;
    localparam integer GAP_CNT_WIDTH = (OUTPUT_PACKET_GAP_CYCLES > 1) ? $clog2(OUTPUT_PACKET_GAP_CYCLES + 1) : 1;
    localparam [GAP_CNT_WIDTH-1:0] GAP_LOAD_VAL = OUTPUT_PACKET_GAP_CYCLES[GAP_CNT_WIDTH-1:0];
    localparam [GAP_CNT_WIDTH-1:0] GAP_ONE_VAL  = {{(GAP_CNT_WIDTH-1){1'b0}}, 1'b1};
    localparam [GAP_CNT_WIDTH-1:0] GAP_ZERO_VAL = {GAP_CNT_WIDTH{1'b0}};

    wire        reset_all = !s_rst_n || !m_rst_n;
    wire        source_reset;
    wire        dest_reset;

    // [Rev S2.1] Assert both interface guards asynchronously. Each clock domain
    // releases its own guard through a dedicated two-stage synchronizer.
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] s_domain_release = 2'b00;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] m_domain_release = 2'b00;
    always @(posedge s_clk or posedge reset_all) begin
        if (reset_all) begin
            s_domain_release <= 2'b00;
        end else begin
            s_domain_release <= {s_domain_release[0], 1'b1};
        end
    end
    always @(posedge m_clk or posedge reset_all) begin
        if (reset_all) begin
            m_domain_release <= 2'b00;
        end else begin
            m_domain_release <= {m_domain_release[0], 1'b1};
        end
    end
    wire s_domain_reset = !s_domain_release[1];
    wire m_domain_reset = !m_domain_release[1];

    // [Rev S2.1] The XPM reset pin changes only on wr_clk. Asynchronous
    // assertion is confined to interface guards and source reset requests.
    reg fifo_reset_s = 1'b1;
    always @(posedge s_clk) begin
        fifo_reset_s <= source_reset;
    end

    wire        full;
    wire        empty;
    wire        wb;
    wire        rb;
    wire        lf;
    wire        le;
    wire        lwb;
    wire        lrb;
    wire [5:0]  desc_count;

    reg         in_packet;
    reg         admitted;
    reg         bad;
    reg         previous_valid;
    reg  [15:0] written;
    reg         pending;
    reg  [16:0] descriptor;

    wire        submit;
    wire        can_admit;
    wire        selected;
    wire        selected_bad;
    wire [15:0] prior_words;
    wire        write_word;
    wire        reject_word;
    wire        finish;
    wire        final_bad;
    wire [15:0] final_words;

    reg  [15:0] remaining;
    // [Rev E.1] Exact cached predicates of remaining, valid in every drain state.
    reg         remaining_nonzero;
    reg         remaining_last;
    reg         discard;
    wire                     take_desc;
    wire [16:0] descriptor_out;
    wire [15:0] descriptor_words = CARRY_LAST_REM_MOD4 ?
                                   {2'b00, descriptor_out[13:0]} : descriptor_out[15:0];
    wire source_bad = (USE_S_BAD != 0) && s_valid && s_last && s_bad;
    reg [1:0] source_rem_q, dest_rem_q;
    always @(posedge s_clk or posedge source_reset) begin
        if (source_reset)
            source_rem_q <= 2'd0;
        else if (CARRY_LAST_REM_MOD4 && s_valid && s_ready && s_last)
            source_rem_q <= s_rem_mod4;
    end
    always @(posedge m_clk or posedge dest_reset) begin
        if (dest_reset)
            dest_rem_q <= 2'd0;
        else if (take_desc && CARRY_LAST_REM_MOD4)
            dest_rem_q <= descriptor_out[15:14];
    end
    assign m_rem_mod4 = (CARRY_LAST_REM_MOD4 && m_last) ? dest_rem_q : 2'd0;
    wire [1:0] commit_rem = END_ON_VALID_GAP ? source_rem_q : s_rem_mod4;

    reg  [GAP_CNT_WIDTH-1:0] output_packet_gap_count;
    wire                     output_packet_gap_active;
    wire                     last_word_transferred;
    wire                     take_word;

    // =========================================================================
    // 2. SOURCE CLOCK DOMAIN (s_clk): PACKET ADMISSION & DESCRIPTOR QUEUEING
    // =========================================================================
    // Full baseline admission expression preserved verbatim (including -2 word margin)
    assign submit    = (!source_reset) && pending && !lf && !lwb;
    assign can_admit = !wb && !lwb && !full && !lf &&
                       (source_occupancy <= DATA_DEPTH - MAX_PACKET_WORDS - 2) &&
                       (desc_count < 6'd30) && (!pending || submit);

    generate
        if (USE_S_READY_HANDSHAKE == 0) begin : gen_legacy_s_valid_mode
            (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] reset_sync = 2'b00;
            reg [4:0] s_rst_pulse_cnt = 5'd0;
            reg       s_local_rst     = 1'b1;
            reg [2:0] s_busy_clear_cnt = 3'd0;
            reg       s_rst_busy_reg   = 1'b1;

            // [Rev S2.1] A reset request remains asserted if s_clk stops.
            // After source-clock recovery, issue the complete 16-cycle FIFO
            // reset pulse before allowing either interface to resume.
            always @(posedge s_clk or posedge s_domain_reset) begin
                if (s_domain_reset) begin
                    reset_sync       <= 2'b00;
                    s_rst_pulse_cnt  <= 5'd0;
                    s_local_rst      <= 1'b1;
                    s_busy_clear_cnt <= 3'd0;
                    s_rst_busy_reg   <= 1'b1;
                end else begin
                    reset_sync <= {reset_sync[0], 1'b1};
                    if (!reset_sync[1]) begin
                        s_rst_pulse_cnt  <= 5'd0;
                        s_local_rst      <= 1'b1;
                        s_busy_clear_cnt <= 3'd0;
                        s_rst_busy_reg   <= 1'b1;
                    end else if (s_local_rst) begin
                        s_busy_clear_cnt <= 3'd0;
                        s_rst_busy_reg   <= 1'b1;
                        if (s_rst_pulse_cnt >= 5'd15) begin
                            s_local_rst     <= 1'b0;
                            s_rst_pulse_cnt <= 5'd0;
                        end else begin
                            s_rst_pulse_cnt <= s_rst_pulse_cnt + 5'd1;
                        end
                    end else if (wb || lwb) begin
                        s_busy_clear_cnt <= 3'd0;
                        s_rst_busy_reg   <= 1'b1;
                    end else if (s_busy_clear_cnt >= 3'd4) begin
                        s_rst_busy_reg <= 1'b0;
                    end else begin
                        s_busy_clear_cnt <= s_busy_clear_cnt + 3'd1;
                        s_rst_busy_reg   <= 1'b1;
                    end
                end
            end

            // [Rev S2.1] A destination-only reset release must not expose
            // pre-reset descriptors while the source clock remains stopped.
            // Synchronize the persistent source request, then wait for both
            // destination FIFO busy flags to remain clear for four cycles.
            (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [1:0] m_src_rst_sync = 2'b11;
            reg [2:0] m_busy_clear_cnt = 3'd0;
            reg       m_rst_busy_reg   = 1'b1;
            always @(posedge m_clk or posedge m_domain_reset) begin
                if (m_domain_reset) begin
                    m_src_rst_sync   <= 2'b11;
                    m_busy_clear_cnt <= 3'd0;
                    m_rst_busy_reg   <= 1'b1;
                end else begin
                    m_src_rst_sync <= {m_src_rst_sync[0], s_local_rst};
                    if (m_src_rst_sync[1] || rb || lrb) begin
                        m_busy_clear_cnt <= 3'd0;
                        m_rst_busy_reg   <= 1'b1;
                    end else if (m_busy_clear_cnt >= 3'd4) begin
                        m_rst_busy_reg <= 1'b0;
                    end else begin
                        m_busy_clear_cnt <= m_busy_clear_cnt + 3'd1;
                        m_rst_busy_reg   <= 1'b1;
                    end
                end
            end

            assign source_reset = s_local_rst;
            assign dest_reset   = m_domain_reset || m_src_rst_sync[1];
            assign s_rst_busy   = source_reset || s_rst_busy_reg || wb || lwb;
            assign m_rst_busy   = dest_reset || m_rst_busy_reg || rb || lrb;
            assign s_ready      = (!source_reset) && (!s_rst_busy) &&
                                  (in_packet ? (!full && !wb) : can_admit);

            assign selected     = in_packet ? admitted : can_admit;
            assign selected_bad = in_packet && bad;
            assign prior_words  = in_packet ? written : 16'd0;
            assign write_word   = (!source_reset) && (!s_rst_busy) &&
                                  s_valid && selected && !selected_bad &&
                                  (prior_words < MAX_PACKET_WORDS) && !full && !wb;
            assign reject_word  = s_valid && !write_word;
            assign finish       = END_ON_VALID_GAP ? (previous_valid && !s_valid) : (s_valid && s_last);
            assign final_bad    = selected_bad || reject_word || source_bad;
            assign final_words  = prior_words + (write_word ? 16'd1 : 16'd0);

            always @(posedge s_clk or posedge source_reset) begin
                if (source_reset) begin
                    in_packet       <= 1'b0;
                    admitted        <= 1'b0;
                    bad             <= 1'b0;
                    previous_valid  <= 1'b0;
                    written         <= 16'd0;
                    pending         <= 1'b0;
                    descriptor      <= 17'd0;
                    dropped_packets <= 32'd0;
                    overflow_words  <= 32'd0;
                end else begin
                    previous_valid <= s_valid;
                    if (submit) begin
                        pending <= 1'b0;
                    end
                    if (s_valid) begin
                        in_packet <= 1'b1;
                        admitted  <= selected;
                        bad       <= final_bad;
                        written   <= final_words;
                        if (reject_word) begin
                            overflow_words <= overflow_words + 1'b1;
                        end
                    end
                    if (finish) begin
                        in_packet <= 1'b0;
                        written   <= 16'd0;
                        bad       <= 1'b0;
                        admitted  <= 1'b0;
                        if (final_bad || !selected) begin
                            dropped_packets <= dropped_packets + 1'b1;
                        end
                        if (selected && (final_words != 16'd0)) begin
                            pending    <= 1'b1;
                            descriptor <= CARRY_LAST_REM_MOD4 ?
                                          {final_bad, commit_rem, final_words[13:0]} : {final_bad, final_words};
                        end
                    end
                end
            end
        end else begin : gen_handshake_s_fire_mode
            // 1. Synchronous 16-cycle source_reset pulse in s_clk (UG974 XPM_FIFO_ASYNC)
            //    Released unconditionally without waiting on wb/lwb, followed by causal
            //    post-release busy confirmation in both s_clk and m_clk domains.
            (* ASYNC_REG = "TRUE" *) reg [1:0] s_rst_release_sync = 2'b00;
            reg [4:0] s_rst_pulse_cnt  = 5'd0;
            reg       s_local_rst      = 1'b1;
            reg [2:0] s_busy_clear_cnt = 3'd0;
            reg       s_rst_busy_reg   = 1'b1;

            always @(posedge s_clk or posedge s_domain_reset) begin
                if (s_domain_reset) begin
                    s_rst_release_sync <= 2'b00;
                    s_rst_pulse_cnt    <= 5'd0;
                    s_local_rst        <= 1'b1;
                    s_busy_clear_cnt   <= 3'd0;
                    s_rst_busy_reg     <= 1'b1;
                end else begin
                    s_rst_release_sync <= {s_rst_release_sync[0], 1'b1};
                    if (!s_rst_release_sync[1]) begin
                        s_rst_pulse_cnt  <= 5'd0;
                        s_local_rst      <= 1'b1;
                        s_busy_clear_cnt <= 3'd0;
                        s_rst_busy_reg   <= 1'b1;
                    end else if (s_local_rst) begin
                        // Hold synchronous XPM FIFO rst across 16 s_clk cycles (0..15)
                        s_busy_clear_cnt <= 3'd0;
                        s_rst_busy_reg   <= 1'b1;
                        if (s_rst_pulse_cnt >= 5'd15) begin
                            s_local_rst     <= 1'b0;
                            s_rst_pulse_cnt <= 5'd0;
                        end else begin
                            s_rst_pulse_cnt <= s_rst_pulse_cnt + 5'd1;
                        end
                    end else begin
                        if (wb || lwb) begin
                            s_busy_clear_cnt <= 3'd0;
                            s_rst_busy_reg   <= 1'b1;
                        end else if (s_busy_clear_cnt >= 3'd4) begin
                            s_rst_busy_reg   <= 1'b0;
                        end else begin
                            s_busy_clear_cnt <= s_busy_clear_cnt + 3'd1;
                            s_rst_busy_reg   <= 1'b1;
                        end
                    end
                end
            end

            // Destination-domain causal reset & rd_rst_busy settle confirmation (m_clk)
            (* ASYNC_REG = "TRUE" *) reg [1:0] m_src_rst_sync = 2'b11;
            reg [2:0] m_busy_clear_cnt = 3'd0;
            reg       m_rst_busy_reg   = 1'b1;

            always @(posedge m_clk or posedge m_domain_reset) begin
                if (m_domain_reset) begin
                    m_src_rst_sync   <= 2'b11;
                    m_busy_clear_cnt <= 3'd0;
                    m_rst_busy_reg   <= 1'b1;
                end else begin
                    m_src_rst_sync <= {m_src_rst_sync[0], s_local_rst};
                    if (m_src_rst_sync[1]) begin
                        m_busy_clear_cnt <= 3'd0;
                        m_rst_busy_reg   <= 1'b1;
                    end else if (rb || lrb) begin
                        m_busy_clear_cnt <= 3'd0;
                        m_rst_busy_reg   <= 1'b1;
                    end else if (m_busy_clear_cnt >= 3'd4) begin
                        m_rst_busy_reg   <= 1'b0;
                    end else begin
                        m_busy_clear_cnt <= m_busy_clear_cnt + 3'd1;
                        m_rst_busy_reg   <= 1'b1;
                    end
                end
            end

            assign source_reset = s_local_rst;
            assign dest_reset   = m_domain_reset || m_src_rst_sync[1];
            assign s_rst_busy   = s_local_rst || s_rst_busy_reg || wb || lwb;
            assign m_rst_busy   = dest_reset  || m_rst_busy_reg || rb || lrb;

            // 2. [Rev K12.1] Strict Handshake-Qualified Packet Admission + Zero-CARRY8 Finish Gate
            reg         pkt_saw_last;
            reg         written_nonzero_q;
            wire        s_fire;
            wire        extra_after_last;
            wire        step_bad;
            wire        incomplete_gap;
            wire [15:0] written_plus_one;
            wire        finish_selected;
            wire        finish_words_nonzero;
            wire [15:0] finish_words;
            wire        finish_bad;

            assign s_ready          = (!source_reset) && (!s_rst_busy) &&
                                      (in_packet ? (!full && !wb) : can_admit);
            assign s_fire           = s_valid && s_ready;

            assign selected         = in_packet ? admitted : can_admit;
            assign extra_after_last = in_packet && s_fire && pkt_saw_last;
            assign selected_bad     = (in_packet && bad) || extra_after_last;
            assign prior_words      = in_packet ? written : 16'd0;
            assign write_word       = s_fire && selected && !selected_bad &&
                                      (prior_words < MAX_PACKET_WORDS) && !full && !wb;
            assign reject_word      = s_fire && !write_word;
            assign step_bad         = selected_bad || reject_word || source_bad;

            assign written_plus_one = prior_words + 16'd1;
            assign final_words      = write_word ? written_plus_one : prior_words;

            assign finish           = (END_ON_VALID_GAP != 0) ? (in_packet && !s_valid) : (s_fire && s_last);
            assign incomplete_gap   = (END_ON_VALID_GAP != 0) && finish && (!pkt_saw_last);
            assign final_bad        = step_bad || incomplete_gap;

            // Under END_ON_VALID_GAP != 0, finish implies in_packet == 1 and s_valid == 0 (s_fire == 0, write_word == 0).
            // Decouples descriptor_reg/CE completely from wb (wr_rst_busy) and 2x CARRY8!
            assign finish_selected      = (END_ON_VALID_GAP != 0) ? admitted               : selected;
            assign finish_words_nonzero = (END_ON_VALID_GAP != 0) ? written_nonzero_q      : ((in_packet && written_nonzero_q) || write_word);
            assign finish_words         = (END_ON_VALID_GAP != 0) ? written                : final_words;
            assign finish_bad           = (END_ON_VALID_GAP != 0) ? (bad || !pkt_saw_last) : final_bad;

            always @(posedge s_clk or posedge source_reset) begin
                if (source_reset) begin
                    in_packet         <= 1'b0;
                    admitted          <= 1'b0;
                    bad               <= 1'b0;
                    previous_valid    <= 1'b0;
                    pkt_saw_last      <= 1'b0;
                    written           <= 16'd0;
                    written_nonzero_q <= 1'b0;
                    pending           <= 1'b0;
                    descriptor        <= 17'd0;
                    dropped_packets   <= 32'd0;
                    overflow_words    <= 32'd0;
                end else begin
                    previous_valid <= s_fire;
                    if (submit) begin
                        pending <= 1'b0;
                    end
                    if (s_fire) begin
                        in_packet <= 1'b1;
                        admitted  <= selected;
                        bad       <= step_bad;
                        written   <= final_words;
                        if (write_word) begin
                            written_nonzero_q <= 1'b1;
                        end
                        if (s_last) begin
                            pkt_saw_last <= 1'b1;
                        end
                        if (reject_word) begin
                            overflow_words <= overflow_words + 1'b1;
                        end
                    end
                    if (finish) begin
                        in_packet         <= 1'b0;
                        written           <= 16'd0;
                        written_nonzero_q <= 1'b0;
                        bad               <= 1'b0;
                        admitted          <= 1'b0;
                        pkt_saw_last      <= 1'b0;
                        if (finish_bad || !finish_selected) begin
                            dropped_packets <= dropped_packets + 1'b1;
                        end
                        if (finish_selected && finish_words_nonzero) begin
                            pending    <= 1'b1;
                            descriptor <= CARRY_LAST_REM_MOD4 ?
                                          {finish_bad, commit_rem, finish_words[13:0]} : {finish_bad, finish_words};
                        end
                    end
                end
            end
        end
    endgenerate

    // =========================================================================
    // 3. DESTINATION CLOCK DOMAIN (m_clk): PACKET DRAIN & INTER-PACKET GAP
    // =========================================================================
    assign output_packet_gap_active = (OUTPUT_PACKET_GAP_CYCLES > 0) &&
                                      (output_packet_gap_count != GAP_ZERO_VAL);

    // Next descriptor may be latched on the final gap cycle (output_packet_gap_count <= 1)
    // so the next queued packet starts on cycle N+5 after exactly 4 cycles of m_valid == 0.
    assign take_desc = (!dest_reset) && (!m_rst_busy) && !remaining_nonzero &&
                       ((OUTPUT_PACKET_GAP_CYCLES == 0) || (output_packet_gap_count <= GAP_ONE_VAL)) &&
                       !le && !lrb && !rb;

    // Unified FIFO read & remaining word decrement signal (held low during inter-packet gap)
    assign take_word = (!dest_reset) && (!m_rst_busy) && remaining_nonzero && !output_packet_gap_active &&
                       !empty && !rb && (discard || m_ready);

    assign m_valid   = (!dest_reset) && (!m_rst_busy) && remaining_nonzero && !output_packet_gap_active &&
                       !discard && !empty && !rb;
    assign m_last    = m_valid && remaining_last;

    assign last_word_transferred = m_valid && m_ready && m_last;

    always @(posedge m_clk or posedge dest_reset) begin
        if (dest_reset) begin
            remaining               <= 16'd0;
            remaining_nonzero       <= 1'b0;
            remaining_last          <= 1'b0;
            discard                 <= 1'b0;
            underflow_count         <= 32'd0;
            output_packet_gap_count <= GAP_ZERO_VAL;
        end else begin
            // Destination inter-packet gap counter
            if (OUTPUT_PACKET_GAP_CYCLES > 0) begin
                if (last_word_transferred) begin
                    output_packet_gap_count <= GAP_LOAD_VAL;
                end else if (output_packet_gap_count != GAP_ZERO_VAL) begin
                    output_packet_gap_count <= output_packet_gap_count - GAP_ONE_VAL;
                end
            end else begin
                output_packet_gap_count <= GAP_ZERO_VAL;
            end

            // Descriptor load and word drain state update
            if (take_desc) begin
                remaining         <= descriptor_words;
                remaining_nonzero <= (descriptor_words != 16'd0);
                remaining_last    <= (descriptor_words == 16'd1);
                discard           <= descriptor_out[16];
            end else begin
                if (take_word) begin
                    remaining         <= remaining - 1'b1;
                    // [Rev E.1] take_word implies remaining is nonzero. Decode
                    // the next status before decrement, in parallel with it.
                    remaining_nonzero <= (remaining != 16'd1);
                    remaining_last    <= (remaining == 16'd2);
                end
                if (remaining_nonzero && !output_packet_gap_active && empty && !rb) begin
                    underflow_count <= underflow_count + 1'b1;
                end
            end
        end
    end

    // =========================================================================
    // 4. ASYNCHRONOUS DATA AND DESCRIPTOR FIFOs (XPM_FIFO_ASYNC)
    // =========================================================================
    xpm_fifo_async #(
        .FIFO_WRITE_DEPTH   (DATA_DEPTH),
        .WRITE_DATA_WIDTH   (DATA_WIDTH),
        .READ_DATA_WIDTH    (DATA_WIDTH),
        .READ_MODE          ("fwft"),
        .FIFO_READ_LATENCY  (0),
        .CDC_SYNC_STAGES    (2),
        .WR_DATA_COUNT_WIDTH(CW),
        .RD_DATA_COUNT_WIDTH(CW),
        .USE_ADV_FEATURES   ("0707")
    ) data_queue (
        .rst           (fifo_reset_s),
        .wr_clk        (s_clk),
        .rd_clk        (m_clk),
        .din           (s_data),
        .wr_en         (write_word),
        .full          (full),
        .wr_rst_busy   (wb),
        .wr_data_count (source_occupancy),
        .dout          (m_data),
        .rd_en         (take_word),
        .empty         (empty),
        .rd_rst_busy   (rb),
        .sleep         (1'b0),
        .injectsbiterr (1'b0),
        .injectdbiterr (1'b0)
    );

    xpm_fifo_async #(
        .FIFO_WRITE_DEPTH   (32),
        .WRITE_DATA_WIDTH   (17),
        .READ_DATA_WIDTH    (17),
        .READ_MODE          ("fwft"),
        .FIFO_READ_LATENCY  (0),
        .CDC_SYNC_STAGES    (2),
        .WR_DATA_COUNT_WIDTH(6),
        .RD_DATA_COUNT_WIDTH(6),
        .USE_ADV_FEATURES   ("0707")
    ) length_queue (
        .rst           (fifo_reset_s),
        .wr_clk        (s_clk),
        .rd_clk        (m_clk),
        .din           (descriptor),
        .wr_en         (submit),
        .full          (lf),
        .wr_rst_busy   (lwb),
        .wr_data_count (desc_count),
        .dout          (descriptor_out),
        .rd_en         (take_desc),
        .empty         (le),
        .rd_rst_busy   (lrb),
        .sleep         (1'b0),
        .injectsbiterr (1'b0),
        .injectdbiterr (1'b0)
    );

    // =========================================================================
    // 5. SIMULATION-ONLY UG974 / HANDSHAKE ASSERTIONS
    // =========================================================================
    // synthesis translate_off
    always @(posedge s_clk) begin
        if ((s_rst_n === 1'b1) && (m_rst_n === 1'b1) && (!source_reset)) begin
            if ((write_word === 1'b1) && (wb === 1'b1))
                $fatal(1, "[ETH_PACKET_CDC UG974 VIOLATION] Illegal data_queue write during wr_rst_busy!");
            if ((submit === 1'b1) && (lwb === 1'b1))
                $fatal(1, "[ETH_PACKET_CDC UG974 VIOLATION] Illegal length_queue write during wr_rst_busy!");
            if ((USE_S_READY_HANDSHAKE != 0) && (s_valid === 1'b1) && (s_ready === 1'b0) &&
                ((write_word === 1'b1) || (reject_word === 1'b1)))
                $fatal(1, "[ETH_PACKET_CDC HANDSHAKE VIOLATION] State/FIFO mutated while s_valid=1 and s_ready=0!");
        end
    end

    always @(posedge m_clk) begin
        if ((s_rst_n === 1'b1) && (m_rst_n === 1'b1) && (!dest_reset)) begin
            if ((take_word === 1'b1) && (rb === 1'b1))
                $fatal(1, "[ETH_PACKET_CDC UG974 VIOLATION] Illegal data_queue read during rd_rst_busy!");
            if ((take_desc === 1'b1) && (lrb === 1'b1))
                $fatal(1, "[ETH_PACKET_CDC UG974 VIOLATION] Illegal length_queue read during rd_rst_busy!");
        end
    end
    // synthesis translate_on

endmodule
