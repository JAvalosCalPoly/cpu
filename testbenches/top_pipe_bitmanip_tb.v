`timescale 1ns / 1ps

module top_pipe_bitmanip_tb;
    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    top_pipe #(
        .INIT_FILE("testbenches/test_bitmanip.hex")
    ) dut (
        .clk(clk),
        .rst(rst),
        .uart_rx(1'b1)  // idle line
    );

    `define SIG(n) dut.u_memory.mem[256 + n]

    integer cycles = 0;
    integer pass = 0;
    integer fail = 0;

    task check(input integer n, input [31:0] exp, input [8*40-1:0] name);
        begin
            if (`SIG(n) !== exp) begin
                $display("FAIL: [%0d] %0s, expected %h, got %h", n, name, exp, `SIG(n));
                fail = fail + 1;
            end else begin
                $display("PASS: [%0d] %0s = %h", n, name, `SIG(n));
                pass = pass + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/top_pipe_bitmanip.vcd");
        $dumpvars(0, top_pipe_bitmanip_tb);

        #10 rst = 0;

        while (
        `SIG(60)
        !== 32'hD0E0_000D && cycles < 4000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        #1;

        if (cycles >= 4000) begin
            $display("FAIL: never reached DONE (timed out after %0d cycles)", cycles);
            fail = fail + 1;
        end else $display("DONE after %0d cycles", cycles);

        // Zba
        check(0, 32'd120, "sh2add 5*4 + 100");
        // Zbb
        check(1, 32'hFFFF_FFFB, "min -5, 3");
        check(2, 32'hFFFF_FFFB, "maxu 3, -5 (picks rs2)");
        check(3, 32'hFFFF_FFF8, "andn");
        check(4, 32'hFF0F_FF0F, "orn");
        check(5, 32'h0000_0007, "xnor");
        check(6, 32'd8, "clz");
        check(7, 32'd20, "ctz");
        check(8, 32'd4, "cpop");
        check(9, 32'h0000_F000, "rev8");
        check(10, 32'h00FF_0000, "orc.b");
        check(11, 32'hFFFF_FF80, "sext.b");
        check(12, 32'hFFFF_8001, "sext.h");
        check(13, 32'h0000_8001, "zext.h");
        check(14, 32'h000F_0000, "rori 4");
        // Zbs imm
        check(15, 32'h0000_0020, "bseti 5");
        check(16, 32'hFFFF_FF7F, "bclri 7");
        check(17, 32'hFFFF_EFFF, "binvi 12");
        check(18, 32'h0000_0000, "bexti 12 (bit clear)");
        // Zbs reg
        check(19, 32'h0000_0020, "bset 5");
        check(20, 32'hFFFF_FF7F, "bclr 7");
        check(21, 32'h0000_1000, "binv 12");
        check(22, 32'h0000_0001, "bext 12 (bit set)");
        // Zicond
        check(23, 32'd11, "select c=1 -> a");
        check(24, 32'd22, "select c=0 -> b");
        // forwarding
        check(25, 32'd39, "rev8>rori>cpop>sh1add chain");
        // bitmap
        check(26, 32'd16, "first free slot");
        check(27, 32'h0001_FFFF, "slot marked used");
        check(60, 32'hD0E0_000D, "DONE marker");

        $display("%0d passed / %0d failed", pass, fail);
        $finish;
    end
endmodule
