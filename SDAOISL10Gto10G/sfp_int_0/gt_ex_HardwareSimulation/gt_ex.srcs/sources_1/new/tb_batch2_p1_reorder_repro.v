`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : tb_batch2_p1_reorder_repro
Description  : Priority-1 Baseline Diagnostic & Contract Verification Testbench
               for the Selective Repeat ARQ Receiver Reorder Window vs. Local
               ACK Generation & Sequence Recovery Progress (Batch 2 Tahap 5B).

Module Function & Parameter Basis:
  - Instantiates the unmodified production framing, deframing, ARQ control,
    16-slot reorder buffer, and Ethernet frame reassembly subsystem chain:
      1. ethernet_fso_framer       (SIM_MODE = 0, LOOPBACK_ARQ_DIRECT = 0)
      2. Controllable Optical Frame & Return-Feedback Channel Gate
      3. fso_ethernet_deframer     (SIM_MODE = 0, CLK_FREQ_HZ = 322,265,625 Hz)
      4. ethernet_frame_reassembly (SIM_MODE = 0, 32-slot egress ledger active)
  - All SDA OISL v2.1.2 Table 2-11 & Table 2-18 parameters remain locked to
    production defaults:
      * ARQ_SIM_SCALE_ENABLE = 0     (Normative frame-tick holdoff timer)
      * ARQ_HOLDOFF_CFG      = 8'd255
      * ARQ_HOLDOFF_MULT     = 16    (4,080 frames = 10.173888 ms)
      * ARQ_MAX_RETX         = 3'd5
      * NUM_SLOTS            = 16    (16-slot circular RX reorder window)
      * Single-segment 1,900-Byte (475-word) Ethernet packets mapping 1-to-1
        to 1,908-Byte (477-word) FSO DATA payloads + 4-Byte CRC-32 (478 words).
  - Evaluates four distinct TXFN sequence-distance scenarios without any force
    on internal RTL state or pointers:
      * Case D0  (seq_delta == 0 + Duplicate Re-ACK): Verifies in-order DATA
        RAM write, ACK(1), TX slot release, reassembly delivery, and subsequent
        duplicate S_EXEC_RETX re-ACK without redundant RAM write or duplication.
      * Case D1  (seq_delta == 1): Verifies out-of-order buffering behind a
        CRC-failed predecessor, output hold prior to predecessor completion,
        genuine S_EXEC_RETX resolution, and ordered 2-packet delivery.
      * Case D15 (seq_delta == 15): Verifies the upper boundary of the 16-slot
        window while an earlier OOO transaction (E0+1) occupies another slot,
        proving zero slot overwrite and ordered 3-packet delivery upon E0 replay.
      * Case D16 (seq_delta == 16): Evaluates BOTH out-of-window subcases:
          - D16-A/B (Pure 16-IDLE Outage Gap): Proves Table 2-18 seq_num match
            realignment when zero predecessor DATA frames are missing.
          - D16-C   (Missing Predecessor DATA @ E0 + Fresh DATA @ E0+16): Proves
            ACK(1) suppression, TX slot preservation, oow_pend queueing,
            automatic receiver-driven Deferred-NAK emission once E0 recovers,
            genuine S_EXEC_RETX of E0+16, and ordered 10/10 packet delivery.

Revision History:
  - Rev 1.0 (2026-11-12 KST) : Initial Priority-1 baseline reproduction and
    dual-contract verification testbench for TXFN distances 0, 1, 15, and 16
    with complete per-transaction probe logging for ETRI audit handover.
  - Rev 1.1 (2026-11-12 KST) : Recorded the post-D15 natural IDLE(E0+16)
    expected_txfn freeze explicitly instead of aborting on D16_EXP_ANCHOR,
    aligned Packet 7 queueing inside the (anchor+15) frame window so Case D16
    executes to full completion on both unpatched and patched RTL, and bound
    TX delete detection to the exact allocated ddr4_addr tag.
  - Rev 1.2 (2026-11-12 KST) : Added Case D16-C exercising out-of-window DATA
    arrival (TXFN = E0+16) behind an unrecovered predecessor DATA frame (E0),
    explicitly verifying ACK(1) suppression, TX retransmission slot retention,
    automatic window-open Deferred-NAK generation, S_EXEC_RETX replay of E0+16,
    and lossless ordered 10-packet reassembly delivery.
===========================================================================
*/

module tb_batch2_p1_reorder_repro ();

    // =========================================================================
    // 1. CLOCK, RESET & NORMATIVE 804-CYCLE (2.495 us) OPTICAL FRAME PACER
    // =========================================================================
    reg clk   = 1'b0;
    reg rst_n = 1'b0;

    // 322.265625 MHz nominal GTH user clock (~3.103 ns period; #1.552 ns half-period)
    always #1.552 clk = ~clk;

    // Models x_gth_logic cdc_ready cadence (~804 cycles/frame @ 322.265625 MHz)
    // Always remains 1'b1 while a frame is actively streaming so all 16 header
    // bytes and 478 payload words transfer contiguously without mid-frame stall.
    wire        tx_frame_in_flight;
    wire        snapshot_wr_busy;
    reg  [11:0] frame_pacer_cnt = 12'd804;
    wire        tx_trig_probe;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            frame_pacer_cnt <= 12'd804;
        end else if (tx_trig_probe) begin
            frame_pacer_cnt <= 12'd1;
        end else if (frame_pacer_cnt < 12'd804) begin
            frame_pacer_cnt <= frame_pacer_cnt + 12'd1;
        end
    end

    wire cdc1_pacer_ready = tx_frame_in_flight || (frame_pacer_cnt >= 12'd804);

    // =========================================================================
    // 2. UNMODIFIED PRODUCTION DUT CHAIN (FRAMER -> CHANNEL -> DEFRAMER -> REASM)
    // =========================================================================
    reg  [31:0] ing_eth_tdata   = 32'd0;
    reg         ing_eth_tvalid  = 1'b0;
    reg         ing_eth_tlast   = 1'b0;
    wire        ing_eth_tready;
    reg  [13:0] ing_seg_bytes   = 14'd1900;

    reg  [15:0] peer_fb_rxfn_r  = 16'd0;
    reg         peer_fb_ack_r   = 1'b0;
    reg         peer_fb_valid_r = 1'b0;

    wire [7:0]  tx_hdr_tdata;
    wire        tx_hdr_tvalid;
    wire        tx_hdr_tlast;
    wire [31:0] tx_pld_tdata;
    wire        tx_pld_tvalid;
    wire        tx_pld_tlast;
    wire        eth_data_err_unused;

    ethernet_fso_framer #(
        .SIM_MODE             (0),
        .LOOPBACK_ARQ_DIRECT  (0),
        .ARQ_SIM_SCALE_ENABLE (0),
        .ARQ_HOLDOFF_CFG      (8'd255),
        .ARQ_HOLDOFF_MULT     (16),
        .ARQ_MAX_RETX         (3'd5),
        .ARQ_HOLDOFF_TICKS    (16'd500)
    ) u_framer (
        .clk                  (clk),
        .rst_n                (rst_n),
        .tx_link_ready        (1'b1),
        .tx_frame_in_flight   (tx_frame_in_flight),
        .snapshot_wr_busy     (snapshot_wr_busy),
        .s_axis_eth_tdata     (ing_eth_tdata),
        .s_axis_eth_tvalid    (ing_eth_tvalid),
        .s_axis_eth_tlast     (ing_eth_tlast),
        .s_axis_eth_tready    (ing_eth_tready),
        .seg_valid_bytes      (ing_seg_bytes),
        .mgmt_trigger_1hz     (1'b0),
        .rx_phy_ts_sec        (6'd15),
        .rx_phy_ts_picosec    (40'd0),
        .tx_phy_ts_sec        (6'd15),
        .tx_phy_ts_picosec    (40'd0),
        .range_meters         (64'h4153_12D0_0000_0000),
        .range_ts_sec         (32'd1476000000),
        .range_ts_picosec     (40'd0),
        .ts_valid             (1'b1),
        .tod_seconds_in       (6'd15),
        .fcch_opcode          (4'hF),
        .fcch_pl              (16'hFFFF),
        .rx_rxfn_in           (16'd0),
        .rx_ack_in            (1'b0),
        .rx_ack_valid_in      (1'b0),
        .peer_rxfn_in         (peer_fb_rxfn_r),
        .peer_ack_in          (peer_fb_ack_r),
        .peer_ack_valid_in    (peer_fb_valid_r),
        .m_axis_hdr_tdata     (tx_hdr_tdata),
        .m_axis_hdr_tvalid    (tx_hdr_tvalid),
        .m_axis_hdr_tlast     (tx_hdr_tlast),
        .m_axis_hdr_tready    (cdc1_pacer_ready),
        .m_axis_fso_tdata     (tx_pld_tdata),
        .m_axis_fso_tvalid    (tx_pld_tvalid),
        .m_axis_fso_tlast     (tx_pld_tlast),
        .m_axis_fso_tready    (cdc1_pacer_ready),
        .eth_data_error_flag  (eth_data_err_unused)
    );

    assign tx_trig_probe = u_framer.tx_trigger_gen;

    // -------------------------------------------------------------------------
    // Controllable Forward Optical Channel & Reverse Feedback Channel Gate
    // (Pure channel-level frame drop / payload symbol error / feedback hold;
    //  ZERO hierarchical forces on any RTL signal or pointer!)
    // -------------------------------------------------------------------------
    reg         ch_drop_all_rx          = 1'b0;
    reg         ch_abort_ingress        = 1'b0;
    reg         ch_corrupt_arm          = 1'b0;
    reg  [15:0] ch_corrupt_target_txfn  = 16'hFFFF;
    reg         ch_corrupt_active_frame = 1'b0;
    reg  [8:0]  ch_pld_word_idx         = 9'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ch_corrupt_active_frame <= 1'b0;
            ch_pld_word_idx         <= 9'd0;
        end else begin
            if (tx_trig_probe) begin
                ch_pld_word_idx <= 9'd0;
                if (ch_corrupt_arm && (u_framer.tx_txfn_out == ch_corrupt_target_txfn)) begin
                    ch_corrupt_active_frame <= 1'b1;
                    ch_corrupt_arm          <= 1'b0;
                end else begin
                    ch_corrupt_active_frame <= 1'b0;
                end
            end else if (tx_pld_tvalid && cdc1_pacer_ready) begin
                if (tx_pld_tlast) begin
                    ch_pld_word_idx         <= 9'd0;
                    ch_corrupt_active_frame <= 1'b0;
                end else begin
                    ch_pld_word_idx <= ch_pld_word_idx + 9'd1;
                end
            end
        end
    end

    wire        rx_ch_hdr_tvalid = ch_drop_all_rx ? 1'b0 : (tx_hdr_tvalid && cdc1_pacer_ready);
    wire [7:0]  rx_ch_hdr_tdata  = tx_hdr_tdata;
    wire        rx_ch_pld_tvalid = ch_drop_all_rx ? 1'b0 : (tx_pld_tvalid && cdc1_pacer_ready);
    wire [31:0] rx_ch_pld_tdata  = (ch_corrupt_active_frame && (ch_pld_word_idx == 9'd20)) ?
                                   (tx_pld_tdata ^ 32'hDEAD_BEEF) : tx_pld_tdata;

    wire [31:0] defr_data_tdata;
    wire        defr_data_tvalid;
    wire        defr_data_tlast;
    wire        defr_data_tready;

    wire [15:0] local_fb_rxfn;
    wire        local_fb_ack;
    wire        local_fb_ack_valid;
    wire        hdr_crc_ok;
    wire        pld_crc_ok;
    wire [15:0] rx_txfn_port;
    wire [1:0]  rx_ftype_port;
    wire [15:0] rx_expected_txfn;
    wire        pld_drain_busy;
    wire        hdr_abort_busy;

    fso_ethernet_deframer #(
        .SIM_MODE             (0)
    ) u_deframer (
        .clk                  (clk),
        .rst_n                (rst_n),
        .abort_ingress        (ch_abort_ingress),
        .pld_drain_busy       (pld_drain_busy),
        .hdr_abort_busy       (hdr_abort_busy),
        .s_axis_hdr_tvalid    (rx_ch_hdr_tvalid),
        .s_axis_hdr_tdata     (rx_ch_hdr_tdata),
        .s_axis_fso_tvalid    (rx_ch_pld_tvalid),
        .s_axis_fso_tdata     (rx_ch_pld_tdata),
        .m_axis_fso_tdata     (defr_data_tdata),
        .m_axis_fso_tvalid    (defr_data_tvalid),
        .m_axis_fso_tlast     (defr_data_tlast),
        .m_axis_fso_tready    (defr_data_tready),
        .local_fb_rxfn        (local_fb_rxfn),
        .local_fb_ack         (local_fb_ack),
        .local_fb_ack_valid   (local_fb_ack_valid),
        .peer_rxfn_out        (),
        .peer_ack_out         (),
        .peer_ack_valid_out   (),
        .hdr_crc_ok           (hdr_crc_ok),
        .pld_crc_ok           (pld_crc_ok),
        .rx_txfn              (rx_txfn_port),
        .rx_frame_type        (rx_ftype_port),
        .rx_tx_ts             (),
        .rx_fcch_op           (),
        .rx_fcch_pl           (),
        .mgmt_range_meters    (),
        .mgmt_telemetry_valid (),
        .expected_txfn        (rx_expected_txfn)
    );

    // Reverse Feedback Routing Controls (Normal pass-through, Drop-One-ACK, or Hold-NAK)
    reg         fb_drop_single_ack_arm  = 1'b0;
    reg  [15:0] fb_drop_single_ack_txfn = 16'hFFFF;
    reg         fb_hold_nak_en          = 1'b0;
    reg         fb_held_nak_valid       = 1'b0;
    reg  [15:0] fb_held_nak_rxfn        = 16'd0;
    reg         fb_release_held_nak_req = 1'b0;
    reg         tb_manual_nak_pulse     = 1'b0;
    reg  [15:0] tb_manual_nak_rxfn      = 16'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            peer_fb_valid_r    <= 1'b0;
            peer_fb_ack_r      <= 1'b0;
            peer_fb_rxfn_r     <= 16'd0;
            fb_held_nak_valid  <= 1'b0;
            fb_held_nak_rxfn   <= 16'd0;
        end else begin
            peer_fb_valid_r <= 1'b0;

            if (local_fb_ack_valid) begin
                if (fb_drop_single_ack_arm && local_fb_ack && (local_fb_rxfn == fb_drop_single_ack_txfn)) begin
                    // Drop exactly one return ACK to model reverse-link loss for duplicate test
                    fb_drop_single_ack_arm <= 1'b0;
                end else if (fb_hold_nak_en && (!local_fb_ack)) begin
                    // Hold NAK until out-of-order frames have arrived at RX reorder buffer
                    fb_held_nak_valid <= 1'b1;
                    fb_held_nak_rxfn  <= local_fb_rxfn;
                end else begin
                    peer_fb_valid_r <= 1'b1;
                    peer_fb_ack_r   <= local_fb_ack;
                    peer_fb_rxfn_r  <= local_fb_rxfn;
                end
            end else if (fb_release_held_nak_req && fb_held_nak_valid) begin
                peer_fb_valid_r   <= 1'b1;
                peer_fb_ack_r     <= 1'b0;
                peer_fb_rxfn_r    <= fb_held_nak_rxfn;
                fb_held_nak_valid <= 1'b0;
            end else if (tb_manual_nak_pulse) begin
                peer_fb_valid_r   <= 1'b1;
                peer_fb_ack_r     <= 1'b0;
                peer_fb_rxfn_r    <= tb_manual_nak_rxfn;
            end
        end
    end

    // Egress Ethernet Frame Reassembly & 6-Bit Gray Completion Return
    wire [31:0] reasm_eth_tdata;
    wire        reasm_eth_tvalid;
    wire        reasm_eth_tlast;
    wire [13:0] reasm_pkt_bytes;
    wire [31:0] reasm_pkt_cnt;
    reg  [5:0]  eg_clean_term_bin  = 6'd0;
    wire [5:0]  eg_clean_term_gray = (eg_clean_term_bin >> 1) ^ eg_clean_term_bin;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            eg_clean_term_bin <= 6'd0;
        else if (reasm_eth_tvalid && reasm_eth_tlast)
            eg_clean_term_bin <= eg_clean_term_bin + 6'd1;
    end

    ethernet_frame_reassembly #(
        .SIM_MODE             (0)
    ) u_reasm (
        .clk                  (clk),
        .rst_n                (rst_n),
        .s_axis_fso_tdata     (defr_data_tdata),
        .s_axis_fso_tvalid    (defr_data_tvalid),
        .s_axis_fso_tlast     (defr_data_tlast),
        .s_axis_fso_tready    (defr_data_tready),
        .m_axis_eth_tdata     (reasm_eth_tdata),
        .m_axis_eth_tvalid    (reasm_eth_tvalid),
        .m_axis_eth_tlast     (reasm_eth_tlast),
        .m_axis_eth_tready    (1'b1),
        .eg_clean_term_gray   (eg_clean_term_gray),
        .eg_fault_event       (1'b0),
        .eg_epoch_freeze_req  (),
        .eg_epoch_freeze_ack  (1'b0),
        .eg_epoch_final_bin   (6'd0),
        .eg_transport_rst_req (),
        .eg_transport_rst_ack (1'b0),
        .reassembled_pkt_bytes(reasm_pkt_bytes),
        .reassembled_pkt_cnt  (reasm_pkt_cnt)
    );

    // =========================================================================
    // 3. PACKET GENERATOR & EGRESS REASSEMBLY PAYLOAD SCOREBOARD
    // =========================================================================
    function [31:0] build_repro_eth_word(input [15:0] pkt_id, input [15:0] w_idx);
        begin
            if (w_idx == 16'd0)       build_repro_eth_word = 32'hDA02_0304;
            else if (w_idx == 16'd1)  build_repro_eth_word = 32'h0506_5A01;
            else if (w_idx == 16'd2)  build_repro_eth_word = 32'h0203_0800;
            else if (w_idx == 16'd3)  build_repro_eth_word = {16'hB21D, pkt_id};
            else if (w_idx == 16'd474)build_repro_eth_word = {16'hE0F1, pkt_id};
            else                      build_repro_eth_word = ({pkt_id, w_idx} ^ 32'h5A3C_96E1) + {16'd0, pkt_id};
        end
    endfunction

    task send_1900b_eth_pkt(input [15:0] pkt_id);
        integer wi;
        begin
            ing_seg_bytes <= 14'd1900;
            for (wi = 0; wi < 475; wi = wi + 1) begin
                ing_eth_tdata  <= build_repro_eth_word(pkt_id, wi[15:0]);
                ing_eth_tvalid <= 1'b1;
                ing_eth_tlast  <= (wi == 474);
                @(posedge clk);
                while (ing_eth_tready !== 1'b1) @(posedge clk);
            end
            ing_eth_tvalid <= 1'b0;
            ing_eth_tlast  <= 1'b0;
        end
    endtask

    reg         scb_in_payload     = 1'b0;
    reg [15:0]  scb_w_idx          = 16'd0;
    reg [15:0]  scb_cur_id         = 16'd0;
    reg [15:0]  scb_exp_next_id    = 16'd1;
    reg [63:0]  scb_seen_bitmap    = 64'd0;
    reg [31:0]  scb_good_pkts      = 32'd0;
    reg [31:0]  scb_dup_err        = 32'd0;
    reg [31:0]  scb_order_err      = 32'd0;
    reg [31:0]  scb_word_err       = 32'd0;
    reg [15:0]  scb_last_rx_id     = 16'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scb_in_payload  <= 1'b0;
            scb_w_idx       <= 16'd0;
            scb_cur_id      <= 16'd0;
            scb_exp_next_id <= 16'd1;
            scb_seen_bitmap <= 64'd0;
            scb_good_pkts   <= 32'd0;
            scb_dup_err     <= 32'd0;
            scb_order_err   <= 32'd0;
            scb_word_err    <= 32'd0;
            scb_last_rx_id  <= 16'd0;
        end else if (reasm_eth_tvalid) begin
            if (!scb_in_payload) begin
                // Skip Ethernet preamble words until Destination MAC Word 0 appears
                if (reasm_eth_tdata == 32'hDA02_0304) begin
                    scb_in_payload <= 1'b1;
                    scb_w_idx      <= 16'd1;
                    if (reasm_eth_tlast) scb_word_err <= scb_word_err + 32'd1;
                end
            end else begin
                if (scb_w_idx == 16'd3) begin
                    scb_cur_id <= reasm_eth_tdata[15:0];
                    if (reasm_eth_tdata[31:16] !== 16'hB21D)
                        scb_word_err <= scb_word_err + 32'd1;
                end else if (scb_w_idx > 16'd3) begin
                    if (reasm_eth_tdata !== build_repro_eth_word(scb_cur_id, scb_w_idx))
                        scb_word_err <= scb_word_err + 32'd1;
                end else if (reasm_eth_tdata !== build_repro_eth_word(16'd0, scb_w_idx)) begin
                    scb_word_err <= scb_word_err + 32'd1;
                end

                if (scb_w_idx == 16'd474) begin
                    if (!reasm_eth_tlast)
                        scb_word_err <= scb_word_err + 32'd1;
                    if (scb_seen_bitmap[scb_cur_id[5:0]])
                        scb_dup_err <= scb_dup_err + 32'd1;
                    if (scb_cur_id !== scb_exp_next_id)
                        scb_order_err <= scb_order_err + 32'd1;

                    scb_seen_bitmap[scb_cur_id[5:0]] <= 1'b1;
                    scb_exp_next_id                  <= scb_cur_id + 16'd1;
                    scb_good_pkts                    <= scb_good_pkts + 32'd1;
                    scb_last_rx_id                   <= scb_cur_id;
                    scb_in_payload                   <= 1'b0;
                    scb_w_idx                        <= 16'd0;
                end else begin
                    if (reasm_eth_tlast)
                        scb_word_err <= scb_word_err + 32'd1;
                    scb_w_idx <= scb_w_idx + 16'd1;
                end
            end
        end
    end

    // =========================================================================
    // 4. AUDITOR-REQUIRED REORDER, ACK & TX SLOT LIFECYCLE PROBES
    // =========================================================================
    wire [15:0] prb_exp_txfn       = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.expected_txfn;
    wire [15:0] prb_rx_txfn_in     = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.rx_txfn_in;
    wire [15:0] prb_seq_delta      = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.seq_delta;
    wire        prb_in_window      = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.is_within_window;
    wire        prb_ram_wr_en      = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.ram_wr_en;
    wire        prb_reord_in_valid = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.s_axis_data_tvalid;
    wire [3:0]  prb_in_slot_idx    = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.in_slot_idx;
    wire [15:0] prb_slot_valid     = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_valid;
    wire [15:0] prb_slot_receiving = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_receiving;
    wire        prb_any_ooo        = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.any_ooo_buffered;
    wire [7:0]  prb_oow_pend_valid = u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.oow_pend_valid;
    wire [15:0] prb_oow_ack_supp   = u_deframer.u_deframer.u_arq_rx_controller.oow_ack_suppressed_cnt;
    wire [15:0] prb_tx_slot_busy   = u_framer.u_arq_tx_controller.slot_busy_bitmap;
    wire [15:0] prb_ram_tag_valid  = u_framer.u_fso_payload_top.u_fso_payload.u_arq_ddr4_wrapper.slot_tag_valid;

    // Event-driven DATA transaction monitor at RX Reorder / ARQ RX Controller boundary
    reg         mon_arm             = 1'b0;
    reg  [15:0] mon_target_txfn     = 16'hFFFF;
    reg  [15:0] mon_alloc_ddr4_addr = 16'hFFFF;
    reg         mon_alloc_addr_vld  = 1'b0;
    reg         mon_hit_fb          = 1'b0;
    reg         mon_fb_ack_val      = 1'b0;
    reg         mon_auto_nak_seen   = 1'b0;
    reg         mon_retx_launch_seen= 1'b0;
    reg  [1:0]  mon_commit_ftype    = 2'd0;
    reg  [15:0] mon_exp_at_w0       = 16'd0;
    reg  [15:0] mon_delta_at_w0     = 16'd0;
    reg         mon_win_at_w0       = 1'b0;
    reg         mon_w0_seen         = 1'b0;
    reg  [15:0] mon_ram_wr_cnt      = 16'd0;
    reg         mon_slot_rcv_seen   = 1'b0;
    reg         mon_slot_val_seen   = 1'b0;
    reg  [15:0] mon_slot_tag_seen   = 16'hFFFF;
    reg         mon_tx_ack_rx_seen  = 1'b0;
    reg         mon_tx_del_seen     = 1'b0;

    // Track exact allocated ddr4_addr on initial DATA launch (persists across mon_arm re-arms)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mon_alloc_ddr4_addr <= 16'hFFFF;
            mon_alloc_addr_vld  <= 1'b0;
        end else if (u_framer.ddr4_write_req && (u_framer.tx_txfn_out == mon_target_txfn)) begin
            mon_alloc_ddr4_addr <= u_framer.ddr4_addr;
            mon_alloc_addr_vld  <= 1'b1;
        end
    end

    always @(posedge clk) begin
        if (!mon_arm) begin
            mon_hit_fb           <= 1'b0;
            mon_fb_ack_val       <= 1'b0;
            mon_auto_nak_seen    <= 1'b0;
            mon_retx_launch_seen <= 1'b0;
            mon_commit_ftype     <= 2'd0;
            mon_exp_at_w0        <= 16'd0;
            mon_delta_at_w0      <= 16'd0;
            mon_win_at_w0        <= 1'b0;
            mon_w0_seen          <= 1'b0;
            mon_ram_wr_cnt       <= 16'd0;
            mon_slot_rcv_seen    <= 1'b0;
            mon_slot_val_seen    <= 1'b0;
            mon_slot_tag_seen    <= 16'hFFFF;
            mon_tx_ack_rx_seen   <= 1'b0;
            mon_tx_del_seen      <= 1'b0;
        end else begin
            if (u_deframer.u_deframer.pld_check_done &&
                (u_deframer.u_deframer.commit_txfn_w == mon_target_txfn)) begin
                mon_commit_ftype <= u_deframer.u_deframer.commit_ftype_w;
            end

            if (local_fb_ack_valid && (local_fb_rxfn == mon_target_txfn)) begin
                mon_hit_fb     <= 1'b1;
                mon_fb_ack_val <= local_fb_ack;
                if (!local_fb_ack)
                    mon_auto_nak_seen <= 1'b1;
            end

            if (tx_trig_probe && (u_framer.payload_mux_sel == 2'b11) &&
                (u_framer.tx_txfn_out == mon_target_txfn)) begin
                mon_retx_launch_seen <= 1'b1;
            end

            if (prb_reord_in_valid && (prb_rx_txfn_in == mon_target_txfn)) begin
                if (!mon_w0_seen) begin
                    mon_w0_seen     <= 1'b1;
                    mon_exp_at_w0   <= prb_exp_txfn;
                    mon_delta_at_w0 <= prb_seq_delta;
                    mon_win_at_w0   <= prb_in_window;
                end
                if (prb_ram_wr_en)
                    mon_ram_wr_cnt <= mon_ram_wr_cnt + 16'd1;
            end

            if (prb_slot_receiving[mon_target_txfn[3:0]] &&
                (u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_txfn[mon_target_txfn[3:0]] == mon_target_txfn))
                mon_slot_rcv_seen <= 1'b1;

            if (prb_slot_valid[mon_target_txfn[3:0]] &&
                (u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_txfn[mon_target_txfn[3:0]] == mon_target_txfn)) begin
                mon_slot_val_seen <= 1'b1;
                mon_slot_tag_seen <= u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_txfn[mon_target_txfn[3:0]];
            end

            if (u_framer.u_arq_tx_controller.rx_ack_valid_in &&
                u_framer.u_arq_tx_controller.rx_ack_in &&
                (u_framer.u_arq_tx_controller.rx_rxfn_in == mon_target_txfn))
                mon_tx_ack_rx_seen <= 1'b1;

            if (u_framer.ddr4_delete_req &&
                ((mon_alloc_addr_vld && (u_framer.ddr4_addr == mon_alloc_ddr4_addr)) ||
                 (u_framer.ddr4_addr[15:4] == mon_target_txfn[15:4])))
                mon_tx_del_seen <= 1'b1;
        end
    end

    // =========================================================================
    // 5. LOCAL TIMEOUT GUARD & SEQUENTIAL TEST EXECUTION (DELTA = 0, 1, 15, 16)
    // =========================================================================
`define WAIT_P1(BLK_NAME, COND_EXPR, MAX_CYC, SCEN_TAG) \
    begin : BLK_NAME \
        integer wc; \
        wc = 0; \
        while (!(COND_EXPR) && (wc < MAX_CYC)) begin \
            @(posedge clk); \
            wc = wc + 1; \
        end \
        if (!(COND_EXPR)) begin \
            $fatal(1, "[P1 LOCAL TIMEOUT - %s] Condition failed after %0d cycles at t=%0.1f ns!", SCEN_TAG, MAX_CYC, $realtime); \
        end \
    end

    initial begin
        #4_000_000;
        $fatal(1, "[P1 GLOBAL WATCHDOG] Simulation exceeded 4.0 ms!");
    end

    // Exposed Status Registers for Tcl / Waveform Inspection
    reg repro_done                  = 1'b0;
    reg pass_d0_fresh               = 1'b0;
    reg pass_d0_dup                 = 1'b0;
    reg pass_d1                     = 1'b0;
    reg pass_d15                    = 1'b0;
    reg bug_post_d15_idle16_freeze  = 1'b0;
    reg c16_idle_gap_realign_ok     = 1'b0;
    reg c16_missing_data_safety_ok  = 1'b0;
    reg c16_deferred_nak_replay_ok  = 1'b0;
    reg c16_data_safety_ok          = 1'b0;
    reg c16_recovery_progress_ok    = 1'b0;
    reg pass_d16                    = 1'b0;
    reg bug_unbacked_ack_seen       = 1'b0;
    reg bug_tx_slot_deleted_seen    = 1'b0;
    reg bug_expected_txfn_stuck     = 1'b0;
    reg dut_overall_pass            = 1'b0;

    reg [15:0] txfn_d0, txfn_d1_e0, txfn_d1_e1;
    reg [15:0] txfn_d15_e0, txfn_d15_e1, txfn_d15_e15;
    reg [15:0] txfn_d16_base, txfn_d16_pkt7, txfn_d16_pkt8;
    reg [15:0] txfn_d16c_e0, txfn_d16c_e16, base_oow_supp_cnt;
    reg        d15_slot_e1_preserved;
    integer    idle_k, obs_cyc;

    initial begin
        rst_n = 1'b0;
        repeat (20) @(posedge clk);
        rst_n <= 1'b1;

        $display("\n==========================================================================================");
        $display(" STARTING tb_batch2_p1_reorder_repro (REV 1.2) - REORDER-ACK & RECOVERY CONTRACT SUITE");
        $display(" -> Config: SIM_MODE=0 | LOOPBACK_DIRECT=0 | SIM_SCALE=0 | Holdoff=255x16 | MaxRetx=5");
        $display("==========================================================================================\n");

        // Allow 2 initial IDLE frames to synchronize RX expected_txfn cleanly
        for (idle_k = 0; idle_k < 2; idle_k = idle_k + 1) begin
            `WAIT_P1(wt_sync_idle, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "INIT_IDLE_SYNC")
            @(posedge clk);
        end
        `WAIT_P1(wt_sync_done, (u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.seq_synced === 1'b1), 4000, "SEQ_SYNCED")

        // ---------------------------------------------------------------------
        // CASE 1: TXFN DISTANCE = 0 (IN-ORDER DATA) + DUPLICATE S_EXEC_RETX RE-ACK
        // ---------------------------------------------------------------------
        `WAIT_P1(wt_d0_slot, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "D0_PRE_IDLE")
        txfn_d0         = u_framer.tx_txfn_out + 16'd1;
        mon_target_txfn = txfn_d0;
        mon_arm         = 1'b1;
        fb_drop_single_ack_txfn = txfn_d0;
        fb_drop_single_ack_arm  = 1'b1;

        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd1);

        `WAIT_P1(wt_d0_rx, (scb_good_pkts == 32'd1), 6000, "D0_PKT1_DELIVERED")
        repeat (20) @(posedge clk);

        pass_d0_fresh = mon_w0_seen && (mon_delta_at_w0 == 16'd0) && mon_win_at_w0 &&
                        (mon_ram_wr_cnt == 16'd477) && mon_hit_fb && mon_fb_ack_val &&
                        (scb_last_rx_id == 16'd1) && (scb_word_err == 32'd0) &&
                        (prb_tx_slot_busy != 16'd0);
        $display(" [CASE D0-A | Fresh Delta=0] TXFN=%0d | ExpTXFN=%0d | SeqDelta=%0d | RAM_Wr=%0d/477 | LocalACK=%0b(v=%0b) | ReasmPkts=%0d | PASS=%0b",
                 txfn_d0, mon_exp_at_w0, mon_delta_at_w0, mon_ram_wr_cnt, mon_fb_ack_val, mon_hit_fb, scb_good_pkts, pass_d0_fresh);

        mon_arm = 1'b0; @(posedge clk); mon_arm = 1'b1;
        @(posedge clk); tb_manual_nak_rxfn <= txfn_d0; tb_manual_nak_pulse <= 1'b1;
        @(posedge clk); tb_manual_nak_pulse <= 1'b0;

        `WAIT_P1(wt_d0_retx_launch, (tx_trig_probe && (u_framer.payload_mux_sel == 2'b11) && (u_framer.tx_txfn_out == txfn_d0)), 4000, "D0_DUP_RETX_LAUNCH")
        `WAIT_P1(wt_d0_dup_done, (mon_hit_fb && mon_tx_ack_rx_seen && (prb_tx_slot_busy == 16'd0) && (prb_ram_tag_valid == 16'd0)), 6000, "D0_DUP_ACK_FREE")
        repeat (600) @(posedge clk);

        pass_d0_dup = mon_w0_seen && (mon_ram_wr_cnt == 16'd0) && mon_hit_fb && mon_fb_ack_val &&
                      mon_tx_ack_rx_seen && mon_tx_del_seen && (prb_tx_slot_busy == 16'd0) &&
                      (scb_good_pkts == 32'd1) && (scb_dup_err == 32'd0);
        $display(" [CASE D0-B | Dup Re-ACK   ] TXFN=%0d | ExpTXFN=%0d | SeqDelta=0x%04h | RAM_Wr=%0d/477 | ReACK=%0b | TXSlotFreed=%0b | DupErr=%0d | PASS=%0b",
                 txfn_d0, mon_exp_at_w0, mon_delta_at_w0, mon_ram_wr_cnt, mon_fb_ack_val, (prb_tx_slot_busy == 16'd0), scb_dup_err, pass_d0_dup);
        mon_arm = 1'b0;

        // ---------------------------------------------------------------------
        // CASE 2: TXFN DISTANCE = 1 (OOO BUFFERING -> PREDECESSOR RETX -> DRAIN)
        // ---------------------------------------------------------------------
        `WAIT_P1(wt_d1_pre, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "D1_PRE_IDLE")
        txfn_d1_e0             = u_framer.tx_txfn_out + 16'd1;
        txfn_d1_e1             = u_framer.tx_txfn_out + 16'd2;
        ch_corrupt_target_txfn = txfn_d1_e0;
        ch_corrupt_arm         = 1'b1;
        fb_hold_nak_en         = 1'b1;
        mon_target_txfn        = txfn_d1_e1;
        mon_arm                = 1'b1;

        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd2);
        `WAIT_P1(wt_d1_e0_tx, (tx_trig_probe && (u_framer.tx_txfn_out == txfn_d1_e0)), 4000, "D1_E0_LAUNCH")
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd3);

        `WAIT_P1(wt_d1_ooo_buf, (mon_slot_val_seen && (mon_ram_wr_cnt == 16'd477) && mon_tx_ack_rx_seen), 6000, "D1_E1_BUFFERED")
        repeat (200) @(posedge clk);

        pass_d1 = (mon_delta_at_w0 == 16'd1) && mon_win_at_w0 && (mon_ram_wr_cnt == 16'd477) &&
                  mon_slot_rcv_seen && mon_slot_val_seen && (mon_slot_tag_seen == txfn_d1_e1) &&
                  mon_fb_ack_val && (scb_good_pkts == 32'd1) && (prb_exp_txfn == txfn_d1_e0);

        fb_hold_nak_en = 1'b0;
        @(posedge clk); fb_release_held_nak_req <= 1'b1;
        @(posedge clk); fb_release_held_nak_req <= 1'b0;

        `WAIT_P1(wt_d1_both_done, ((scb_good_pkts == 32'd3) && (prb_tx_slot_busy == 16'd0)), 8000, "D1_BOTH_DELIVERED")
        pass_d1 = pass_d1 && (scb_last_rx_id == 16'd3) && (scb_order_err == 32'd0) &&
                  (scb_dup_err == 32'd0) && (scb_word_err == 32'd0);
        $display(" [CASE D1   | OOO Delta=1  ] TXFN=%0d | ExpTXFN=%0d | SeqDelta=%0d | RAM_Wr=%0d/477 | SlotTag=%0d | HeldBeforeE0=1 | ReasmPkts=%0d | PASS=%0b",
                 txfn_d1_e1, mon_exp_at_w0, mon_delta_at_w0, mon_ram_wr_cnt, mon_slot_tag_seen, scb_good_pkts, pass_d1);
        mon_arm = 1'b0;

        // ---------------------------------------------------------------------
        // CASE 3: TXFN DISTANCE = 15 (LAST WINDOW SLOT + ZERO OVERWRITE OF E0+1)
        // ---------------------------------------------------------------------
        `WAIT_P1(wt_d15_pre, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "D15_PRE_IDLE")
        txfn_d15_e0            = u_framer.tx_txfn_out + 16'd1;
        txfn_d15_e1            = u_framer.tx_txfn_out + 16'd2;
        txfn_d15_e15           = u_framer.tx_txfn_out + 16'd16;
        ch_corrupt_target_txfn = txfn_d15_e0;
        ch_corrupt_arm         = 1'b1;
        fb_hold_nak_en         = 1'b1;

        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd4);
        `WAIT_P1(wt_d15_e0_tx, (tx_trig_probe && (u_framer.tx_txfn_out == txfn_d15_e0)), 4000, "D15_E0_LAUNCH")
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd5);

        `WAIT_P1(wt_d15_idle14, (tx_trig_probe && (u_framer.tx_txfn_out == (txfn_d15_e0 + 16'd14))), 20000, "D15_IDLE_E14")
        mon_target_txfn = txfn_d15_e15;
        mon_arm         = 1'b1;
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd6);

        `WAIT_P1(wt_d15_buf, (mon_slot_val_seen && (mon_ram_wr_cnt == 16'd477) && mon_tx_ack_rx_seen), 6000, "D15_E15_BUFFERED")
        repeat (100) @(posedge clk);

        d15_slot_e1_preserved = prb_slot_valid[txfn_d15_e1[3:0]] &&
                                (u_deframer.u_deframer.u_frame_demultiplexer.u_arq_rx_reorder.slot_txfn[txfn_d15_e1[3:0]] == txfn_d15_e1) &&
                                (scb_good_pkts == 32'd3) && (prb_exp_txfn == txfn_d15_e0);

        fb_hold_nak_en = 1'b0;
        @(posedge clk); fb_release_held_nak_req <= 1'b1;
        @(posedge clk); fb_release_held_nak_req <= 1'b0;

        `WAIT_P1(wt_d15_all_done, ((scb_good_pkts == 32'd6) && (prb_tx_slot_busy == 16'd0)), 10000, "D15_ALL3_DELIVERED")
        pass_d15 = (mon_delta_at_w0 == 16'd15) && mon_win_at_w0 && (mon_ram_wr_cnt == 16'd477) &&
                   mon_slot_val_seen && d15_slot_e1_preserved && (scb_last_rx_id == 16'd6) &&
                   (scb_order_err == 32'd0) && (scb_dup_err == 32'd0) && (scb_word_err == 32'd0);
        $display(" [CASE D15  | OOO Delta=15 ] TXFN=%0d | ExpTXFN=%0d | SeqDelta=%0d | RAM_Wr=%0d/477 | E0+1_Intact=%0b | ReasmPkts=%0d | PASS=%0b",
                 txfn_d15_e15, mon_exp_at_w0, mon_delta_at_w0, mon_ram_wr_cnt, d15_slot_e1_preserved, scb_good_pkts, pass_d15);
        mon_arm = 1'b0;

        // ---------------------------------------------------------------------
        // POST-D15 SEQUENCE CHECK: Zero-Outage IDLE(E0+16) Continuity
        // ---------------------------------------------------------------------
        for (idle_k = 0; idle_k < 2; idle_k = idle_k + 1) begin
            `WAIT_P1(wt_post_d15_idle, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "POST_D15_IDLE_OBS")
            @(posedge clk);
        end
        `WAIT_P1(wt_post_d15_quiet, (!tx_frame_in_flight && (prb_slot_valid == 16'd0)), 4000, "POST_D15_QUIET")
        repeat (50) @(posedge clk);

        if (prb_exp_txfn != (u_framer.tx_txfn_out + 16'd1)) begin
            bug_post_d15_idle16_freeze = 1'b1;
            txfn_d16_base              = prb_exp_txfn;
            $display(" [DIAG D15->D16 | Zero-Outage IDLE(E0+16) Drop] RX ExpTXFN FROZE at %0d (0x%04h) while clean IDLEs reached %0d (0x%04h)!",
                     prb_exp_txfn, prb_exp_txfn, u_framer.tx_txfn_out, u_framer.tx_txfn_out);
        end else begin
            bug_post_d15_idle16_freeze = 1'b0;
            `WAIT_P1(wt_d16_clean, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "D16_SYNC_START")
            txfn_d16_base = u_framer.tx_txfn_out + 16'd1;
            `WAIT_P1(wt_d16_exp_set, (prb_exp_txfn == txfn_d16_base), 3000, "D16_EXP_ANCHOR")
        end

        // ---------------------------------------------------------------------
        // CASE 4A/4B: PURE 16-IDLE OUTAGE GAP + TABLE 2-18 SEQ_NUM REALIGNMENT
        // ---------------------------------------------------------------------
        ch_drop_all_rx   = 1'b1;
        ch_abort_ingress = 1'b1;
        `WAIT_P1(wt_d16_skip15, (tx_trig_probe && (u_framer.tx_txfn_out == (txfn_d16_base + 16'd15))), 25000, "D16_SKIP_TO_BASE_PLUS_15")

        txfn_d16_pkt7   = txfn_d16_base + 16'd16;
        mon_target_txfn = txfn_d16_pkt7;
        mon_arm         = 1'b1;

        fork
            begin
                repeat (8) @(posedge clk);
                send_1900b_eth_pkt(16'd7);
            end
            begin
                `WAIT_P1(wt_d16_idle15_end, (!tx_frame_in_flight), 2000, "D16_IDLE15_END")
                ch_drop_all_rx   = 1'b0;
                ch_abort_ingress = 1'b0;
            end
        join

        `WAIT_P1(wt_d16_fb, (mon_hit_fb && mon_w0_seen), 6000, "D16_PKT7_ARRIVAL")
        for (obs_cyc = 0; obs_cyc < 1500; obs_cyc = obs_cyc + 1) @(posedge clk);

        if ((mon_ram_wr_cnt == 16'd0) && mon_hit_fb && mon_fb_ack_val)
            bug_unbacked_ack_seen = 1'b1;
        if ((mon_ram_wr_cnt == 16'd0) && mon_tx_ack_rx_seen && mon_tx_del_seen)
            bug_tx_slot_deleted_seen = 1'b1;

        $display(" [CASE D16-A| Pure IDLE Gap] TXFN=%0d | Anchor=%0d | PostRealignExp=%0d | RAM_Wr=%0d/477 | LocalACK=%0b | ReasmPkts=%0d",
                 txfn_d16_pkt7, txfn_d16_base, mon_exp_at_w0, mon_ram_wr_cnt, mon_fb_ack_val, scb_good_pkts);

        `WAIT_P1(wt_d16_p8_slot, (tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 4000, "D16_PKT8_PRE")
        txfn_d16_pkt8 = u_framer.tx_txfn_out + 16'd1;
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd8);
        for (obs_cyc = 0; obs_cyc < 3000; obs_cyc = obs_cyc + 1) @(posedge clk);

        if (prb_exp_txfn == txfn_d16_base)
            bug_expected_txfn_stuck = 1'b1;

        c16_idle_gap_realign_ok = (!bug_post_d15_idle16_freeze) && (!bug_expected_txfn_stuck) &&
                                  (mon_ram_wr_cnt == 16'd477) && (scb_good_pkts == 32'd8) &&
                                  (scb_last_rx_id == 16'd8);
        $display(" [CASE D16-B| Follow-Up Pkt8] TXFN=%0d | PostObs_ExpTXFN=%0d | ReasmPkts=%0d/8 | IdleGapRealignOK=%0b",
                 txfn_d16_pkt8, prb_exp_txfn, scb_good_pkts, c16_idle_gap_realign_ok);
        mon_arm = 1'b0;

        // ---------------------------------------------------------------------
        // CASE 4C (AUDITOR STEP-2 MANDATE): MISSING PREDECESSOR DATA @ E0 +
        //   OUT-OF-WINDOW DATA @ E0+16 (SeqDelta == 16):
        //   1. Prove RAM reject (0/477), ACK(1) suppression, oow_pend queue,
        //      and TX slot retention for BOTH E0 (Pkt 9) and E0+16 (Pkt 10).
        //   2. Release ONLY NAK(E0); prove RX automatically emits Deferred-NAK
        //      for E0+16 once window opens, TX executes S_EXEC_RETX(E0+16),
        //      and both Pkt 9 & Pkt 10 exit reassembly in order (10/10).
        // ---------------------------------------------------------------------
        `WAIT_P1(wt_d16c_pre, ((prb_slot_valid == 16'd0) && (prb_tx_slot_busy == 16'd0) &&
                 tx_trig_probe && (u_framer.frame_type_out == 2'b00)), 6000, "D16C_PRE_IDLE")
        txfn_d16c_e0           = u_framer.tx_txfn_out + 16'd1;
        txfn_d16c_e16          = u_framer.tx_txfn_out + 16'd17; // Exact E0 + 16!
        base_oow_supp_cnt      = prb_oow_ack_supp;
        ch_corrupt_target_txfn = txfn_d16c_e0;
        ch_corrupt_arm         = 1'b1;
        fb_hold_nak_en         = 1'b1;

        // Send Packet ID 9 at E0 (corrupted on channel; NAK(E0) held)
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd9);
        `WAIT_P1(wt_d16c_e0_tx, (tx_trig_probe && (u_framer.tx_txfn_out == txfn_d16c_e0)), 4000, "D16C_E0_LAUNCH")

        // Let 15 clean IDLE frames (E0+1 .. E0+15) pass, then launch Packet ID 10 at exact E0+16!
        `WAIT_P1(wt_d16c_idle15, (tx_trig_probe && (u_framer.tx_txfn_out == (txfn_d16c_e0 + 16'd15))), 25000, "D16C_IDLE_E15")
        mon_target_txfn = txfn_d16c_e16;
        mon_arm         = 1'b1;
        fb_hold_nak_en  = 1'b0; // Do not hold subsequent feedback; E0+16 must suppress ACK on its own!
        repeat (8) @(posedge clk);
        send_1900b_eth_pkt(16'd10);

        // Wait until E0+16 finishes passing deframer payload checker
        `WAIT_P1(wt_d16c_oow_arr, (mon_w0_seen && (!pld_drain_busy)), 6000, "D16C_E16_OOW_ARRIVAL")
        repeat (200) @(posedge clk);

        if ((mon_ram_wr_cnt == 16'd0) && mon_hit_fb && mon_fb_ack_val)
            bug_unbacked_ack_seen = 1'b1;
        if ((mon_ram_wr_cnt == 16'd0) && mon_tx_del_seen)
            bug_tx_slot_deleted_seen = 1'b1;

        c16_missing_data_safety_ok = (mon_delta_at_w0 == 16'd16) && (!mon_win_at_w0) &&
                                     (mon_ram_wr_cnt == 16'd0) && (!mon_hit_fb) &&
                                     (!mon_tx_ack_rx_seen) && (!mon_tx_del_seen) &&
                                     ((prb_oow_ack_supp - base_oow_supp_cnt) == 16'd1) &&
                                     (prb_oow_pend_valid != 8'd0) && (scb_good_pkts == 32'd8);

        $display(" [CASE D16-C1| OOW Behind E0] TXFN=%0d | ExpTXFN=%0d | SeqDelta=%0d | InWin=%0b | RAM_Wr=%0d/477 | ACKSuppressed=%0d | OOWPend=0x%02h | TX_Busy=0x%04h | SafetyOK=%0b",
                 txfn_d16c_e16, mon_exp_at_w0, mon_delta_at_w0, mon_win_at_w0, mon_ram_wr_cnt,
                 (prb_oow_ack_supp - base_oow_supp_cnt), prb_oow_pend_valid, prb_tx_slot_busy, c16_missing_data_safety_ok);

        // Re-arm monitor to observe automatic Deferred-NAK & genuine S_EXEC_RETX of E0+16
        // when ONLY the held NAK for predecessor E0 is released!
        mon_arm = 1'b0; @(posedge clk); mon_arm = 1'b1;
        @(posedge clk); fb_release_held_nak_req <= 1'b1;
        @(posedge clk); fb_release_held_nak_req <= 1'b0;

        `WAIT_P1(wt_d16c_resolved, ((scb_good_pkts == 32'd10) && (prb_tx_slot_busy == 16'd0) &&
                 (prb_ram_tag_valid == 16'd0) && (prb_oow_pend_valid == 8'd0)), 16000, "D16C_DEFERRED_NAK_RECOVERY")
        repeat (100) @(posedge clk);

        c16_deferred_nak_replay_ok = mon_auto_nak_seen && mon_retx_launch_seen &&
                                     (mon_ram_wr_cnt == 16'd477) && mon_fb_ack_val &&
                                     mon_tx_ack_rx_seen && mon_tx_del_seen &&
                                     (scb_good_pkts == 32'd10) && (scb_last_rx_id == 16'd10) &&
                                     (scb_order_err == 32'd0) && (scb_dup_err == 32'd0) &&
                                     (scb_word_err == 32'd0);

        $display(" [CASE D16-C2| Auto Def-NAK ] TXFN=%0d | AutoDefNAK=%0b | S_EXEC_RETX=%0b | ReplayRAM_Wr=%0d/477 | TXFreed=%0b | ReasmPkts=%0d/10 | ProgressOK=%0b",
                 txfn_d16c_e16, mon_auto_nak_seen, mon_retx_launch_seen, mon_ram_wr_cnt,
                 (prb_tx_slot_busy == 16'd0), scb_good_pkts, c16_deferred_nak_replay_ok);
        mon_arm = 1'b0;

        c16_data_safety_ok       = (!bug_unbacked_ack_seen) && (!bug_tx_slot_deleted_seen) &&
                                   c16_missing_data_safety_ok;
        c16_recovery_progress_ok = c16_idle_gap_realign_ok && c16_deferred_nak_replay_ok;
        pass_d16                 = c16_data_safety_ok && c16_recovery_progress_ok;

        // ---------------------------------------------------------------------
        // 6. FINAL SUMMARY TABLE & EXPLICIT AUDITOR VERDICT
        // ---------------------------------------------------------------------
        dut_overall_pass = pass_d0_fresh && pass_d0_dup && pass_d1 && pass_d15 && pass_d16;
        repro_done       = 1'b1;

        $display("\n==========================================================================================");
        $display(" PRIORITY-1 & STEP-2 REORDER-ACK CONTRACT SUMMARY (tb_batch2_p1_reorder_repro REV 1.2)");
        $display("==========================================================================================");
        $display("  1. Case Delta=0   (In-Order DATA + Dup Re-ACK)          : %s (Fresh=%0b, DupReACK=%0b)",
                 (pass_d0_fresh && pass_d0_dup) ? "PASS" : "FAIL", pass_d0_fresh, pass_d0_dup);
        $display("  2. Case Delta=1   (OOO Buffered + E0 S_EXEC_RETX)       : %s", pass_d1  ? "PASS" : "FAIL");
        $display("  3. Case Delta=15  (Window Edge + E0+1 Preserved)        : %s", pass_d15 ? "PASS" : "FAIL");
        $display("  4. Post-D15 IDLE  (IDLE(E0+16) Zero-Outage Continuity)  : %s (Idle16Freeze=%0b)",
                 (!bug_post_d15_idle16_freeze) ? "PASS" : "FAIL", bug_post_d15_idle16_freeze);
        $display("  5. Case D16-A/B   (16-IDLE Outage seq_num Realignment)  : %s (RealignOK=%0b)",
                 c16_idle_gap_realign_ok ? "PASS" : "FAIL", c16_idle_gap_realign_ok);
        $display("  6. Case D16-C1    (Missing E0 -> E0+16 ACK Suppressed)  : %s (SafetyOK=%0b, UnbackedACK=%0b)",
                 c16_missing_data_safety_ok ? "PASS" : "FAIL", c16_missing_data_safety_ok, bug_unbacked_ack_seen);
        $display("  7. Case D16-C2    (Auto Deferred-NAK -> S_EXEC_RETX)    : %s (ProgressOK=%0b, Delivered=%0d/10)",
                 c16_deferred_nak_replay_ok ? "PASS" : "FAIL", c16_deferred_nak_replay_ok, scb_good_pkts);
        $display("------------------------------------------------------------------------------------------");
        $display("  OVERALL DUT VERDICT                                     : %s", dut_overall_pass ? "PASS" : "FAIL");
        $display("==========================================================================================\n");

        if (!dut_overall_pass) begin
            $fatal(1, "[STEP 2 VERDICT: FAIL] One or more Reorder-ACK / Forward-Progress checks failed!");
        end
        $finish;
    end

`undef WAIT_P1
endmodule