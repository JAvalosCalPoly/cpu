`timescale 1ns / 1ps
// logic operations
module logics (
    input wire [31:0] a,
    b,
    input wire [5:0] op,  // changed from 2 bit to 6 bit (full op code)
    output reg [31:0] result
);
    wire [31:0] mask, nz;

    // Select bit b[4:0]
    assign mask = 32'b1 << b[4:0];
    // FFFFFFFF when b != 0, otherwise 00000000
    assign nz = {32{b != 32'b0}};

always @(*) begin
        case (op)

            // Normal logical operations
            6'b001_000: result = a ^ b;       // XOR
            6'b001_010: result = a | b;       // OR
            6'b001_011: result = a & b;       // AND
            6'b001_100: result = a ^ ~b;      // XNOR
            6'b001_110: result = a | ~b;      // ORN
            6'b001_111: result = a & ~b;      // ANDN

            // Bit operations
            6'b010_000: result = a ^ mask;    // BINV
            6'b010_010: result = a | mask;    // BSET
            6'b010_111: result = a & ~mask;   // BCLR

            // Conditional-zero operations
            6'b011_011: result = a & nz;      // CZEQZ
            6'b011_111: result = a & ~nz;     // CZNEZ

            default: result = 32'b0;

        endcase
    end
endmodule
