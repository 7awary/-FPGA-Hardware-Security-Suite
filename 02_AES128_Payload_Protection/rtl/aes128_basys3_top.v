`timescale 1ns / 1ps

module aes128_basys3_top #(
    parameter integer CLK_FREQ  = 100_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  wire       clk,
    input  wire       btn_rst,   // Active-High push button (btnC)
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [3:0] led
);

    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    wire rst_n = ~btn_rst;

    // -------------------------------------------------------------------------
    // UART Receiver (8N1)
    // -------------------------------------------------------------------------
    reg [2:0]  rx_sync = 3'b111;
    always @(posedge clk) rx_sync <= {rx_sync[1:0], uart_rx};
    wire rx_bit = rx_sync[2];

    localparam RX_IDLE = 2'd0, RX_START = 2'd1, RX_DATA = 2'd2, RX_STOP = 2'd3;
    reg [1:0]  rx_state = RX_IDLE;
    reg [15:0] rx_cnt   = 16'd0;
    reg [2:0]  rx_idx   = 3'd0;
    reg [7:0]  rx_shift = 8'd0;
    reg [7:0]  rx_data  = 8'd0;
    reg        rx_valid = 1'b0;

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_state <= RX_IDLE;
            rx_cnt   <= 16'd0;
            rx_idx   <= 3'd0;
            rx_valid <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            case (rx_state)
                RX_IDLE: begin
                    rx_cnt <= 16'd0;
                    rx_idx <= 3'd0;
                    if (!rx_bit) rx_state <= RX_START;
                end
                RX_START: begin
                    if (rx_cnt == (CLKS_PER_BIT / 2)) begin
                        if (!rx_bit) begin
                            rx_cnt   <= 16'd0;
                            rx_state <= RX_DATA;
                        end else begin
                            rx_state <= RX_IDLE;
                        end
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
                RX_DATA: begin
                    if (rx_cnt == CLKS_PER_BIT - 1) begin
                        rx_cnt <= 16'd0;
                        rx_shift[rx_idx] <= rx_bit;
                        if (rx_idx == 3'd7) begin
                            rx_idx   <= 3'd0;
                            rx_state <= RX_STOP;
                        end else begin
                            rx_idx <= rx_idx + 3'd1;
                        end
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
                RX_STOP: begin
                    if (rx_cnt == CLKS_PER_BIT - 1) begin
                        rx_cnt   <= 16'd0;
                        rx_data  <= rx_shift;
                        rx_valid <= 1'b1;
                        rx_state <= RX_IDLE;
                    end else begin
                        rx_cnt <= rx_cnt + 16'd1;
                    end
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // UART Transmitter (8N1)
    // -------------------------------------------------------------------------
    localparam TX_IDLE = 2'd0, TX_START = 2'd1, TX_DATA = 2'd2, TX_STOP = 2'd3;
    reg [1:0]  tx_state = TX_IDLE;
    reg [15:0] tx_cnt   = 16'd0;
    reg [2:0]  tx_idx   = 3'd0;
    reg [7:0]  tx_shift = 8'd0;
    reg        tx_out   = 1'b1;
    reg        tx_busy  = 1'b0;
    reg        tx_start = 1'b0;
    reg [7:0]  tx_data  = 8'd0;

    assign uart_tx = tx_out;

    always @(posedge clk) begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            tx_cnt   <= 16'd0;
            tx_idx   <= 3'd0;
            tx_out   <= 1'b1;
            tx_busy  <= 1'b0;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    tx_out <= 1'b1;
                    tx_cnt <= 16'd0;
                    tx_idx <= 3'd0;
                    if (tx_start) begin
                        tx_shift <= tx_data;
                        tx_busy  <= 1'b1;
                        tx_state <= TX_START;
                    end else begin
                        tx_busy <= 1'b0;
                    end
                end
                TX_START: begin
                    tx_out <= 1'b0;
                    if (tx_cnt == CLKS_PER_BIT - 1) begin
                        tx_cnt   <= 16'd0;
                        tx_state <= TX_DATA;
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
                TX_DATA: begin
                    tx_out <= tx_shift[tx_idx];
                    if (tx_cnt == CLKS_PER_BIT - 1) begin
                        tx_cnt <= 16'd0;
                        if (tx_idx == 3'd7) begin
                            tx_idx   <= 3'd0;
                            tx_state <= TX_STOP;
                        end else begin
                            tx_idx <= tx_idx + 3'd1;
                        end
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
                TX_STOP: begin
                    tx_out <= 1'b1;
                    if (tx_cnt == CLKS_PER_BIT - 1) begin
                        tx_cnt   <= 16'd0;
                        tx_busy  <= 1'b0;
                        tx_state <= TX_IDLE;
                    end else begin
                        tx_cnt <= tx_cnt + 16'd1;
                    end
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // AES-128 Core & Packet Framing Controller
    // Receives 32 bytes: [15:0] Key (MSB first), [31:16] Plaintext (MSB first)
    // Sends 16 bytes: Ciphertext (MSB first)
    // -------------------------------------------------------------------------
    reg  [255:0] rx_buffer  = 256'd0;
    reg  [5:0]   byte_cnt   = 6'd0;
    reg  [127:0] ct_buffer  = 128'd0;
    reg          aes_start  = 1'b0;
    wire [127:0] aes_out;
    wire         aes_done;
    wire         aes_busy;
    wire         aes_err;

    reg done_latched = 1'b0;
    reg err_latched  = 1'b0;

    aes128_core u_aes_core (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (rx_buffer[255:128]),
        .block_in  (rx_buffer[127:0]),
        .start     (aes_start),
        .block_out (aes_out),
        .done      (aes_done),
        .busy      (aes_busy),
        .err       (aes_err)
    );

    localparam ST_RECV = 2'd0, ST_RUN = 2'd1, ST_SEND = 2'd2, ST_WAIT_TX = 2'd3;
    reg [1:0] ctrl_state = ST_RECV;

    always @(posedge clk) begin
        if (!rst_n) begin
            ctrl_state   <= ST_RECV;
            byte_cnt     <= 6'd0;
            aes_start    <= 1'b0;
            tx_start     <= 1'b0;
            done_latched <= 1'b0;
            err_latched  <= 1'b0;
        end else begin
            aes_start <= 1'b0;
            tx_start  <= 1'b0;
            if (aes_err) err_latched <= 1'b1;

            case (ctrl_state)
                ST_RECV: begin
                    if (rx_valid) begin
                        rx_buffer <= {rx_buffer[247:0], rx_data};
                        if (byte_cnt == 6'd31) begin
                            byte_cnt     <= 6'd0;
                            aes_start    <= 1'b1;
                            done_latched <= 1'b0;
                            ctrl_state   <= ST_RUN;
                        end else begin
                            byte_cnt <= byte_cnt + 6'd1;
                        end
                    end
                end
                ST_RUN: begin
                    if (aes_done) begin
                        ct_buffer    <= aes_out;
                        done_latched <= 1'b1;
                        byte_cnt     <= 6'd0;
                        ctrl_state   <= ST_SEND;
                    end
                end
                ST_SEND: begin
                    if (!tx_busy) begin
                        tx_data    <= ct_buffer[127:120];
                        tx_start   <= 1'b1;
                        ct_buffer  <= {ct_buffer[119:0], 8'd0};
                        ctrl_state <= ST_WAIT_TX;
                    end
                end
                ST_WAIT_TX: begin
                    if (!tx_busy && !tx_start) begin
                        if (byte_cnt == 6'd15) begin
                            byte_cnt   <= 6'd0;
                            ctrl_state <= ST_RECV;
                        end else begin
                            byte_cnt   <= byte_cnt + 6'd1;
                            ctrl_state <= ST_SEND;
                        end
                    end
                end
            endcase
        end
    end

    assign led = {ctrl_state == ST_RECV, err_latched, done_latched, aes_busy};

endmodule