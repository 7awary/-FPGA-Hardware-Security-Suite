module aes128_core (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [127:0] key_in,
    input  wire [127:0] block_in,
    input  wire         start,
    output reg  [127:0] block_out,
    output reg          done,
    output reg          busy,
    output reg          err
);
    // FSM States
    localparam S_IDLE       = 2'd0;
    localparam S_BUSY       = 2'd1;
    localparam S_LAST_ROUND = 2'd2;

    reg  [1:0]   state_fsm;
    reg  [3:0]   round_cnt;
    reg  [127:0] state_reg;
    reg  [127:0] key_reg;

    wire [127:0] next_round_key;
    wire [127:0] next_state_data;
    wire         is_last_round;

    assign is_last_round = (state_fsm == S_LAST_ROUND);

    // Key Expansion Instance (computes RoundKey[round_cnt])
    aes128_key_expand u_key_exp (
        .key_in  (key_reg),
        .round   (round_cnt),
        .key_out (next_round_key)
    );

    // Round Datapath Instance
    aes128_round u_round (
        .state_in      (state_reg),
        .round_key     (next_round_key),
        .is_last_round (is_last_round),
        .state_out     (next_state_data)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            state_fsm <= S_IDLE;
            round_cnt <= 4'd0;
            state_reg <= 128'd0;
            key_reg   <= 128'd0;
            block_out <= 128'd0;
            done      <= 1'b0;
            busy      <= 1'b0;
            err       <= 1'b0;
        end else begin
            // Default single-cycle pulse resets
            done <= 1'b0;
            err  <= 1'b0;

            case (state_fsm)
                S_IDLE: begin
                    if (start) begin
                        // Cycle 0: Initial AddRoundKey (Round 0)
                        state_reg <= block_in ^ key_in;
                        key_reg   <= key_in;
                        round_cnt <= 4'd1;
                        busy      <= 1'b1;
                        state_fsm <= S_BUSY;
                    end
                end

                S_BUSY: begin
                    // Error flag if start pulsed prematurely while busy
                    if (start) begin
                        err <= 1'b1;
                    end

                    // Cycles 1 to 9
                    state_reg <= next_state_data;
                    key_reg   <= next_round_key;

                    if (round_cnt == 4'd9) begin
                        round_cnt <= 4'd10;
                        state_fsm <= S_LAST_ROUND;
                    end else begin
                        round_cnt <= round_cnt + 4'd1;
                    end
                end

                S_LAST_ROUND: begin
                    // Cycle 10 (11th cycle from start): Final Round (No MixColumns)
                    // Note: If start is asserted here, it is NOT an error because busy drops to 0
                    block_out <= next_state_data;
                    done      <= 1'b1;

                    if (start) begin
                        // Immediate back-to-back block acceptance (II = 11 cycles)
                        state_reg <= block_in ^ key_in;
                        key_reg   <= key_in;
                        round_cnt <= 4'd1;
                        busy      <= 1'b1;
                        state_fsm <= S_BUSY;
                    end else begin
                        busy      <= 1'b0;
                        round_cnt <= 4'd0;
                        state_fsm <= S_IDLE;
                    end
                end

                default: state_fsm <= S_IDLE;
            endcase
        end
    end
endmodule
