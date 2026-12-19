`timescale 1ns / 1ps
// runs echo_plic.hex (from echo_plic.c): same as echo, but every byte
// is handled by the uart rx interrupt through the plic
module top_pipe_echo_plic_tb;

    reg  clk = 0;
    reg  rst = 1;
    reg  rx = 1;  // pc -> fpga, idle high
    wire tx;

    always #5 clk = ~clk;

    // fast uart: DIV = 1M / 100k = 10 clocks per bit
    top_pipe #(
        .INIT_FILE("testbenches/echo_plic.hex"),
        .CLK_HZ(1_000_000),
        .BAUD(50_000)
    ) dut (
        .clk(clk),
        .rst(rst),
        .uart_tx(tx),
        .uart_rx(rx)
    );

    `define SIG(n) dut.u_memory.mem[256 + n]
    localparam DIV  = 20;
    localparam N    = 31;  // bytes in a line
    localparam REPS = 12;  // lines typed

    reg [8*N-1:0] line = "the quick brown fox jumps over\n";
    reg [7:0] got[0:N*REPS-1];
    reg [7:0] b, e;
    integer i, k = 0, pass = 0, fail = 0, bad = 0, len = 0;
    integer cycles = 0;

    always @(posedge clk) cycles = cycles + 1;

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

    // act like the pc receiving
    task recv(output [7:0] c);
        integer j;
        begin
            @(negedge tx);  // start bit
            repeat (DIV / 2) @(posedge clk);  // middle of start
            for (j = 0; j < 8; j = j + 1) begin
                repeat (DIV) @(posedge clk);
                c[j] = tx;  // lsb first
            end
            repeat (DIV) @(posedge clk);  // stop bit
        end
    endtask

    // byte i of the line, first char first
    function [7:0] ch(input integer i);
        ch = line[8*(N-1-i)+:8];
    endfunction

    initial begin
        $dumpfile("build/top_pipe_echo_plic.vcd");
        $dumpvars(0, top_pipe_echo_plic_tb);

        len = N * REPS;  // bytes echoed

        #10 rst = 0;
        repeat (200) @(posedge clk);  // let main set up

        // type the line and listen at the same time
        fork
            begin  // keyboard
                for (i = 0; i < len; i = i + 1) begin
                    send(ch(i % N));
                    repeat ((i % 7) * DIV) @(posedge clk);  // uneven typing
                end
                send(8'h04);  // ctrl-D ends it
            end
            begin  // screen
                for (k = 0; k < len; k = k + 1) begin
                    recv(b);
                    got[k] = b;
                    $write("%c", b);
                end
            end
        join

        // compare
        for (i = 0; i < len; i = i + 1)
        if (got[i] !== ch(i % N)) begin
            if (bad == 0) $display("FAIL: byte %0d expected %h got %h", i, ch(i % N), got[i]);
            bad = bad + 1;
        end
        if (bad == 0) begin
            $display("PASS: %0d bytes echoed", len);
            pass = pass + 1;
        end else begin
            $display("FAIL: %0d bytes wrong", bad);
            fail = fail + 1;
        end

        repeat (200) @(posedge clk);
        if (`SIG(0) === 32'hD0E0_000D) begin
            $display("PASS: DONE marker");
            pass = pass + 1;
        end else begin
            $display("FAIL: DONE marker, got %h", `SIG(0));
            fail = fail + 1;
        end

        // the point: the plic handler did the echo
        if (`SIG(1) > 0 && `SIG(1) <= len + 1) begin
            $display("PASS: %0d external interrupts", `SIG(1));
            pass = pass + 1;
        end else begin
            $display("FAIL: %0d external interrupts", `SIG(1));
            fail = fail + 1;
        end

        $display("DONE after %0d cycles, %0d passed / %0d failed", cycles, pass, fail);
        $finish;
    end

    // timeout: a lost byte means the echo never finishes
    initial begin
        #20000000 $display("FAIL: timeout, %0d bytes echoed", k);
        $finish;
    end

endmodule
