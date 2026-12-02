`timescale 1ns / 1ps
// Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
// Revision History:
//   Stage 04: Add ordered measurement boundaries and a frozen VIO counter bank.

module stage04_vio_telemetry (
    input wire        clk,
    input wire        rst_n,
    input wire        rx_clk,
    input wire        tx_clk,
    input wire        eth_clk,
    input wire [5:0]  rx_events,
    input wire [1:0]  tx_events,
    input wire        eth_event,
    input wire        optical_up,
    input wire [19:0] select_word,
    input wire [19:0] command_word,
    input wire [11:0] legacy_page,
    output wire [11:0] read_page
);
    localparam [2:0] CMD_SNAPSHOT = 3'd2, CMD_CLEAR = 3'd3;
    localparam [15:0] WAIT_LIMIT = 16'hffff;
    reg request_q, command_seen_q, clear_q, busy_q, valid_q, timeout_q;
    reg [15:0] wait_count, pending_id, published_id;
    reg [2:0] boundary_seen, published_domains;
    reg [2:0] published_overflow;

    wire [2:0] empty, overflow, marker, pop;
    wire [5:0] rx_dout;
    wire [1:0] tx_dout;
    wire eth_dout;

    stage04_event_transport #(.WIDTH(6)) u_rx (
        .s_clk(rx_clk), .m_clk(clk), .reset_n(rst_n), .events(rx_events),
        .request(request_q), .pop(pop[0]), .empty(empty[0]), .overflow(overflow[0]),
        .marker(marker[0]), .received(rx_dout)
    );
    stage04_event_transport #(.WIDTH(2)) u_tx (
        .s_clk(tx_clk), .m_clk(clk), .reset_n(rst_n), .events(tx_events),
        .request(request_q), .pop(pop[1]), .empty(empty[1]), .overflow(overflow[1]),
        .marker(marker[1]), .received(tx_dout)
    );
    stage04_event_transport #(.WIDTH(1)) u_eth (
        .s_clk(eth_clk), .m_clk(clk), .reset_n(rst_n), .events(eth_event),
        .request(request_q), .pop(pop[2]), .empty(empty[2]), .overflow(overflow[2]),
        .marker(marker[2]), .received(eth_dout)
    );

    assign pop = ~empty & ~boundary_seen;
    wire [2:0] boundaries_next = boundary_seen | (pop & marker);
    wire publish = busy_q && (&boundary_seen);
    wire expire = busy_q && !timeout_q && !publish && (wait_count == WAIT_LIMIT);
    reg optical_up_q;
    wire [10:0] increment = {
        optical_up_q && !optical_up,
        pop[2] && eth_dout,
        {2{pop[1]}} & tx_dout,
        {6{pop[0]}} & rx_dout,
        1'b1
    };
    reg [31:0] live [0:10];
    reg [31:0] shadow [0:10];
    reg [11:0] page_q;
    reg [31:0] selected_value;
    wire [5:0] metric = select_word[7:2];

    // After each source emits its marker, hold that source at its ordered
    // boundary while the other sources finish. A stalled source invalidates
    // the timed-out result and retains its outstanding request until recovery.
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            request_q          <= 1'b0;
            command_seen_q     <= 1'b0;
            clear_q            <= 1'b0;
            busy_q             <= 1'b0;
            valid_q            <= 1'b0;
            timeout_q          <= 1'b0;
            wait_count         <= 16'd0;
            pending_id         <= 16'd0;
            published_id       <= 16'd0;
            boundary_seen      <= 3'd0;
            published_domains  <= 3'd0;
            published_overflow <= 3'd0;
            optical_up_q       <= 1'b0;
            for (i = 0; i < 11; i = i + 1) begin
                live[i]   <= 32'd0;
                shadow[i] <= 32'd0;
            end
        end else begin
            optical_up_q <= optical_up;
            command_seen_q <= command_word[0];
            for (i = 0; i < 11; i = i + 1) begin
                if (publish && clear_q)
                    live[i] <= 32'd0;
                else if (increment[i] && !(&live[i]))
                    live[i] <= live[i] + 32'd1;
                if (publish && !timeout_q)
                    shadow[i] <= clear_q ? 32'd0 : live[i];
            end

            if (!busy_q) begin
                if (select_word[19] && (command_word[0] != command_seen_q) &&
                    ((command_word[3:1] == CMD_SNAPSHOT) || (command_word[3:1] == CMD_CLEAR))) begin
                    request_q <= !request_q;
                    pending_id <= command_word[19:4];
                    clear_q <= (command_word[3:1] == CMD_CLEAR);
                    busy_q <= 1'b1;
                    timeout_q <= 1'b0;
                    wait_count <= 16'd0;
                end
            end else if (publish) begin
                busy_q <= 1'b0;
                boundary_seen <= 3'd0;
                if (!timeout_q) begin
                    valid_q <= !(|overflow);
                    published_id <= pending_id;
                    published_domains <= boundary_seen;
                    published_overflow <= overflow;
                end
            end else begin
                boundary_seen <= boundaries_next;
                if (!timeout_q)
                    wait_count <= wait_count + 16'd1;
                if (expire) begin
                    timeout_q <= 1'b1;
                    valid_q <= 1'b0;
                    published_id <= pending_id;
                    published_domains <= boundaries_next;
                    published_overflow <= overflow;
                end
            end
        end
    end

    always @(*) begin
        selected_value = 32'd0;
        if (metric < 6'd11)
            selected_value = shadow[metric[3:0]];
        else if (metric == 6'd63)
            selected_value = {16'd0, published_id};
    end

    always @(posedge clk) begin
        if (!rst_n)
            page_q <= 12'd0;
        else begin
            case (select_word[1:0])
                2'd0: page_q <= selected_value[11:0];
                2'd1: page_q <= selected_value[23:12];
                2'd2: page_q <= {4'd0, selected_value[31:24]};
                2'd3: page_q <= {2'b00, published_overflow, published_domains,
                                timeout_q, (&selected_value), valid_q, busy_q};
            endcase
        end
    end
    assign read_page = select_word[19] ? page_q : legacy_page;
endmodule

// A record can carry simultaneous events and the boundary marker. Its events
// belong to the closing window. FIFO overflow is visible until master reset.
module stage04_event_transport #(parameter WIDTH = 1) (
    input wire s_clk, m_clk, reset_n,
    input wire [WIDTH-1:0] events,
    input wire request, pop,
    output wire empty, overflow, marker,
    output wire [WIDTH-1:0] received
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] request_sync = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] overflow_sync = 2'b00;
    reg sent_q = 1'b0;
    reg overflow_q = 1'b0;
    wire full, wr_busy, rd_busy, fifo_empty;
    wire changed = request_sync[1] != sent_q;
    wire event_present = |events;
    wire put = reset_sync[1] && !wr_busy && !full && (event_present || changed);

    always @(posedge s_clk or negedge reset_n) begin
        if (!reset_n) reset_sync <= 2'b00;
        else reset_sync <= {reset_sync[0], 1'b1};
    end

    always @(posedge s_clk) begin
        if (!reset_sync[1]) begin
            request_sync <= 2'b00;
            sent_q <= 1'b0;
            overflow_q <= 1'b0;
        end else begin
            request_sync <= {request_sync[0], request};
            if (put && changed)
                sent_q <= request_sync[1];
            if (event_present && (full || wr_busy))
                overflow_q <= 1'b1;
        end
    end

    always @(posedge m_clk) begin
        if (!reset_n) overflow_sync <= 2'b00;
        else overflow_sync <= {overflow_sync[0], overflow_q};
    end

    xpm_fifo_async #(
        .FIFO_MEMORY_TYPE("distributed"), .FIFO_WRITE_DEPTH(32),
        .WRITE_DATA_WIDTH(WIDTH+1), .READ_DATA_WIDTH(WIDTH+1),
        .READ_MODE("fwft"), .FIFO_READ_LATENCY(0), .CDC_SYNC_STAGES(2),
        .WR_DATA_COUNT_WIDTH(6), .RD_DATA_COUNT_WIDTH(6)
    ) u_records (
        .rst(!reset_sync[1]), .wr_clk(s_clk), .rd_clk(m_clk),
        .din({changed, events}), .wr_en(put), .full(full), .wr_rst_busy(wr_busy),
        .dout({marker, received}), .rd_en(pop), .empty(fifo_empty), .rd_rst_busy(rd_busy),
        .sleep(1'b0), .injectsbiterr(1'b0), .injectdbiterr(1'b0)
    );
    assign empty = fifo_empty || rd_busy || !reset_n;
    assign overflow = overflow_sync[1];
endmodule
