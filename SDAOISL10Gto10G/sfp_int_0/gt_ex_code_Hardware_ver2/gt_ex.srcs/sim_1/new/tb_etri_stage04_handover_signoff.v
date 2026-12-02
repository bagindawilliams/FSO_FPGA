`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Add the native Verilog-2001 Ethernet handover regression.

module tb_etri_stage04_handover_signoff;
    reg clk, rst_n;
    reg [31:0] rxd;
    reg [3:0] rxc;
    wire [31:0] segment_data, payload_data, eth_data, txd;
    wire [3:0] txc;
    wire [13:0] segment_bytes;
    wire segment_valid, segment_last, segment_ready;
    wire payload_valid, payload_last, payload_ready, reassembly_ready;
    wire eth_valid, eth_last, eth_ready;
    wire [1:0] eth_rem;
    wire [5:0] term_gray, final_bin;
    wire fault, freeze_req, freeze_ack, reset_req, reset_ack;
    reg [8:0] payload_index;

    eth_rx_front_end_top #(.RUN_MODE(1)) ingress (
        .clk(clk), .rst_n(rst_n), .xgmii_rxd(rxd), .xgmii_rxc(rxc),
        .fso_data_out(segment_data), .fso_valid(segment_valid),
        .fso_last(segment_last), .fso_ready(segment_ready),
        .seg_valid_bytes(segment_bytes)
    );

    fso_payload payload (
        .clk(clk), .rst_n(rst_n),
        .s_axis_eth_tdata(segment_data), .s_axis_eth_tvalid(segment_valid),
        .s_axis_eth_tlast(segment_last), .s_axis_eth_tready(segment_ready),
        .seg_valid_bytes(segment_bytes), .ddr4_write_req(1'b0),
        .ddr4_read_req(1'b0), .ddr4_delete_req(1'b0), .ddr4_addr(16'd0),
        .m_axis_data_tdata(payload_data), .m_axis_data_tvalid(payload_valid),
        .m_axis_data_tlast(payload_last), .m_axis_data_tready(payload_ready),
        .m_axis_retx_tready(1'b0)
    );

    // A clean optical record adapter removes the payload CRC word and leaves
    // the production Table 2-18 header and segment bytes intact.
    assign payload_ready = payload_last || reassembly_ready;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) payload_index <= 9'd0;
        else if (payload_valid && payload_ready)
            payload_index <= payload_last ? 9'd0 : payload_index + 9'd1;
    end

    ethernet_frame_reassembly #(.SIM_MODE(0)) reassembly (
        .clk(clk), .rst_n(rst_n), .s_axis_fso_tdata(payload_data),
        .s_axis_fso_tvalid(payload_valid && !payload_last),
        .s_axis_fso_tlast(payload_index == 9'd476), .s_axis_fso_tready(reassembly_ready),
        .m_axis_eth_tdata(eth_data), .m_axis_eth_tvalid(eth_valid),
        .m_axis_eth_tlast(eth_last), .m_axis_eth_tkeep_rem(eth_rem),
        .m_axis_eth_tready(eth_ready), .eg_clean_term_gray(term_gray),
        .eg_fault_event(fault), .eg_epoch_freeze_req(freeze_req),
        .eg_epoch_freeze_ack(freeze_ack), .eg_epoch_final_bin(final_bin),
        .eg_transport_rst_req(reset_req), .eg_transport_rst_ack(reset_ack)
    );

    eth_tx_back_end_top #(.RUN_MODE(0), .EXACT_LAST_BYTES(1)) egress (
        .clk(clk), .rst_n(rst_n), .eth_datapath_clk(clk), .eth_datapath_rst_n(rst_n),
        .eth_pcs_block_lock(1'b1), .data_in(eth_data), .en(eth_valid),
        .last_in(eth_last), .rem_mod4_in(eth_rem), .ready_out(eth_ready),
        .eg_clean_term_gray(term_gray), .eg_fault_event(fault),
        .eg_epoch_freeze_req(freeze_req), .eg_epoch_freeze_ack(freeze_ack),
        .eg_epoch_final_bin(final_bin), .eg_transport_rst_req(reset_req),
        .eg_transport_rst_ack(reset_ack), .xgmii_txd(txd), .xgmii_txc(txc)
    );

    function automatic [31:0] crc_octet;
        input [31:0] old_crc;
        input [7:0] octet;
        integer bit_index;
        reg [31:0] crc;
        begin
            crc = old_crc ^ {24'd0, octet};
            for (bit_index=0; bit_index<8; bit_index=bit_index+1)
                crc = (crc >> 1) ^ (crc[0] ? 32'hedb88320 : 32'd0);
            crc_octet = crc;
        end
    endfunction

    function automatic [7:0] test_octet;
        input integer identity;
        input integer index;
        begin
            test_octet = identity * 23 + index * 31 + (index >> 7);
        end
    endfunction

    task drive;
        input [31:0] word_data;
        input [3:0] word_ctrl;
        begin
            @(negedge clk);
            rxd = word_data;
            rxc = word_ctrl;
        end
    endtask

    task automatic send;
        input integer length;
        input integer identity;
        input integer malformed;
        integer base, lane, index;
        reg [31:0] crc, word_data;
        reg [3:0] word_ctrl;
        reg [7:0] generated_byte;
        begin
            crc = 32'hffffffff;
            for (index=0; index<length-4; index=index+1) begin
                generated_byte = test_octet(identity,index);
                crc = crc_octet(crc, generated_byte);
            end
            crc = ~crc;
            drive(32'h555555fb,4'h1);
            drive(32'hd5555555,4'h0);
            for (base=0; base<=length; base=base+4) begin
                word_data = 32'h07070707;
                word_ctrl = 4'hf;
                for (lane=0; lane<4; lane=lane+1) begin
                    index = base + lane;
                    if (index < length) begin
                        word_ctrl[lane] = 1'b0;
                        word_data[lane*8 +: 8] = (index < length-4) ?
                            test_octet(identity,index) : (crc >> (8*(index-(length-4))));
                    end else if (index == length) begin
                        case (malformed)
                            1: word_data[lane*8 +: 8] = 8'hfe;
                            2: word_data[lane*8 +: 8] = 8'h07;
                            default: word_data[lane*8 +: 8] = 8'hfd;
                        endcase
                    end
                end
                drive(word_data,word_ctrl);
            end
            repeat (3) drive(32'h07070707,4'hf);
        end
    endtask

    integer expected_length [0:5];
    integer received, position, preamble, idles, lane;
    reg active;
    reg [31:0] residue;
    reg [7:0] observed;

    task fail;
        input [511:0] reason;
        begin
            $display("STAGE04_NATIVE_FAIL frame=%0d byte=%0d %0s", received, position, reason);
            $finish;
        end
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            received = 0;
            position = 0;
            preamble = 0;
            idles = 12;
            active = 1'b0;
            residue = 32'hffffffff;
        end else begin
            for (lane=0; lane<4; lane=lane+1) begin
                observed = txd[lane*8 +: 8];
                if (txc[lane]) begin
                    case (observed)
                        8'hfb: begin
                            if (active || lane != 0 || idles < 12 || received >= 6)
                                fail("Illegal start, packet merge or short interpacket gap");
                            active = 1'b1;
                            preamble = 7;
                            position = 0;
                            residue = 32'hffffffff;
                        end
                        8'hfd: begin
                            if (!active || preamble != 0 || position != expected_length[received] ||
                                lane != (expected_length[received] % 4) || (~residue !== 32'h2144df1c)) begin
                                $display("TERM mismatch bytes=%0d expected=%0d lane=%0d preamble=%0d residue=%08h",
                                         position,expected_length[received],lane,preamble,~residue);
                                fail("Incorrect length, termination lane or Ethernet FCS");
                            end
                            $display("STAGE04_NATIVE_FRAME bytes=%0d term_lane=%0d residue=%08h",
                                     position, lane, ~residue);
                            received = received+1;
                            active = 1'b0;
                            idles = 0;
                        end
                        8'h07: begin
                            if (active) fail("Idle inside a packet");
                            if (idles < 12) idles = idles+1;
                        end
                        default: fail("Unexpected XGMII control octet");
                    endcase
                end else begin
                    if (!active) fail("Data outside a packet");
                    if (preamble != 0) begin
                        if (observed !== ((preamble == 1) ? 8'hd5 : 8'h55))
                            fail("Incorrect preamble or SFD");
                        preamble = preamble-1;
                    end else begin
                        if (position < expected_length[received]-4 &&
                            observed !== test_octet(received,position))
                            fail("Unexpected payload or forwarded malformed prefix");
                        position = position+1;
                        residue = crc_octet(residue,observed);
                    end
                end
            end
        end
    end

    initial begin
        clk = 1'b0;
        forever #1.6 clk = !clk;
    end

    integer frame_index;
    initial begin
        rst_n = 1'b0;
        rxd = 32'h07070707;
        rxc = 4'hf;
        expected_length[0]=64;
        expected_length[1]=65;
        expected_length[2]=66;
        expected_length[3]=67;
        expected_length[4]=1518;
        expected_length[5]=2000;
        repeat (24) @(negedge clk);
        rst_n = 1'b1;
        repeat (128) @(negedge clk);
        for (frame_index=0; frame_index<6; frame_index=frame_index+1) begin
            if (frame_index == 2) begin
                send(63, 101, 0);
                send(68, 102, 1);
                send(68, 103, 2);
            end
            send(expected_length[frame_index],frame_index,0);
        end
        wait (received == 6);
        repeat (1500) @(negedge clk);
        if (term_gray !== 6'b000101 || fault)
            fail("Incorrect clean egress credit or Ethernet epoch fault");
        $display("STAGE04_NATIVE_PASS frames=6 malformed_egress=0 clean_credits=6");
        $finish;
    end

    initial begin
        repeat (25000) @(posedge clk);
        fail("Completion timeout");
    end
endmodule
