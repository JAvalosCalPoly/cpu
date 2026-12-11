`timescale 1ns / 1ps
// runs test_m2.hex: M1/M2 split: hazards, forwarding, dtlb miss in M2
module top_pipe_m2_tb;

    reg clk = 0;
    reg rst = 1;

    always #5 clk = ~clk;

    top_pipe #(
        .INIT_FILE("testbenches/test_m2.hex")
    ) dut (
        .clk(clk),
        .rst(rst),
        .uart_rx(1'b1)
    );

    // results at 0x400 = mem[256], result n = mem[256 + n]
    `define SIG(n) dut.u_memory.mem[256 + n]

    integer cycles = 0;
    integer pass = 0, fail = 0;

    // one check per result
    task check(input [31:0] got, input [31:0] exp, input [8*40-1:0] name);
        begin
            if (got !== exp) begin
                $display("FAIL: %0s, expected %h, got %h", name, exp, got);
                fail = fail + 1;
            end else begin
                $display("PASS: %0s = %h", name, got);
                pass = pass + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/top_pipe_m2.vcd");
        $dumpvars(0, top_pipe_m2_tb);

        #10 rst = 0;

        // run until DONE marker (result 60) or 2000 cycles
        while (
        `SIG(60)
        !== 32'hD0E0_000D && cycles < 2000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        #1;

        if (cycles >= 2000) $display("FAIL: never reached DONE (timed out after %0d cycles)", cycles);
        else $display("DONE after %0d cycles", cycles);

        // faults logged at 0x480 = mem[288], 2 words each
        `define LOG(n) dut.u_memory.mem[288 + n]
        // translated loads/stores
        check(`SIG(0), 32'd41, "load-use d1");
        check(`SIG(1), 32'd9, "load-use d2");
        check(`SIG(2), 32'h56, "csr-use d1");
        check(`SIG(3), 32'h57, "csr-use d2");
        check(`SIG(4), 32'd43, "mul-use d1");
        check(`SIG(5), 32'd44, "mul-use d2 (from M2)");
        check(`SIG(6), 32'd9, "fwd M1 + M2 + WB");
        check(`SIG(7), 32'd40, "load -> store data");
        check(`SIG(8), 32'd0, "jal link fwd");
        check(`SIG(9), 32'd14, "load -> div -> use");
        check(`SIG(10), 32'd82, "miss load, mul held in M1");
        check(`SIG(11), 32'h333, "miss store, store behind");
        check(`SIG(12), 32'd41, "amo miss: old value");
        check(`SIG(13), 32'd45, "amo miss: mem");
        check(`SIG(14), 32'd0, "lr miss, sc ok");
        check(`SIG(15), 32'd8, "sc wrote");
        check(`SIG(16), 32'd0, "sc miss, same pa ok");
        check(`SIG(17), 32'd1, "miss load -> branch");
        check(`SIG(60), 32'hD0E0_000D, "DONE marker");
        $display("%0d passed / %0d failed", pass, fail);
        $finish;
    end
endmodule
