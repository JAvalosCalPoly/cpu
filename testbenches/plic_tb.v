`timescale 1ns / 1ps
module plic_tb;
    reg clk = 0, rst = 1;
    reg [31:0] addr = 0, wdata = 0;
    reg we = 0;
    wire [31:0] rdata;
    reg load_commit = 0;
    reg [31:0] commit_addr = 0;
    reg [2:1] src = 0;
    wire [1:0] eip;

    plic #(
        .NSRC(2),
        .NCTX(2)
    ) dut (
        .clk        (clk),
        .rst        (rst),
        .addr       (addr),
        .wdata      (wdata),
        .we         (we),
        .rdata      (rdata),
        .load_commit(load_commit),
        .commit_addr(commit_addr),
        .src        (src),
        .eip        (eip)
    );

    always #5 clk = ~clk;  // 10 ns clock

    localparam PRIO1 = 32'h0C00_0004, PRIO2 = 32'h0C00_0008, PEND = 32'h0C00_1000,
           EN0   = 32'h0C00_2000, EN1   = 32'h0C00_2080,
           TH0   = 32'h0C20_0000, CC0   = 32'h0C20_0004,
           TH1   = 32'h0C20_1000, CC1   = 32'h0C20_1004;

    integer pass = 0, fail = 0;
    reg [31:0] a;

    // value check
    task check(input [31:0] got, input [31:0] exp, input [8*32-1:0] name);
        begin
            if (got !== exp) begin
                $display("FAIL: %0s = %h, expected %h", name, got, exp);
                fail = fail + 1;
            end else begin
                $display("PASS: %0s = %h", name, got);
                pass = pass + 1;
            end
        end
    endtask

    // load, no side effect (flushed)
    task rd(input [31:0] ad, output [31:0] d);
        begin
            addr = ad;
            we   = 0;
            @(posedge clk);
            #1;
            d = rdata;
        end
    endtask

    // load that retires: claims
    task claim(input [31:0] ad, output [31:0] d);
        begin
            addr        = ad;
            commit_addr = ad;
            we          = 0;
            load_commit = 1;
            @(posedge clk);
            #1;
            load_commit = 0;
            d = rdata;
        end
    endtask

    // store: one edge
    task wr(input [31:0] ad, input [31:0] d);
        begin
            addr = ad;
            wdata = d;
            we = 1;
            @(posedge clk);
            #1;
            we = 0;
        end
    endtask

    // let gateway/eip settle
    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        #12 rst = 0;  // off the clock edge

        // 1. reset: all off
        check(eip, 2'b00, "eip off after reset");
        rd(PRIO1, a);
        check(a, 32'h0, "prio1 reset");
        rd(EN0, a);
        check(a, 32'h0, "en0 reset");

        // 2. prio 0 never fires
        src[1] = 1;
        wr(EN0, 32'h2);
        tick;
        check(eip, 2'b00, "prio 0: no eip");
        rd(PEND, a);
        check(a, 32'h2, "but src1 pending");

        // 3. prio > threshold fires
        wr(PRIO1, 32'd1);
        tick;
        check(eip, 2'b01, "prio 1 > th 0: eip0");
        wr(TH0, 32'd1);
        tick;
        check(eip, 2'b00, "prio 1 = th 1: off");
        wr(TH0, 32'd0);
        tick;
        check(eip, 2'b01, "th back to 0: on");

        // 4. config reads back
        rd(PRIO1, a);
        check(a, 32'd1, "prio1 reads");
        rd(EN0, a);
        check(a, 32'h2, "en0 reads");
        wr(TH1, 32'd5);
        rd(TH1, a);
        check(a, 32'd5, "th1 reads");
        wr(TH1, 32'd0);

        // 5. flushed load: no claim
        rd(CC0, a);
        check(a, 32'd1, "flushed claim reads 1");
        tick;
        rd(PEND, a);
        check(a, 32'h2, "flushed: still pending");

        // 6. claim
        claim(CC0, a);
        check(a, 32'd1, "claim returns 1");
        tick;
        check(eip, 2'b00, "eip off after claim");
        claim(CC0, a);
        check(a, 32'd0, "2nd claim returns 0");

        // 7. busy blocks a new request
        repeat (3) tick;
        rd(PEND, a);
        check(a, 32'h0, "busy: src1 not re-pending");

        // 8. complete on wrong ctx ignored
        wr(CC1, 32'd1);
        repeat (2) tick;
        check(eip, 2'b00, "complete ctx1 ignored");

        // 9. complete, src still high: re-pends
        wr(CC0, 32'd1);
        repeat (2) tick;
        check(eip, 2'b01, "src high: back on");

        // 10. src low: no re-pend
        src[1] = 0;
        claim(CC0, a);
        check(a, 32'd1, "claim again");
        wr(CC0, 32'd1);
        repeat (2) tick;
        check(eip, 2'b00, "src low: stays off");

        // 11. higher prio wins
        wr(PRIO2, 32'd3);
        wr(EN0, 32'h6);
        src = 2'b11;
        repeat (2) tick;
        claim(CC0, a);
        check(a, 32'd2, "prio 3 beats prio 1");
        claim(CC0, a);
        check(a, 32'd1, "then src1");
        claim(CC0, a);
        check(a, 32'd0, "then none");
        wr(CC0, 32'd2);
        wr(CC0, 32'd1);
        src = 2'b00;

        // 12. tie: lowest id wins
        wr(PRIO2, 32'd1);
        src = 2'b11;
        repeat (2) tick;
        claim(CC0, a);
        check(a, 32'd1, "tie: src1 first");
        claim(CC0, a);
        check(a, 32'd2, "then src2");
        src = 2'b00;
        wr(CC0, 32'd1);
        wr(CC0, 32'd2);

        // 13. ctx1 sees only its enables
        wr(EN0, 32'h0);
        wr(EN1, 32'h4);
        src = 2'b11;
        repeat (2) tick;
        check(eip, 2'b10, "only eip1");
        claim(CC1, a);
        check(a, 32'd2, "ctx1 claims src2");
        claim(CC0, a);
        check(a, 32'd0, "ctx0 sees nothing");

        // 14. claim ignores threshold
        wr(EN0, 32'h2);
        wr(TH0, 32'd7);
        repeat (2) tick;
        check(eip[0], 1'b0, "th 7: eip0 off");
        claim(CC0, a);
        check(a, 32'd1, "claim works anyway");

        // 15. unknown offset
        wr(32'h0C00_3000, 32'hDEADBEEF);
        rd(32'h0C00_3000, a);
        check(a, 32'h0, "unknown offset reads 0");

        $display("plic testbench finished: %0d passed / %0d failed", pass, fail);
        $finish;
    end

endmodule
