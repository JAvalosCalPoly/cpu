`timescale 1ns / 1ps
// runs test_plic.hex: uart byte -> plic -> MEI handler, then SEI delegated to S
module top_pipe_plic_tb;

    reg clk = 0;
    reg rst = 1;
    reg rx = 1;  // idle high

    always #5 clk = ~clk;

    // fast uart, same as echo
    top_pipe #(
        .INIT_FILE("testbenches/test_plic.hex"),
        .CLK_HZ(1_000_000),
        .BAUD(50_000)
    ) dut (
        .clk(clk),
        .rst(rst),
        .uart_rx(rx)
    );

    // results at 0x400 = mem[256], result n = mem[256 + n]
    `define SIG(n) dut.u_memory.mem[256 + n]
    localparam DIV = 20;

    integer cycles = 0;
    integer pass = 0, fail = 0;

    always @(posedge clk) cycles = cycles + 1;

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

    // act like the pc sending
    task send(input [7:0] c);
        integer j;
        begin
            rx = 0;
            repeat (DIV) @(posedge clk);  // start
            for (j = 0; j < 8; j = j + 1) begin
                rx = c[j];
                repeat (DIV) @(posedge clk);  // lsb first
            end
            rx = 1;
            repeat (DIV) @(posedge clk);  // stop
        end
    endtask

    initial begin
        $dumpfile("build/top_pipe_plic.vcd");
        $dumpvars(0, top_pipe_plic_tb);

        #10 rst = 0;
        repeat (200) @(posedge clk);  // let it set up M

        send(8'h5A);  // -> MEI
        while (`SIG(3) == 0 && cycles < 20000) @(posedge clk);
        repeat (200) @(posedge clk);  // let it switch to S

        send(8'hA5);  // -> SEI
        while (`SIG(60) !== 32'hD0E0_000D && cycles < 40000) @(posedge clk);
        #1;

        check(`SIG(0), 32'h8000000B, "mcause: M external");
        check(`SIG(1), 32'h00000001, "M claim: src 1");
        check(`SIG(2), 32'h0000005A, "M byte");
        check(`SIG(3), 32'h00000001, "M handler once");
        check(`SIG(4), 32'h00000000, "mip: MEIP off after complete");
        check(`SIG(9), 32'h00000800, "mie kept after mepc write");
        check(`SIG(5), 32'h80000009, "scause: S external");
        check(`SIG(6), 32'h00000001, "S claim: src 1");
        check(`SIG(7), 32'h000000A5, "S byte");
        check(`SIG(8), 32'h00000001, "S handler once");
        check(`SIG(60), 32'hD0E0000D, "DONE");

        $display("DONE after %0d cycles, %0d passed / %0d failed", cycles, pass, fail);
        $finish;
    end

endmodule
