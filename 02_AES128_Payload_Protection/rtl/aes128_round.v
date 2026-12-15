module aes128_round (
    input  wire [127:0] state_in,
    input  wire [127:0] round_key,
    input  wire         is_last_round,
    output wire [127:0] state_out
);
    wire [127:0] sub_bytes_out;
    wire [127:0] shift_rows_out;
    wire [127:0] mix_cols_out;

    // 1. SubBytes: 16 parallel S-Boxes
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : sbox_gen
            aes128_sbox u_sbox (
                .in_byte (state_in[127 - i*8 : 120 - i*8]),
                .out_byte(sub_bytes_out[127 - i*8 : 120 - i*8])
            );
        end
    endgenerate

    // 2. ShiftRows (Big-Endian Column-Major Mapping)
    // Byte index i corresponds to [127 - i*8 : 120 - i*8]
    wire [7:0] s [0:15];
    generate
        for (i = 0; i < 16; i = i + 1) begin : unpack_bytes
            assign s[i] = sub_bytes_out[127 - i*8 : 120 - i*8];
        end
    endgenerate

    assign shift_rows_out = {
        s[0],  s[5],  s[10], s[15],
        s[4],  s[9],  s[14], s[3],
        s[8],  s[13], s[2],  s[7],
        s[12], s[1],  s[6],  s[11]
    };

    // 3. MixColumns
    function [7:0] xtime;
        input [7:0] b;
        begin
            xtime = b[7] ? ((b << 1) ^ 8'h1b) : (b << 1);
        end
    endfunction

    wire [7:0] sr [0:15];
    wire [7:0] mc [0:15];
    generate
        for (i = 0; i < 16; i = i + 1) begin : unpack_sr
            assign sr[i] = shift_rows_out[127 - i*8 : 120 - i*8];
        end

        for (i = 0; i < 4; i = i + 1) begin : mix_col_loop
            wire [7:0] a0 = sr[i*4 + 0];
            wire [7:0] a1 = sr[i*4 + 1];
            wire [7:0] a2 = sr[i*4 + 2];
            wire [7:0] a3 = sr[i*4 + 3];
            wire [7:0] t  = a0 ^ a1 ^ a2 ^ a3;

            assign mc[i*4 + 0] = a0 ^ t ^ xtime(a0 ^ a1);
            assign mc[i*4 + 1] = a1 ^ t ^ xtime(a1 ^ a2);
            assign mc[i*4 + 2] = a2 ^ t ^ xtime(a2 ^ a3);
            assign mc[i*4 + 3] = a3 ^ t ^ xtime(a3 ^ a0);
        end
    endgenerate

    assign mix_cols_out = {
        mc[0],  mc[1],  mc[2],  mc[3],
        mc[4],  mc[5],  mc[6],  mc[7],
        mc[8],  mc[9],  mc[10], mc[11],
        mc[12], mc[13], mc[14], mc[15]
    };

    // 4. Mux Round 10 + AddRoundKey
    wire [127:0] pre_add_key = is_last_round ? shift_rows_out : mix_cols_out;
    assign state_out = pre_add_key ^ round_key;

endmodule
