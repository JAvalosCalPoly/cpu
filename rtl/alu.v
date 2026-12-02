`timescale 1ns / 1ps
// alu

module alu (
    input  wire [31:0] a,
    b,
    input  wire [ 5:0] alu_op,
    output reg  [31:0] result
);

    wire [31:0] sum;  // from addersub
    wire [31:0] shift_result;  // from shifter
    wire        cout;
    wire lt, ltu;
    wire [31:0] logic_result;
    wire [31:0] count_result;
    reg [31:0] cmp_result;
    reg [31:0] bytes_result;
    wire cmp_bit;
    wire cmp_select;
    assign cmp_bit = alu_op[0] ? ltu : lt;
    assign cmp_select = cmp_bit ^ alu_op[2];

    count u_count (
        .a     (a),
        .op    (alu_op[1:0]),
        .result(count_result)
    );

    logics u_logics (
        .a     (a),
        .b     (b),
        .op    (alu_op),
        .result(logic_result)
    );

    compare u_compare (
        .a  (a),
        .b  (b),
        .lt (lt),
        .ltu(ltu)
    );

    shifter u_shifter (
        .a       (a),
        .shamt   (b[4:0]),
        .shift_op(alu_op[2:0]),
        .result  (shift_result)
    );

    addersub adder_sub (
        .a   (a << alu_op[2:1]),
        .b   (b),
        .sub (alu_op[0]),
        .sum (sum),
        .cout(cout)
    );

    always @(*) begin
        if (!alu_op[1]) begin
            // SLT and SLTU
            cmp_result = {31'b0, cmp_bit};
        end else begin
            // MIN, MINU, MAX, MAXU
            cmp_result = cmp_select ? a : b;
        end
        case (alu_op[2:0])
            3'b000: begin
                // SEXT.B
                bytes_result = {{24{a[7]}}, a[7:0]};
            end
            3'b001: begin
                // SEXT.H
                bytes_result = {{16{a[15]}}, a[15:0]};
            end
            3'b010: begin
                // ZEXT.H
                bytes_result = {16'b0, a[15:0]};
            end
            3'b011: begin
                // ORC.B
                bytes_result = {{8{|a[31:24]}}, {8{|a[23:16]}}, {8{|a[15:8]}}, {8{|a[7:0]}}};
            end
            3'b100: begin
                // REV8
                bytes_result = {a[7:0], a[15:8], a[23:16], a[31:24]};
            end

            default: bytes_result = 32'b0;
        endcase
        case (alu_op[5:3])
            3'b000: result = sum;
            3'b001, 3'b010, 3'b011: result = logic_result;
            3'b100: result = shift_result;
            3'b101: result = cmp_result;
            3'b110: result = count_result;
            3'b111: result = bytes_result;
        endcase
    end
endmodule
