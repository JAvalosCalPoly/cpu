`timescale 1ns / 1ps

module top_pipe_hpm_tb;
    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    top_pipe #(
        .INIT_FILE("testbenches/test_hpm.hex")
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
        $dumpfile("build/top_pipe_hpm.vcd");
        $dumpvars(0, top_pipe_hpm_tb);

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

        // [0] memory: no deps
        check(0, 32'd0, "mem: load-use");
        check(1, 32'd0, "mem: div busy");
        check(2, 32'd0, "mem: ex hold");
        check(3, 32'd0, "mem: redirects");
        check(4, 32'd0, "mem: branches");
        check(5, 32'd0, "mem: flushed");
        check(6, 32'd3, "mem: loads");
        check(7, 32'd3, "mem: stores");

        // [8] 3 load-use pairs
        check(8, 32'd6, "load-use: load-use");  // 2 bubbles each
        check(9, 32'd0, "load-use: div busy");
        check(10, 32'd0, "load-use: ex hold");
        check(11, 32'd0, "load-use: redirects");
        check(12, 32'd0, "load-use: branches");
        check(13, 32'd0, "load-use: flushed");
        check(14, 32'd3, "load-use: loads");
        check(15, 32'd0, "load-use: stores");

        // [16] bnez 5x, 4 taken, each kills ID
        check(16, 32'd0, "loop: load-use");
        check(17, 32'd0, "loop: div busy");
        check(18, 32'd0, "loop: ex hold");
        check(19, 32'd4, "loop: redirects");
        check(20, 32'd5, "loop: branches");
        check(21, 32'd4, "loop: flushed");
        check(22, 32'd0, "loop: loads");
        check(23, 32'd0, "loop: stores");

        // [24] jal + ret
        check(24, 32'd0, "jal/jalr: load-use");
        check(25, 32'd0, "jal/jalr: div busy");
        check(26, 32'd0, "jal/jalr: ex hold");
        check(27, 32'd2, "jal/jalr: redirects");
        check(28, 32'd2, "jal/jalr: branches");
        check(29, 32'd2, "jal/jalr: flushed");
        check(30, 32'd0, "jal/jalr: loads");
        check(31, 32'd0, "jal/jalr: stores");

        // [32] busy starts 1 cycle after hold
        check(32, 32'd0, "div: load-use");
        check(33, 32'd33, "div: div busy");
        check(34, 32'd34, "div: ex hold");
        check(35, 32'd0, "div: redirects");
        check(36, 32'd0, "div: branches");
        check(37, 32'd0, "div: flushed");
        check(38, 32'd0, "div: loads");
        check(39, 32'd0, "div: stores");

        // [40] killed instrs in a trap's shadow don't count
        check(40, 32'd3, "shadow: load-use");  // 1 stall before ecall hits M2
        check(41, 32'd0, "shadow: div busy");
        check(42, 32'd0, "shadow: ex hold");
        check(43, 32'd4, "shadow: redirects");  // counted at retire
        check(44, 32'd6, "shadow: branches");
        check(45, 32'd24, "shadow: flushed");  // flush kills M1 too
        check(46, 32'd2, "shadow: loads");
        check(47, 32'd5, "shadow: stores");

        // [48] round 2: ecall + timer irq
        check(48, 32'd2, "trap: traps");
        check(49, 32'd1, "trap: exceptions");
        check(50, 32'd0, "trap: mmu stall");
        check(51, 32'd15, "trap: flushed");  // flush kills M1 too
        check(52, 32'd2, "trap: branches");
        check(53, 32'd15, "trap: flushed");
        check(54, 32'd0, "trap: loads");
        check(55, 32'd3, "trap: stores");

        // [56] 3..10 inhibited
        check(56, 32'd0, "inhibit: c3");
        check(57, 32'd0, "inhibit: c4");
        check(58, 32'd0, "inhibit: c5");
        check(59, 32'd0, "inhibit: c6");

        check(60, 32'hD0E0_000D, "DONE marker");

        $display("%0d passed / %0d failed", pass, fail);
        $finish;
    end
endmodule
