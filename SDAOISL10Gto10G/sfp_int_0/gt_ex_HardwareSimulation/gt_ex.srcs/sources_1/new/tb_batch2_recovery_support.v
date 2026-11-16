`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
File Name    : tb_batch2_recovery_support.v
Description  : Modular Simulation Support Components for Batch 2 Tahap 5B
               Recovery, Cycle-Race, Boundary, Bridge Admission/Descriptor
               Pressure, and Normative Timeout Verification:
               1. batch2_eth_cdc_unit_harness (U0) :
                  Transaction-boundary, malformed-packet discard (truncated
                  gap & post-last extra beat), s_rst_busy guard, and directed
                  handshake-stall harness on eth_packet_cdc (Rev 1.3).
               2. batch2_eth_cdc_pressure_harness (U1) :
                  Consistent producer-consumer bridge harness proving:
                    - 4,096-word FIFO admission threshold at 4,000-word peak
                      occupancy (> 3,582 limit) with zero full-flag forces.
                    - 31 outstanding packets at pause (1 active + 30 queued
                      descriptors, desc_count == 30), sticky error monitoring
                      across mid-packet reset, first-word m_last==0 checking,
                      and TB-driven post-reset replay (IDs 22..40 + ID 41).
               3. batch2_pc1_nic_and_scoreboard :
                  External SFP1 10GBASE-R partner NIC, Unique Packet-ID AXIS
                  generator, single-clock-domain XGMII scoreboard, and isolated
                  cycle-exact C3 /T/-vs-epoch-cutoff telemetry.

Module Parameter & Architecture Basis:
  - Designed strictly as simulation-only verification IP ('sim_1' fileset)
    exercising unmodified production RTL modules in Hardware Mode (SIM_MODE=0)
    while remaining completely decoupled from Standalone Simulation Mode
    (SIM_MODE=1) regressions and FPGA synthesis sources ('sources_1').
  - CDC Bridge Harnesses (U0 & U1) instantiate production 'eth_packet_cdc' with
    locked parameters: DATA_WIDTH=32, DATA_DEPTH=4096, MAX_PACKET_WORDS=512,
    END_ON_VALID_GAP=1, OUTPUT_PACKET_GAP_CYCLES=4, USE_S_READY_HANDSHAKE=1.
  - Partner NIC instantiates production 'eth_rx_front_end_top' with RUN_MODE=0
    at nominal 156.25 MHz reference clock to drive true 10.3125 Gbps 10GBASE-R
    serial traffic into SFP1 Channel 0 while checking formatted XGMII TX egress.

Revision History:
  - Rev 1.0 (2026-11-11 KST) : Initial modular support library.
  - Rev 1.1 (2026-11-11 KST) : Added U1 bridge pressure harness and zero-X init.
  - Rev 1.2 (2026-11-12 KST) : Renamed U1 outstanding_pkts_at_pause + exposed
    desc_cnt_at_pause, added sticky pre/post-reset bridge error latches, added
    first-word m_last==0 check on multi-word U1 packets, gated C3 telemetry
    with dedicated enable/clear ports, fixed 1-cycle post-/T/ nonblocking
    distance counting, and separated observed /T/ from tail word-index cutoff.
  - Rev 1.3 (2026-11-12 KST) : [Step 3 Recovery Rev 1.2 Support Closure]
    1. Added complete per-module function and parameter basis documentation in
       English for ETRI verification handover while preserving Rev 1.0-1.2
       history entries intact.
    2. Added explicit C3-B cycle-timestamp and ordering telemetry ports
       ('c3_term_obs_valid', 'c3_epoch_close_valid', 'c3_obs_term_same_cycle',
       'c3_obs_term_after_close', 'c3_term_obs_cyc', 'c3_epoch_close_cyc') in
       'batch2_pc1_nic_and_scoreboard', separating formatter bus liveness
       ('fmt_bus_alive') from commit-gate eligibility ('commit_gate_open') so
       physical '/T/' characters emitted on or up to 24 cycles after epoch
       closure (prior to formatter reset) are captured with exact cycle numbers.
===========================================================================
*/

// ===========================================================================
// MODULE 1 (U0): TRANSACTION BOUNDARY, BAD-PACKET & DIRECTED STALL HARNESS
//
// Module Function & Parameter Basis:
//   - Verifies eth_packet_cdc transaction framing, s_rst_busy admission
//     blocking, truncated-frame discard on valid gap, post-s_last extra-beat
//     overflow discard, 30-descriptor queue admission stalling, and 1-word
//     packet boundary delivery across asynchronous 322.37 MHz -> 312.50 MHz
//     clocks with DATA_DEPTH = 4096 and OUTPUT_PACKET_GAP_CYCLES = 4.
// ===========================================================================
module batch2_eth_cdc_unit_harness (
    input  wire        start_run,
    output reg         done_ok                 = 1'b0,
    output reg         pass_ok                 = 1'b0,
    output reg         target_hit_ok           = 1'b0,
    output reg  [31:0] good_pkts_rx            = 32'd0,
    output wire [31:0] dropped_cnt,
    output wire [31:0] overflow_cnt,
    output wire [31:0] underflow_cnt,
    output wire        sticky_unexp_bridge_err,
    output reg  [31:0] rx_err_cnt              = 32'd0
);

    reg         s_clk   = 1'b0;
    reg         m_clk   = 1'b0;
    reg         s_rst_n = 1'b0;
    reg         m_rst_n = 1'b0;
    reg         por_ok  = 1'b0;

    always #1.551 s_clk = ~s_clk; // ~322.37 MHz source clock
    always #1.600 m_clk = ~m_clk; // 312.50 MHz destination clock

    reg  [31:0] s_data  = 32'd0;
    reg         s_valid = 1'b0;
    reg         s_last  = 1'b0;
    reg         m_ready = 1'b1;

    wire [31:0] m_data;
    wire        m_valid;
    wire        m_last;
    wire [12:0] source_occ;
    wire        s_ready;
    wire        s_rst_busy;
    wire        m_rst_busy;

    eth_packet_cdc #(
        .DATA_WIDTH               (32),
        .DATA_DEPTH               (4096),
        .MAX_PACKET_WORDS         (512),
        .END_ON_VALID_GAP         (1),
        .OUTPUT_PACKET_GAP_CYCLES (4),
        .USE_S_READY_HANDSHAKE    (1)
    ) u_cdc (
        .s_clk            (s_clk),
        .s_rst_n          (s_rst_n),
        .m_clk            (m_clk),
        .m_rst_n          (m_rst_n),
        .s_data           (s_data),
        .s_valid          (s_valid),
        .s_last           (s_last),
        .m_data           (m_data),
        .m_valid          (m_valid),
        .m_last           (m_last),
        .m_ready          (m_ready),
        .dropped_packets  (dropped_cnt),
        .overflow_words   (overflow_cnt),
        .underflow_count  (underflow_cnt),
        .source_occupancy (source_occ),
        .s_ready          (s_ready),
        .s_rst_busy       (s_rst_busy),
        .m_rst_busy       (m_rst_busy)
    );

    // Sticky unexpected-error latches beyond the 2 intentional malformed packets
    reg sticky_u0_src_err = 1'b0;
    reg sticky_u0_dst_err = 1'b0;
    assign sticky_unexp_bridge_err = sticky_u0_src_err | sticky_u0_dst_err;

    always @(posedge s_clk) begin
        if (por_ok && ((dropped_cnt > 32'd2) || (overflow_cnt > 32'd1)))
            sticky_u0_src_err <= 1'b1;
    end

    always @(posedge m_clk) begin
        if (por_ok && (underflow_cnt != 32'd0))
            sticky_u0_dst_err <= 1'b1;
    end

    function [31:0] calc_cdc_word(input [15:0] pkt_id, input [15:0] w_idx, input [15:0] tot_w);
        begin
            if (w_idx == 16'd0)                calc_cdc_word = {16'hCDC0, pkt_id};
            else if (w_idx == (tot_w - 16'd1)) calc_cdc_word = {16'hE0F0, pkt_id} ^ {16'd0, tot_w};
            else                               calc_cdc_word = ({pkt_id, w_idx} ^ 32'h963C_5AA5);
        end
    endfunction

    reg [15:0] exp_pkt_len [0:63];
    reg [15:0] rx_exp_id   = 16'd1;
    reg [15:0] rx_w_idx    = 16'd0;
    reg [15:0] rx_cur_len  = 16'd0;
    reg        rx_in_pkt   = 1'b0;
    reg [7:0]  rx_idle_gap = 8'd10;

    integer init_u0;
    initial begin
        for (init_u0 = 0; init_u0 < 64; init_u0 = init_u0 + 1)
            exp_pkt_len[init_u0] = 16'd0;
    end

    always @(posedge m_clk) begin
        if (!m_rst_n) begin
            good_pkts_rx <= 32'd0;
            rx_err_cnt   <= 32'd0;
            rx_exp_id    <= 16'd1;
            rx_w_idx     <= 16'd0;
            rx_cur_len   <= 16'd0;
            rx_in_pkt    <= 1'b0;
            rx_idle_gap  <= 8'd10;
        end else if (m_valid && m_ready) begin
            if (!rx_in_pkt) begin
                if ((good_pkts_rx > 32'd0) && (rx_idle_gap < 8'd4))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                if ((m_data[31:16] !== 16'hCDC0) || (m_data[15:0] !== rx_exp_id) ||
                    (exp_pkt_len[rx_exp_id[5:0]] == 16'd0))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                rx_cur_len <= exp_pkt_len[rx_exp_id[5:0]];
                if (exp_pkt_len[rx_exp_id[5:0]] == 16'd1) begin
                    if (!m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    good_pkts_rx <= good_pkts_rx + 32'd1;
                    rx_exp_id    <= rx_exp_id + 16'd1;
                    rx_in_pkt    <= 1'b0;
                    rx_w_idx     <= 16'd0;
                    rx_idle_gap  <= 8'd0;
                end else begin
                    if (m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    rx_in_pkt <= 1'b1;
                    rx_w_idx  <= 16'd1;
                end
            end else begin
                if (m_data !== calc_cdc_word(rx_exp_id, rx_w_idx, rx_cur_len))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                if ((rx_w_idx + 16'd1) == rx_cur_len) begin
                    if (!m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    good_pkts_rx <= good_pkts_rx + 32'd1;
                    rx_exp_id    <= rx_exp_id + 16'd1;
                    rx_in_pkt    <= 1'b0;
                    rx_w_idx     <= 16'd0;
                    rx_idle_gap  <= 8'd0;
                end else begin
                    if (m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    rx_w_idx <= rx_w_idx + 16'd1;
                end
            end
        end else if (!m_valid) begin
            if (rx_idle_gap < 8'd250)
                rx_idle_gap <= rx_idle_gap + 8'd1;
        end
    end

    task send_good_cdc_pkt(input [15:0] pkt_id, input [15:0] tot_w);
        integer wi;
        begin
            exp_pkt_len[pkt_id[5:0]] = tot_w;
            for (wi = 0; wi < tot_w; wi = wi + 1) begin
                s_data  <= calc_cdc_word(pkt_id, wi[15:0], tot_w);
                s_valid <= 1'b1;
                s_last  <= (wi == (tot_w - 1));
                @(posedge s_clk);
                while (s_ready !== 1'b1) @(posedge s_clk);
            end
            s_valid <= 1'b0;
            s_last  <= 1'b0;
            repeat (2) @(posedge s_clk);
        end
    endtask

    reg hit_rst_busy_guard    = 1'b0;
    reg hit_natural_admit_low = 1'b0;
    reg hit_mid_beat_stall    = 1'b0;
    reg hit_last_beat_stall   = 1'b0;
    integer k_p, w_s;

    initial begin
        wait(start_run === 1'b1);
        s_rst_n = 1'b0;
        m_rst_n = 1'b0;
        m_ready = 1'b1;
        por_ok  = 1'b0;
        #100;
        @(posedge s_clk);
        s_rst_n <= 1'b1;
        m_rst_n <= 1'b1;

        // 1. Guard during s_rst_busy == 1
        @(posedge s_clk);
        #0.2;
        if ((s_rst_busy === 1'b1) && (s_ready === 1'b0))
            hit_rst_busy_guard = 1'b1;
        s_data  <= 32'hDEAD_0000;
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        repeat (4) @(posedge s_clk);
        s_valid <= 1'b0;
        wait((s_rst_busy === 1'b0) && (m_rst_busy === 1'b0));
        por_ok = 1'b1;
        repeat (4) @(posedge s_clk);

        // 2. Normal complete packet (8 words, s_last=1, then valid gap)
        send_good_cdc_pkt(16'd1, 16'd8);
        wait(good_pkts_rx == 32'd1);

        // 3. Truncated packet (6 words without s_last, then valid gap) + Good Packet #2
        for (w_s = 0; w_s < 6; w_s = w_s + 1) begin
            s_data  <= 32'hBADC_0000 | w_s[15:0];
            s_valid <= 1'b1;
            s_last  <= 1'b0;
            @(posedge s_clk);
            while (s_ready !== 1'b1) @(posedge s_clk);
        end
        s_valid <= 1'b0;
        repeat (3) @(posedge s_clk);
        send_good_cdc_pkt(16'd2, 16'd10);
        wait(good_pkts_rx == 32'd2);

        // 4. Extra accepted beat after s_last=1 prior to valid gap + Good Packet #3
        for (w_s = 0; w_s < 4; w_s = w_s + 1) begin
            s_data  <= 32'hBADD_0000 | w_s[15:0];
            s_valid <= 1'b1;
            s_last  <= (w_s == 3);
            @(posedge s_clk);
            while (s_ready !== 1'b1) @(posedge s_clk);
        end
        s_data  <= 32'hBADD_EEEE;
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        @(posedge s_clk);
        while (s_ready !== 1'b1) @(posedge s_clk);
        s_valid <= 1'b0;
        s_last  <= 1'b0;
        repeat (3) @(posedge s_clk);
        send_good_cdc_pkt(16'd3, 16'd12);
        wait(good_pkts_rx == 32'd3);

        // 5. Descriptor-limit admission guard (desc_count==30) & directed handshake stalls
        @(posedge m_clk);
        m_ready <= 1'b0;
        repeat (2) @(posedge s_clk);
        for (k_p = 4; k_p <= 34; k_p = k_p + 1) begin
            send_good_cdc_pkt(k_p[15:0], 16'd4);
        end
        repeat (2) @(posedge s_clk);

        exp_pkt_len[35] = 16'd6;
        s_data  <= calc_cdc_word(16'd35, 16'd0, 16'd6);
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        @(posedge s_clk);
        #0.2;
        if (s_ready === 1'b0)
            hit_natural_admit_low = 1'b1;
        repeat (5) @(posedge s_clk);

        m_ready <= 1'b1;
        while (s_ready !== 1'b1) @(posedge s_clk);

        s_data  <= calc_cdc_word(16'd35, 16'd1, 16'd6);
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        @(posedge s_clk);
        while (s_ready !== 1'b1) @(posedge s_clk);

        // Directed handshake-response stall on normal beat
        s_data  <= calc_cdc_word(16'd35, 16'd2, 16'd6);
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        #0.2 force u_cdc.full = 1'b1;
        @(posedge s_clk);
        #0.2;
        if (s_ready === 1'b0) hit_mid_beat_stall = 1'b1;
        repeat (3) @(posedge s_clk);
        #0.2 release u_cdc.full;
        @(posedge s_clk);
        while (s_ready !== 1'b1) @(posedge s_clk);

        for (w_s = 3; w_s <= 4; w_s = w_s + 1) begin
            s_data  <= calc_cdc_word(16'd35, w_s[15:0], 16'd6);
            s_valid <= 1'b1;
            s_last  <= 1'b0;
            @(posedge s_clk);
            while (s_ready !== 1'b1) @(posedge s_clk);
        end

        // Directed handshake-response stall on final s_last=1 beat
        s_data  <= calc_cdc_word(16'd35, 16'd5, 16'd6);
        s_valid <= 1'b1;
        s_last  <= 1'b1;
        #0.2 force u_cdc.full = 1'b1;
        @(posedge s_clk);
        #0.2;
        if (s_ready === 1'b0) hit_last_beat_stall = 1'b1;
        repeat (3) @(posedge s_clk);
        #0.2 release u_cdc.full;
        @(posedge s_clk);
        while (s_ready !== 1'b1) @(posedge s_clk);

        s_valid <= 1'b0;
        s_last  <= 1'b0;
        repeat (2) @(posedge s_clk);

        // Packet #36 (1-word boundary packet)
        send_good_cdc_pkt(16'd36, 16'd1);

        wait(good_pkts_rx == 32'd36);
        repeat (10) @(posedge m_clk);

        target_hit_ok = hit_rst_busy_guard && hit_natural_admit_low &&
                        hit_mid_beat_stall && hit_last_beat_stall;
        pass_ok       = target_hit_ok &&
                        (!sticky_unexp_bridge_err) &&
                        (good_pkts_rx  == 32'd36) &&
                        (dropped_cnt   == 32'd2)  &&
                        (overflow_cnt  == 32'd1)  &&
                        (underflow_cnt == 32'd0)  &&
                        (source_occ    == 13'd0)  &&
                        (rx_err_cnt    == 32'd0);
        done_ok       = 1'b1;
    end

endmodule


// ===========================================================================
// MODULE 2 (U1): 4,096-WORD FIFO ADMISSION PEAK (4,000W) & 31-OUTSTANDING
//                BRIDGE DESCRIPTOR QUEUE / MID-DRAIN RESET REPLAY HARNESS
//
// Module Function & Parameter Basis:
//   - Exercises eth_packet_cdc (DATA_DEPTH = 4096, MAX_PACKET_WORDS = 512)
//     at 4,000-word natural FIFO occupancy (8 x 500-word packets > 3,582-word
//     admission threshold) with zero internal full-flag forces.
//   - Proves 31-packet outstanding saturation (1 active packet + 30 queued
//     descriptors, desc_count == 30), sticky error latches across mid-packet
//     reset purge, first-word m_last==0 integrity, and testbench-driven replay
//     of uncommitted packets (IDs 22..40 + fresh ID 41).
// ===========================================================================
module batch2_eth_cdc_pressure_harness (
    input  wire        start_run,
    output reg         done_ok                   = 1'b0,
    output reg         pass_ok                   = 1'b0,
    output reg         target_hit_ok             = 1'b0,
    output reg  [12:0] peak_phys_occ_words       = 13'd0,
    output reg  [31:0] outstanding_pkts_at_pause = 32'd0,
    output reg  [5:0]  desc_cnt_at_pause         = 6'd0,
    output reg  [31:0] good_pkts_rx              = 32'd0,
    output reg  [31:0] tb_replayed_pkts_cnt      = 32'd0,
    output wire        sticky_bridge_err,
    output reg  [31:0] rx_err_cnt                = 32'd0
);

    reg         s_clk    = 1'b0;
    reg         m_clk    = 1'b0;
    reg         s_rst_n  = 1'b0;
    reg         m_rst_n  = 1'b0;
    reg         por_done = 1'b0;

    always #1.551 s_clk = ~s_clk;
    always #1.600 m_clk = ~m_clk;

    reg  [31:0] s_data  = 32'd0;
    reg         s_valid = 1'b0;
    reg         s_last  = 1'b0;
    reg         m_ready = 1'b0;

    wire [31:0] m_data;
    wire        m_valid;
    wire        m_last;
    wire [31:0] dropped_cnt;
    wire [31:0] overflow_cnt;
    wire [31:0] underflow_cnt;
    wire [12:0] source_occ;
    wire        s_ready;
    wire        s_rst_busy;
    wire        m_rst_busy;

    eth_packet_cdc #(
        .DATA_WIDTH               (32),
        .DATA_DEPTH               (4096),
        .MAX_PACKET_WORDS         (512),
        .END_ON_VALID_GAP         (1),
        .OUTPUT_PACKET_GAP_CYCLES (4),
        .USE_S_READY_HANDSHAKE    (1)
    ) u_cdc_press (
        .s_clk            (s_clk),
        .s_rst_n          (s_rst_n),
        .m_clk            (m_clk),
        .m_rst_n          (m_rst_n),
        .s_data           (s_data),
        .s_valid          (s_valid),
        .s_last           (s_last),
        .m_data           (m_data),
        .m_valid          (m_valid),
        .m_last           (m_last),
        .m_ready          (m_ready),
        .dropped_packets  (dropped_cnt),
        .overflow_words   (overflow_cnt),
        .underflow_count  (underflow_cnt),
        .source_occupancy (source_occ),
        .s_ready          (s_ready),
        .s_rst_busy       (s_rst_busy),
        .m_rst_busy       (m_rst_busy)
    );

    function [31:0] calc_press_word(input [15:0] pkt_id, input [15:0] w_idx, input [15:0] tot_w);
        begin
            if (w_idx == 16'd0)                calc_press_word = {16'hF110, pkt_id};
            else if (w_idx == (tot_w - 16'd1)) calc_press_word = {16'hEE0F, pkt_id} ^ {16'd0, tot_w};
            else                               calc_press_word = ({pkt_id, w_idx} ^ 32'h3CC3_A55A) + {16'd0, pkt_id};
        end
    endfunction

    reg [15:0] press_pkt_len [0:63];
    reg [15:0] rx_exp_id           = 16'd1;
    reg [15:0] rx_w_idx            = 16'd0;
    reg [15:0] rx_cur_len          = 16'd0;
    reg        rx_in_pkt           = 1'b0;
    reg [7:0]  rx_idle_gap         = 8'd10;
    reg        allow_mid_pkt_abort = 1'b0;
    reg [31:0] aborted_mid_pkt_cnt = 32'd0;

    // Sticky bridge error latches (never cleared by mid-run reset!) & accepted counter
    reg        sticky_src_err      = 1'b0;
    reg        sticky_dst_err      = 1'b0;
    reg [31:0] accepted_pkts_src   = 32'd0;
    assign sticky_bridge_err       = sticky_src_err | sticky_dst_err;

    integer init_u1;
    initial begin
        for (init_u1 = 0; init_u1 < 64; init_u1 = init_u1 + 1)
            press_pkt_len[init_u1] = 16'd0;
    end

    // Source-domain peak occupancy, accepted packet counter & sticky error monitor
    always @(posedge s_clk) begin
        if (!s_rst_n && !por_done) begin
            peak_phys_occ_words <= 13'd0;
            accepted_pkts_src   <= 32'd0;
            sticky_src_err      <= 1'b0;
        end else begin
            if (source_occ > peak_phys_occ_words)
                peak_phys_occ_words <= source_occ;
            if (s_valid && s_ready && s_last)
                accepted_pkts_src <= accepted_pkts_src + 32'd1;
            if (por_done && ((dropped_cnt != 32'd0) || (overflow_cnt != 32'd0)))
                sticky_src_err <= 1'b1;
        end
    end

    // Consistent AXI-like Consumer with first-word m_last==0 verification & sticky underflow latch
    always @(posedge m_clk) begin
        if (por_done && (underflow_cnt != 32'd0))
            sticky_dst_err <= 1'b1;

        if (!m_rst_n && !por_done) begin
            good_pkts_rx        <= 32'd0;
            rx_err_cnt          <= 32'd0;
            rx_exp_id           <= 16'd1;
            rx_w_idx            <= 16'd0;
            rx_cur_len          <= 16'd0;
            rx_in_pkt           <= 1'b0;
            rx_idle_gap         <= 8'd10;
            aborted_mid_pkt_cnt <= 32'd0;
            sticky_dst_err      <= 1'b0;
        end else if (!m_rst_n && por_done) begin
            if (rx_in_pkt) begin
                if (allow_mid_pkt_abort)
                    aborted_mid_pkt_cnt <= aborted_mid_pkt_cnt + 32'd1;
                else
                    rx_err_cnt <= rx_err_cnt + 32'd1;
            end
            rx_in_pkt   <= 1'b0;
            rx_w_idx    <= 16'd0;
            rx_idle_gap <= 8'd10;
        end else if (m_valid && m_ready) begin
            if (!rx_in_pkt) begin
                if ((good_pkts_rx > 32'd0) && (rx_idle_gap < 8'd4))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                if ((m_data[31:16] !== 16'hF110) || (m_data[15:0] !== rx_exp_id) ||
                    (press_pkt_len[rx_exp_id[5:0]] == 16'd0))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                rx_cur_len <= press_pkt_len[rx_exp_id[5:0]];
                if (press_pkt_len[rx_exp_id[5:0]] == 16'd1) begin
                    if (!m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    good_pkts_rx <= good_pkts_rx + 32'd1;
                    rx_exp_id    <= rx_exp_id + 16'd1;
                    rx_in_pkt    <= 1'b0;
                    rx_w_idx     <= 16'd0;
                    rx_idle_gap  <= 8'd0;
                end else begin
                    // Explicit check: m_last MUST be 0 on word 0 when packet length > 1 word!
                    if (m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    rx_in_pkt <= 1'b1;
                    rx_w_idx  <= 16'd1;
                end
            end else begin
                if (m_data !== calc_press_word(rx_exp_id, rx_w_idx, rx_cur_len))
                    rx_err_cnt <= rx_err_cnt + 32'd1;

                if ((rx_w_idx + 16'd1) == rx_cur_len) begin
                    if (!m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    good_pkts_rx <= good_pkts_rx + 32'd1;
                    rx_exp_id    <= rx_exp_id + 16'd1;
                    rx_in_pkt    <= 1'b0;
                    rx_w_idx     <= 16'd0;
                    rx_idle_gap  <= 8'd0;
                end else begin
                    if (m_last) rx_err_cnt <= rx_err_cnt + 32'd1;
                    rx_w_idx <= rx_w_idx + 16'd1;
                end
            end
        end else if (!m_valid) begin
            if (rx_idle_gap < 8'd250)
                rx_idle_gap <= rx_idle_gap + 8'd1;
        end
    end

    task send_press_pkt(input [15:0] pkt_id, input [15:0] tot_w);
        integer wi;
        begin
            press_pkt_len[pkt_id[5:0]] = tot_w;
            for (wi = 0; wi < tot_w; wi = wi + 1) begin
                s_data  <= calc_press_word(pkt_id, wi[15:0], tot_w);
                s_valid <= 1'b1;
                s_last  <= (wi == (tot_w - 1));
                @(posedge s_clk);
                while (s_ready !== 1'b1) @(posedge s_clk);
            end
            s_valid <= 1'b0;
            s_last  <= 1'b0;
            repeat (2) @(posedge s_clk);
        end
    endtask

    reg hit_phys_data_cap   = 1'b0;
    reg hit_31pkt_queue_cap = 1'b0;
    reg hit_reset_purge     = 1'b0;
    reg pre_rst_err_clean   = 1'b0;
    integer p_i;

    initial begin
        wait(start_run === 1'b1);
        s_rst_n  = 1'b0;
        m_rst_n  = 1'b0;
        m_ready  = 1'b0;
        por_done = 1'b0;
        #100;
        @(posedge s_clk);
        s_rst_n <= 1'b1;
        m_rst_n <= 1'b1;
        wait((s_rst_busy === 1'b0) && (m_rst_busy === 1'b0));
        por_done = 1'b1;
        repeat (4) @(posedge s_clk);

        // PHASE 1: 4,096-Word FIFO Admission Test at 4,000-Word Peak Occupancy (8 x 500W)
        for (p_i = 1; p_i <= 8; p_i = p_i + 1) begin
            send_press_pkt(p_i[15:0], 16'd500);
        end
        repeat (8) @(posedge s_clk);
        #0.2;
        if ((s_ready === 1'b0) && (source_occ == 13'd4000) && (source_occ > 13'd3582))
            hit_phys_data_cap = 1'b1;

        press_pkt_len[9] = 16'd100;
        s_data  <= calc_press_word(16'd9, 16'd0, 16'd100);
        s_valid <= 1'b1;
        s_last  <= 1'b0;
        repeat (6) @(posedge s_clk);
        @(posedge m_clk);
        m_ready <= 1'b1;

        while (s_ready !== 1'b1) @(posedge s_clk);
        for (p_i = 1; p_i < 100; p_i = p_i + 1) begin
            s_data  <= calc_press_word(16'd9, p_i[15:0], 16'd100);
            s_valid <= 1'b1;
            s_last  <= (p_i == 99);
            @(posedge s_clk);
            while (s_ready !== 1'b1) @(posedge s_clk);
        end
        s_valid <= 1'b0;
        s_last  <= 1'b0;

        wait((good_pkts_rx == 32'd9) && (source_occ == 13'd0));
        repeat (10) @(posedge m_clk);

        // PHASE 2: 31-Outstanding Bridge Queue Saturation (desc_count==30) + Mid-Drain Reset
        @(posedge m_clk);
        m_ready <= 1'b0;
        repeat (4) @(posedge s_clk);

        for (p_i = 10; p_i <= 40; p_i = p_i + 1) begin
            send_press_pkt(p_i[15:0], 16'd16);
        end
        repeat (8) @(posedge s_clk);
        #0.2;
        outstanding_pkts_at_pause = accepted_pkts_src - good_pkts_rx; // 40 - 9 = 31
        desc_cnt_at_pause         = u_cdc_press.desc_count;          // 30 queued descriptors
        if ((s_ready === 1'b0) &&
            (outstanding_pkts_at_pause == 32'd31) &&
            (desc_cnt_at_pause == 6'd30)) begin
            hit_31pkt_queue_cap = 1'b1;
        end

        @(posedge m_clk);
        m_ready <= 1'b1;
        wait((good_pkts_rx == 32'd21) && (rx_in_pkt === 1'b1) && (rx_w_idx == 16'd6));
        #0.2;
        pre_rst_err_clean = (dropped_cnt == 32'd0) &&
                            (overflow_cnt == 32'd0) &&
                            (underflow_cnt == 32'd0) &&
                            (!sticky_bridge_err);

        @(posedge m_clk);
        allow_mid_pkt_abort <= 1'b1;
        m_rst_n             <= 1'b0;
        repeat (4) @(posedge m_clk);
        m_rst_n             <= 1'b1;

        wait(s_rst_busy === 1'b1);
        #0.2;
        if ((s_rst_busy === 1'b1) && (s_ready === 1'b0))
            hit_reset_purge = 1'b1;

        wait((s_rst_busy === 1'b0) && (m_rst_busy === 1'b0));
        @(posedge m_clk);
        allow_mid_pkt_abort <= 1'b0;
        repeat (4) @(posedge s_clk);

        // TB-driven post-reset replay of uncommitted IDs 22..40 + fresh ID 41
        for (p_i = 22; p_i <= 40; p_i = p_i + 1) begin
            send_press_pkt(p_i[15:0], 16'd16);
            tb_replayed_pkts_cnt = tb_replayed_pkts_cnt + 32'd1;
        end
        send_press_pkt(16'd41, 16'd16);

        wait((good_pkts_rx == 32'd41) && (source_occ == 13'd0));
        repeat (10) @(posedge m_clk);

        target_hit_ok = hit_phys_data_cap && hit_31pkt_queue_cap &&
                        hit_reset_purge && pre_rst_err_clean &&
                        (aborted_mid_pkt_cnt == 32'd1);
        pass_ok       = target_hit_ok &&
                        (!sticky_bridge_err) &&
                        (peak_phys_occ_words       == 13'd4000) &&
                        (outstanding_pkts_at_pause == 32'd31)   &&
                        (desc_cnt_at_pause         == 6'd30)    &&
                        (tb_replayed_pkts_cnt      == 32'd19)   &&
                        (good_pkts_rx              == 32'd41)   &&
                        (dropped_cnt               == 32'd0)    &&
                        (overflow_cnt              == 32'd0)    &&
                        (underflow_cnt             == 32'd0)    &&
                        (source_occ                == 13'd0)    &&
                        (rx_err_cnt                == 32'd0);
        done_ok       = 1'b1;
    end

endmodule


// ===========================================================================
// MODULE 3: EXTERNAL SFP1 10GBASE-R NIC, SCOREBOARD & ISOLATED C3 TELEMETRY
//
// Module Function & Parameter Basis:
//   - Instantiates an external SFP1 10GBASE-R PCS/PMA partner NIC
//     (eth_rx_front_end_top with RUN_MODE = 0) and XGMII encoder driving
//     unique-ID Ethernet packets (475-word = 1,900B single-segment and
//     500-word = 2,000B dual-segment with structural 0xB21D / 0xFA11 markers).
//   - Monitors formatted XGMII TX egress ('pc2_xgmii_txd/txc') in the single
//     'dut_eth_dp_clk' clock domain for strict packet ordering, zero duplicates,
//     word-by-word integrity, and legal XGMII control characters.
//   - Provides dedicated enable/clear C3 race telemetry separating near-tail
//     pre-'/T/' epoch cutoffs (C3-A) from genuinely observed '/T/' vs. epoch
//     closure races (C3-B) with exact cycle numbers ('c3_term_obs_cyc' and
//     'c3_epoch_close_cyc') and before / same-edge / after-close flags.
// ===========================================================================
module batch2_pc1_nic_and_scoreboard (
    input  wire        clk_100m,
    input  wire        clk_wiz_locked,
    input  wire        dut_tx0_clk,
    input  wire        dut_rst_n,
    input  wire        fso_refclk_p,
    input  wire        fso_refclk_n,
    input  wire        tb_eth_speedup,

    // SFP1 Serial Link (DUT <-> External Partner NIC)
    input  wire        dut_sfp1_txp,
    input  wire        dut_sfp1_txn,
    output wire        pc_nic_txp,
    output wire        pc_nic_txn,

    // Partner NIC Exported Clock & Steady Lock Flags
    output wire        pc_nic_clk,
    output wire        pc_nic_rst_n,
    output wire        dut_eth_steady_locked,
    output wire        pc_eth_steady_locked,

    // DUT Egress Health & XGMII Observation Boundary (u_dut.pc2_xgmii_txd/txc)
    input  wire        dut_qpll0_lock,
    input  wire        dut_eth_resetdone,
    input  wire        dut_eth_txuserrdy,
    input  wire        dut_eth_dp_clk,
    input  wire        dut_eth_dp_rst_n,
    input  wire        dut_eth_pcs_lock,
    input  wire        dut_egr_epoch_healthy,
    input  wire        dut_fmt_rst_n,
    input  wire        allow_sfp1_abort_window,
    input  wire        c3_race_mon_en,
    input  wire        c3_race_mon_clr,
    input  wire [31:0] pc2_xgmii_txd,
    input  wire [3:0]  pc2_xgmii_txc,

    // Single-Domain Scoreboard Telemetry Outputs
    output reg  [31:0] scb_sent_pkt_cnt              = 32'd0,
    output reg  [31:0] scb_clean_pkt_cnt             = 32'd0,
    output reg  [31:0] scb_matched_words_cnt         = 32'd0,
    output reg  [31:0] scb_dup_pkt_err               = 32'd0,
    output reg  [31:0] scb_order_pkt_err             = 32'd0,
    output reg  [31:0] scb_word_mismatch_err         = 32'd0,
    output reg  [31:0] scb_healthy_xgmii_err         = 32'd0,
    output reg  [31:0] scb_aborted_fault_burst       = 32'd0,
    output reg  [15:0] scb_last_clean_pkt_id         = 16'hFFFF,

    // Dedicated C3 Receiver-Domain Race Telemetry (Separated C3-A Tail vs C3-B '/T/' Race)
    output reg         c3_obs_term_before_close      = 1'b0,
    output reg         c3_obs_term_at_or_after_close = 1'b0,
    output reg         c3_cutoff_near_tail_pre_term  = 1'b0,
    output reg  [15:0] c3_term_to_cutoff_cycles      = 16'hFFFF,
    output reg  [15:0] c3_close_to_term_cycles       = 16'hFFFF,
    output reg  [15:0] c3_rem_words_at_cutoff        = 16'hFFFF,

    // [Rev 1.3] Explicit C3-B Cycle Timestamps & Exact Ordering Outputs
    output reg         c3_term_obs_valid             = 1'b0,
    output reg         c3_epoch_close_valid          = 1'b0,
    output reg         c3_obs_term_same_cycle        = 1'b0,
    output reg         c3_obs_term_after_close       = 1'b0,
    output reg  [31:0] c3_term_obs_cyc               = 32'd0,
    output reg  [31:0] c3_epoch_close_cyc            = 32'd0
);

    wire [7:0]  pc_nic_status;
    wire        pc_nic_resetdone;
    wire        pc_nic_txuserrdy;
    wire        pc_nic_qpll_lock;

    reg  [31:0] pc1_axis_tdata  = 32'd0;
    reg  [3:0]  pc1_axis_tkeep  = 4'hF;
    reg         pc1_axis_tvalid = 1'b0;
    reg         pc1_axis_tlast  = 1'b0;
    wire        pc1_axis_tready;
    wire [31:0] pc1_xgmii_txd;
    wire [3:0]  pc1_xgmii_txc;

    reg  [6:0]  pc_nic_por_cnt = 7'd0;
    reg         pc_nic_rst     = 1'b1;
    always @(posedge clk_100m) begin
        if (!clk_wiz_locked) begin
            pc_nic_por_cnt <= 7'd0;
            pc_nic_rst     <= 1'b1;
        end else if (pc_nic_por_cnt < 7'd48) begin
            pc_nic_por_cnt <= pc_nic_por_cnt + 7'd1;
            pc_nic_rst     <= 1'b1;
        end else begin
            pc_nic_rst     <= 1'b0;
        end
    end

    xgmii_tx_encoder u_pc1_xgmii_enc (
        .clk           (pc_nic_clk),
        .rst_n         (pc_nic_rst_n),
        .s_axis_tdata  (pc1_axis_tdata),
        .s_axis_tkeep  (pc1_axis_tkeep),
        .s_axis_tvalid (pc1_axis_tvalid),
        .s_axis_tlast  (pc1_axis_tlast),
        .s_axis_tready (pc1_axis_tready),
        .xgmii_txd     (pc1_xgmii_txd),
        .xgmii_txc     (pc1_xgmii_txc)
    );

    eth_rx_front_end_top #(
        .RUN_MODE (0)
    ) u_pc_sfp_nic (
        .clk                 (dut_tx0_clk),
        .rst_n               (dut_rst_n),
        .xgmii_rxd           (32'd0),
        .xgmii_rxc           (4'd0),
        .backend_xgmii_txd   (pc1_xgmii_txd),
        .backend_xgmii_txc   (pc1_xgmii_txc),
        .fso_data_out        (),
        .fso_valid           (),
        .fso_last            (),
        .fso_ready           (1'b1),
        .seg_valid_bytes     (),
        .refclk_p            (fso_refclk_p),
        .refclk_n            (fso_refclk_n),
        .reset               (pc_nic_rst),
        .dclk                (clk_100m),
        .sfp_signal_detect   (1'b1),
        .sim_speedup_control (tb_eth_speedup),
        .rxp                 (dut_sfp1_txp),
        .rxn                 (dut_sfp1_txn),
        .txp                 (pc_nic_txp),
        .txn                 (pc_nic_txn),
        .phy_tx_disable      (),
        .eth_datapath_clk    (pc_nic_clk),
        .eth_datapath_rst_n  (pc_nic_rst_n),
        .shared_qpll0_clk    (),
        .shared_qpll0_refclk (),
        .shared_qpll0_lock   (pc_nic_qpll_lock),
        .eth_core_status     (pc_nic_status),
        .eth_resetdone       (pc_nic_resetdone),
        .eth_txuserrdy       (pc_nic_txuserrdy)
    );

    always @(posedge pc_nic_clk) begin
        if ((pc_nic_rst_n === 1'b1) && pc1_axis_tvalid && pc1_axis_tready && pc1_axis_tlast)
            scb_sent_pkt_cnt <= scb_sent_pkt_cnt + 32'd1;
    end

    reg [8:0] dut_steady_cnt = 9'd0;
    reg [8:0] pc_steady_cnt  = 9'd0;
    assign dut_eth_steady_locked = (dut_steady_cnt == 9'd400);
    assign pc_eth_steady_locked  = (pc_steady_cnt  == 9'd400);

    always @(posedge clk_100m) begin
        if ((dut_qpll0_lock === 1'b1) && (dut_eth_resetdone === 1'b1) &&
            (dut_eth_txuserrdy === 1'b1) && (dut_eth_dp_rst_n === 1'b1) &&
            (dut_eth_pcs_lock === 1'b1)) begin
            if (dut_steady_cnt < 9'd400) dut_steady_cnt <= dut_steady_cnt + 9'd1;
        end else begin
            dut_steady_cnt <= 9'd0;
        end

        if ((pc_nic_qpll_lock === 1'b1) && (pc_nic_resetdone === 1'b1) &&
            (pc_nic_txuserrdy === 1'b1) && (pc_nic_rst_n === 1'b1) &&
            (pc_nic_status[0] === 1'b1)) begin
            if (pc_steady_cnt < 9'd400) pc_steady_cnt <= pc_steady_cnt + 9'd1;
        end else begin
            pc_steady_cnt <= 9'd0;
        end
    end

    function [31:0] build_rec_pkt_word(
        input [15:0] pkt_id,
        input [15:0] w_idx,
        input [15:0] total_words
    );
        begin
            if (w_idx == 16'd0)                      build_rec_pkt_word = 32'hDA02_0304;
            else if (w_idx == 16'd1)                 build_rec_pkt_word = 32'h0506_5A01;
            else if (w_idx == 16'd2)                 build_rec_pkt_word = 32'h0203_0800;
            else if (w_idx == 16'd3)                 build_rec_pkt_word = {16'hB21D, pkt_id};
            else if (w_idx == 16'd4)                 build_rec_pkt_word = {~pkt_id, pkt_id} ^ 32'hA55A_3CC3;
            else if (w_idx == 16'd5)                 build_rec_pkt_word = {8'hFB, 8'hFD, pkt_id};
            else if (w_idx == 16'd9)                 build_rec_pkt_word = "Kook";
            else if (w_idx == 16'd10)                build_rec_pkt_word = "min ";
            else if (w_idx == 16'd11)                build_rec_pkt_word = "FSO ";
            else if (w_idx == (total_words - 16'd2)) build_rec_pkt_word = {16'hFA11, pkt_id};
            else if (w_idx == (total_words - 16'd1)) build_rec_pkt_word = 32'hDEAD_BEEF;
            else                                     build_rec_pkt_word = ({pkt_id, w_idx} ^ 32'h5C3A_96E1) + {16'd0, pkt_id};
        end
    endfunction

    reg [15:0] expected_len_by_id [0:255];
    reg [31:0] saved_words_0_to_2 [0:2];

    integer init_scb;
    initial begin
        for (init_scb = 0; init_scb < 256; init_scb = init_scb + 1)
            expected_len_by_id[init_scb] = 16'd0;
        saved_words_0_to_2[0] = 32'd0;
        saved_words_0_to_2[1] = 32'd0;
        saved_words_0_to_2[2] = 32'd0;
    end

    task send_unique_pkt(input [15:0] pkt_id, input [15:0] total_words);
        integer w;
        begin
            expected_len_by_id[pkt_id[7:0]] = total_words;
            for (w = 0; w < total_words; w = w + 1) begin
                pc1_axis_tdata  <= build_rec_pkt_word(pkt_id, w[15:0], total_words);
                pc1_axis_tkeep  <= 4'hF;
                pc1_axis_tvalid <= 1'b1;
                pc1_axis_tlast  <= (w == (total_words - 1));
                @(posedge pc_nic_clk);
                while (pc1_axis_tready !== 1'b1) @(posedge pc_nic_clk);
            end
            pc1_axis_tvalid <= 1'b0;
            pc1_axis_tlast  <= 1'b0;
            repeat (4) @(posedge pc_nic_clk);
        end
    endtask

    localparam [2:0] XG_IDLE = 3'd0,
                     XG_SFD  = 3'd1,
                     XG_DATA = 3'd2,
                     XG_TERM = 3'd3,
                     XG_IPG  = 3'd4;

    reg [2:0]   xg_state              = XG_IDLE;
    reg [255:0] pkt_seen_bitmap       = 256'd0;
    reg [15:0]  exp_next_clean_id     = 16'd0;
    reg [15:0]  cur_rx_pkt_id         = 16'd0;
    reg [15:0]  cur_rx_target_len     = 16'd500;
    reg [15:0]  cur_word_idx          = 16'd0;
    reg         cur_pkt_word_bad      = 1'b0;
    reg [1:0]   xg_ipg_cnt            = 2'd0;

    // [Rev 1.2 & Rev 1.3] Isolated Cycle-Exact C3 Race Counters & Post-Close '/T/' Detector
    reg [31:0]  c3_dp_cyc_cnt         = 32'd0;
    reg         prev_commit_gate_open = 1'b0;
    reg         last_open_term_valid  = 1'b0;
    reg [31:0]  last_open_term_cyc    = 32'd0;
    reg [15:0]  cyc_since_clean_term  = 16'd1000;
    reg         post_close_tail_act   = 1'b0;
    reg [15:0]  post_close_rem_data   = 16'd0;
    reg [15:0]  cyc_after_epoch_close = 16'd1000;

    // Separate formatter bus liveness from epoch commit-gate eligibility so physical '/T/'
    // emitted on or shortly after PCS/epoch cutoff (prior to formatter reset) is observed!
    wire fmt_bus_alive        = (dut_eth_dp_rst_n === 1'b1) && (dut_fmt_rst_n === 1'b1);
    wire sfp1_link_healthy    = fmt_bus_alive && (dut_eth_pcs_lock === 1'b1);
    wire commit_gate_open     = sfp1_link_healthy && (dut_egr_epoch_healthy === 1'b1);
    wire commit_gate_fell_now = prev_commit_gate_open && (!commit_gate_open);
    wire xg_raw_term_bus      = fmt_bus_alive &&
                                (pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_07FD);
    wire xg_term_char_now     = sfp1_link_healthy && (xg_state == XG_TERM) && xg_raw_term_bus;

    always @(posedge dut_eth_dp_clk) begin
        prev_commit_gate_open <= commit_gate_open;

        if (c3_race_mon_clr) begin
            c3_dp_cyc_cnt                 <= 32'd0;
            last_open_term_valid          <= 1'b0;
            last_open_term_cyc            <= 32'd0;
            cyc_since_clean_term          <= 16'd1000;
            post_close_tail_act           <= 1'b0;
            post_close_rem_data           <= 16'd0;
            cyc_after_epoch_close         <= 16'd1000;
            c3_obs_term_before_close      <= 1'b0;
            c3_obs_term_at_or_after_close <= 1'b0;
            c3_cutoff_near_tail_pre_term  <= 1'b0;
            c3_term_to_cutoff_cycles      <= 16'hFFFF;
            c3_close_to_term_cycles       <= 16'hFFFF;
            c3_rem_words_at_cutoff        <= 16'hFFFF;
            c3_term_obs_valid             <= 1'b0;
            c3_epoch_close_valid          <= 1'b0;
            c3_obs_term_same_cycle        <= 1'b0;
            c3_obs_term_after_close       <= 1'b0;
            c3_term_obs_cyc               <= 32'd0;
            c3_epoch_close_cyc            <= 32'd0;
        end else begin
            c3_dp_cyc_cnt <= c3_dp_cyc_cnt + 32'd1;

            // Load 16'd1 on clean '/T/' so the immediately following clock edge reads exact distance = 1!
            if (xg_term_char_now && commit_gate_open && (!cur_pkt_word_bad)) begin
                last_open_term_valid <= 1'b1;
                last_open_term_cyc   <= c3_dp_cyc_cnt;
                cyc_since_clean_term <= 16'd1;
            end else if (cyc_since_clean_term < 16'd1000) begin
                cyc_since_clean_term <= cyc_since_clean_term + 16'd1;
            end

            if (c3_race_mon_en) begin
                if (commit_gate_fell_now && (!c3_epoch_close_valid)) begin
                    c3_epoch_close_valid <= 1'b1;
                    c3_epoch_close_cyc   <= c3_dp_cyc_cnt;

                    if ((xg_state == XG_TERM) && xg_raw_term_bus && (!cur_pkt_word_bad)) begin
                        // Ordering 2: Physical '/T/' observed on the EXACT clock edge commit gate closed
                        c3_term_obs_valid             <= 1'b1;
                        c3_term_obs_cyc               <= c3_dp_cyc_cnt;
                        c3_obs_term_same_cycle        <= 1'b1;
                        c3_obs_term_at_or_after_close <= 1'b1;
                        c3_close_to_term_cycles       <= 16'd0;
                    end else if (last_open_term_valid && (cyc_since_clean_term <= 16'd24)) begin
                        // Ordering 1: Physical '/T/' observed 1..24 cycles BEFORE commit gate closed
                        c3_term_obs_valid        <= 1'b1;
                        c3_term_obs_cyc          <= last_open_term_cyc;
                        c3_obs_term_before_close <= 1'b1;
                        c3_term_to_cutoff_cycles <= cyc_since_clean_term;
                    end else begin
                        // Cutoff occurred prior to '/T/': record C3-A near-tail status and arm post-close
                        // '/T/' detector while formatter remains out of reset!
                        if (((xg_state == XG_TERM) && (!cur_pkt_word_bad)) ||
                            ((xg_state == XG_DATA) && (!cur_pkt_word_bad) &&
                             ((cur_word_idx + 16'd24) >= cur_rx_target_len))) begin
                            c3_cutoff_near_tail_pre_term <= 1'b1;
                            c3_rem_words_at_cutoff       <= (xg_state == XG_TERM) ?
                                                            16'd0 : (cur_rx_target_len - cur_word_idx);

                            if ((xg_state == XG_DATA) && fmt_bus_alive && (pc2_xgmii_txc === 4'b0000)) begin
                                post_close_tail_act   <= 1'b1;
                                cyc_after_epoch_close <= 16'd1;
                                if ((cur_word_idx + 16'd1) >= cur_rx_target_len)
                                    post_close_rem_data <= 16'd0;
                                else
                                    post_close_rem_data <= cur_rx_target_len - (cur_word_idx + 16'd1);
                            end
                        end
                    end
                end else if (post_close_tail_act) begin
                    if (!fmt_bus_alive || commit_gate_open || (cyc_after_epoch_close > 16'd24)) begin
                        post_close_tail_act <= 1'b0;
                    end else if (post_close_rem_data > 16'd0) begin
                        if (pc2_xgmii_txc === 4'b0000) begin
                            post_close_rem_data   <= post_close_rem_data - 16'd1;
                            cyc_after_epoch_close <= cyc_after_epoch_close + 16'd1;
                        end else begin
                            post_close_tail_act   <= 1'b0;
                        end
                    end else begin
                        // Exact post-close '/T/' beat reached while formatter is still active
                        if (xg_raw_term_bus) begin
                            // Ordering 3: Physical '/T/' genuinely observed 1..24 cycles AFTER epoch closed
                            c3_term_obs_valid             <= 1'b1;
                            c3_term_obs_cyc               <= c3_dp_cyc_cnt;
                            c3_obs_term_after_close       <= 1'b1;
                            c3_obs_term_at_or_after_close <= 1'b1;
                            c3_close_to_term_cycles       <= cyc_after_epoch_close;
                        end
                        post_close_tail_act <= 1'b0;
                    end
                end
            end
        end

        if (!sfp1_link_healthy) begin
            if ((xg_state == XG_SFD) || (xg_state == XG_DATA) || (xg_state == XG_TERM)) begin
                if (allow_sfp1_abort_window)
                    scb_aborted_fault_burst <= scb_aborted_fault_burst + 32'd1;
                else
                    scb_healthy_xgmii_err   <= scb_healthy_xgmii_err + 32'd1;
            end
            xg_state <= XG_IDLE;
        end else begin
            case (xg_state)
                XG_IDLE: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_0707)) begin
                        // Legal XGMII idle
                    end else if ((pc2_xgmii_txc === 4'b0001) && (pc2_xgmii_txd === 32'h5555_55FB)) begin
                        if (dut_egr_epoch_healthy === 1'b1)
                            xg_state <= XG_SFD;
                    end else if (!allow_sfp1_abort_window) begin
                        scb_healthy_xgmii_err <= scb_healthy_xgmii_err + 32'd1;
                    end
                end

                XG_SFD: begin
                    if ((pc2_xgmii_txc === 4'b0000) && (pc2_xgmii_txd === 32'hD555_5555)) begin
                        cur_word_idx     <= 16'd0;
                        cur_pkt_word_bad <= 1'b0;
                        xg_state         <= XG_DATA;
                    end else if (allow_sfp1_abort_window && (dut_egr_epoch_healthy !== 1'b1)) begin
                        scb_aborted_fault_burst <= scb_aborted_fault_burst + 32'd1;
                        xg_state                <= XG_IDLE;
                    end else begin
                        scb_healthy_xgmii_err <= scb_healthy_xgmii_err + 32'd1;
                        xg_state              <= XG_IDLE;
                    end
                end

                XG_DATA: begin
                    if (pc2_xgmii_txc !== 4'b0000) begin
                        if (allow_sfp1_abort_window && (dut_egr_epoch_healthy !== 1'b1))
                            scb_aborted_fault_burst <= scb_aborted_fault_burst + 32'd1;
                        else
                            scb_healthy_xgmii_err   <= scb_healthy_xgmii_err + 32'd1;
                        xg_state <= XG_IDLE;
                    end else begin
                        if (cur_word_idx < 16'd3) begin
                            saved_words_0_to_2[cur_word_idx] <= pc2_xgmii_txd;
                            cur_word_idx                     <= cur_word_idx + 16'd1;
                        end else if (cur_word_idx == 16'd3) begin
                            cur_rx_pkt_id     <= pc2_xgmii_txd[15:0];
                            cur_rx_target_len <= expected_len_by_id[pc2_xgmii_txd[7:0]];
                            if ((pc2_xgmii_txd[31:16] !== 16'hB21D) ||
                                (expected_len_by_id[pc2_xgmii_txd[7:0]] == 16'd0) ||
                                (saved_words_0_to_2[0] !== 32'hDA02_0304) ||
                                (saved_words_0_to_2[1] !== 32'h0506_5A01) ||
                                (saved_words_0_to_2[2] !== 32'h0203_0800)) begin
                                cur_pkt_word_bad <= 1'b1;
                            end
                            cur_word_idx <= cur_word_idx + 16'd1;
                        end else begin
                            if (pc2_xgmii_txd !== build_rec_pkt_word(cur_rx_pkt_id, cur_word_idx, cur_rx_target_len))
                                cur_pkt_word_bad <= 1'b1;

                            if ((cur_word_idx + 16'd1) == cur_rx_target_len)
                                xg_state <= XG_TERM;
                            else
                                cur_word_idx <= cur_word_idx + 16'd1;
                        end
                    end
                end

                XG_TERM: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_07FD)) begin
                        if (dut_egr_epoch_healthy === 1'b1) begin
                            if (cur_pkt_word_bad)
                                scb_word_mismatch_err <= scb_word_mismatch_err + 32'd1;
                            if (cur_rx_pkt_id !== exp_next_clean_id)
                                scb_order_pkt_err <= scb_order_pkt_err + 32'd1;
                            if (pkt_seen_bitmap[cur_rx_pkt_id[7:0]] === 1'b1)
                                scb_dup_pkt_err <= scb_dup_pkt_err + 32'd1;

                            pkt_seen_bitmap[cur_rx_pkt_id[7:0]] <= 1'b1;
                            exp_next_clean_id                   <= exp_next_clean_id + 16'd1;
                            scb_clean_pkt_cnt                   <= scb_clean_pkt_cnt + 32'd1;
                            scb_matched_words_cnt               <= scb_matched_words_cnt + {16'd0, cur_rx_target_len};
                            scb_last_clean_pkt_id               <= cur_rx_pkt_id;
                            xg_ipg_cnt                          <= 2'd0;
                            xg_state                            <= XG_IPG;
                        end else if (allow_sfp1_abort_window) begin
                            scb_aborted_fault_burst <= scb_aborted_fault_burst + 32'd1;
                            xg_state                <= XG_IDLE;
                        end else begin
                            scb_healthy_xgmii_err <= scb_healthy_xgmii_err + 32'd1;
                            xg_state              <= XG_IDLE;
                        end
                    end else if (allow_sfp1_abort_window && (dut_egr_epoch_healthy !== 1'b1)) begin
                        scb_aborted_fault_burst <= scb_aborted_fault_burst + 32'd1;
                        xg_state                <= XG_IDLE;
                    end else begin
                        scb_healthy_xgmii_err <= scb_healthy_xgmii_err + 32'd1;
                        xg_state              <= XG_IDLE;
                    end
                end

                XG_IPG: begin
                    if ((pc2_xgmii_txc === 4'b1111) && (pc2_xgmii_txd === 32'h0707_0707)) begin
                        if (xg_ipg_cnt == 2'd2)
                            xg_state <= XG_IDLE;
                        else
                            xg_ipg_cnt <= xg_ipg_cnt + 2'd1;
                    end else if (!allow_sfp1_abort_window) begin
                        scb_healthy_xgmii_err <= scb_healthy_xgmii_err + 32'd1;
                        xg_state              <= XG_IDLE;
                    end else begin
                        xg_state <= XG_IDLE;
                    end
                end

                default: xg_state <= XG_IDLE;
            endcase
        end
    end

endmodule