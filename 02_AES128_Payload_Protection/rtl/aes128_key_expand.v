module aes128_key_expand (
    input  wire [127:0] key_in,
    input  wire [3:0]   round,   // 1 to 10
    output wire [127:0] key_out
);
    wire [31:0] w0, w1, w2, w3;
    wire [31:0] w4, w5, w6, w7;
    wire [31:0] rot_word, sub_word;
    reg  [7:0]  rcon;

    assign {w0, w1, w2, w3} = key_in;

    // RotWord: circular left shift by 1 byte
    assign rot_word = {w3[23:0], w3[31:24]};

    // SubWord: 4 parallel S-Boxes
    aes128_sbox sb0 (.in_byte(rot_word[31:24]), .out_byte(sub_word[31:24]));
    aes128_sbox sb1 (.in_byte(rot_word[23:16]), .out_byte(sub_word[23:16]));
    aes128_sbox sb2 (.in_byte(rot_word[15:8]),  .out_byte(sub_word[15:8]));
    aes128_sbox sb3 (.in_byte(rot_word[7:0]),   .out_byte(sub_word[7:0]));

    // Round Constant (Rcon)
    always @(*) begin
        case (round)
            4'd1:    rcon = 8'h01;
            4'd2:    rcon = 8'h02;
            4'd3:    rcon = 8'h04;
            4'd4:    rcon = 8'h08;
            4'd5:    rcon = 8'h10;
            4'd6:    rcon = 8'h20;
            4'd7:    rcon = 8'h40;
            4'd8:    rcon = 8'h80;
            4'd9:    rcon = 8'h1b;
            4'd10:   rcon = 8'h36;
            default: rcon = 8'h00;
        endcase
    end

    assign w4 = w0 ^ {sub_word[31:24] ^ rcon, sub_word[23:0]};
    assign w5 = w1 ^ w4;
    assign w6 = w2 ^ w5;
    assign w7 = w3 ^ w6;

    assign key_out = {w4, w5, w6, w7};
endmodule
