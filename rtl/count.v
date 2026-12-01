`timescale 1ns / 1ps

module count (
    input  wire [31:0] a,
    input  wire [1:0]  op,
    output reg  [31:0] result
);
    integer i;
    reg [5:0] count_value;
    reg       found;

    always @(*) begin
        count_value = 6'd0;
        found       = 1'b0;
        case (op)
            2'b00: begin
                // CLZ
                for (i = 31; i >= 0; i = i - 1) begin
                    if (!found) begin
                        if (a[i])
                            found = 1'b1;
                        else
                            count_value = count_value + 1'b1;
                    end
                end
            end
            2'b01: begin
                // CTZ
                for (i = 0; i < 32; i = i + 1) begin
                    if (!found) begin
                        if (a[i])
                            found = 1'b1;
                        else
                            count_value = count_value + 1'b1;
                    end
                end
            end
            2'b10: begin
                // CPOP
                for (i = 0; i < 32; i = i + 1) begin
                    if (a[i])
                        count_value = count_value + 1'b1;
                end
            end
            default: count_value = 6'd0;
        endcase

        // Count range is 0 through 32, so 6 bits are sufficient.
        result = {26'b0, count_value};
    end

endmodule
