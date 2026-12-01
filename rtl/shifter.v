`timescale 1ns / 1ps
// shifter
module shifter (
    input  wire [31:0] a,
    input  wire [ 4:0] shamt,
    input  wire [ 2:0] shift_op, // 
    output reg  [31:0] result
);
    wire [ 4:0] rol_amt = 5'd0 - shamt;
    wire [63:0] ror_w   = {a, a} >> shamt;
    wire [63:0] rol_w   = {a, a} >> rol_amt;

    always @(*) begin
        case (shift_op)
            3'b000:  result = a << shamt;            // sll
            3'b001:  result = a >> shamt;            // srl
            3'b011:  result = $signed(a) >>> shamt;  // sra
            3'b100:  result = rol_w[31:0];           // rol
            3'b101:  result = ror_w[31:0];           // ror
            3'b110:  result = (a >> shamt) & 32'b1;  // bext
            default: result = 32'b0;
        endcase
    end
endmodule
