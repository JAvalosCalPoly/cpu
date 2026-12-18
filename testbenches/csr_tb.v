`timescale 1ns / 1ps
module csr_tb;
    reg clk;
    reg rst;
    reg [11:0] addr;
    reg [31:0] src;
    wire [31:0] dst;
    reg we;
    reg [1:0] op;
    reg trap, mret;  // trap inputs
    reg [31:0] trap_pc, trap_cause;
    wire [31:0] trap_vec_o, mepc_o;
    wire [1:0] priv_o;
    wire valid, int_pending;
    reg timer_irq;  // from timer
    wire [31:0] sepc_o;  // sret target, driven by csr
    wire [31:0] satp_o;
    wire sum_o, mxr_o;
    reg [63:0] mtime;  // Sstc compare
    reg [31:0] count;
    reg [11:1] hpm_ev;
    reg [ 1:0] hpm_flush;
    csr dut (
        .clk(clk),
        .rst(rst),
        .addr(addr),
        .src(src),
        .dst(dst),
        .we(we),
        .op(op),
        .trap(trap),
        .trap_pc(trap_pc),
        .trap_cause(trap_cause),
        .trap_val(32'd0),  // to mtval
        .mret(mret),
        .sret(1'b0),
        .hpm_ev(hpm_ev),
        .hpm_flush(hpm_flush),
        .trap_vec_o(trap_vec_o),
        .mepc_o(mepc_o),
        .sepc_o(sepc_o),
        .valid(valid),
        .timer_irq(timer_irq),
        .ext_irq(2'b00),  // no plic here
        .int_pending(int_pending),
        .priv_o(priv_o),
        .satp_o(satp_o),
        .sum_o(sum_o),
        .mxr_o(mxr_o),
        .trap_cause_early(trap_cause),  // tb has no pf
        .trap_pf(1'b0),
        .trap_pf_store(1'b0),
        .retire(1'b0),
        .mtime(mtime)
    );

    always #5 clk = ~clk;  // 10 ns clock

    integer pass, fail;
    task run(input [11:0] a, input [1:0] o, input [31:0] s, input w, input [31:0] exp_old,
             input [31:0] exp_new);
        begin
            addr = a;
            op   = o;
            src  = s;
            we   = w;
            #1;  // settle, before edge
            if (dst != exp_old) begin
                $display("Error: addr=%h, op=%b, src=%h, we=%b, dst=%h, expected old=%h", addr, op, src, w,
                         dst, exp_old);
                fail = fail + 1;
            end else pass = pass + 1;
            @(posedge clk);
            #1;
            we = 0;  // one write
            if (dst != exp_new) begin
                $display("Error: addr=%h, op=%b, src=%h, we=%b, dst=%h, expected new=%h", addr, op, src, w,
                         dst, exp_new);
                fail = fail + 1;
            end else pass = pass + 1;
        end
    endtask

    // value check, no clock
    task check(input [31:0] got, input [31:0] exp, input [8*32-1:0] name);
        begin
            if (got !== exp) begin
                $display("Error: %0s = %h, expected %h", name, got, exp);
                fail = fail + 1;
            end else pass = pass + 1;
        end
    endtask

    // one trap edge
    task do_trap(input [31:0] pc, input [31:0] cause);
        begin
            trap = 1;
            trap_pc = pc;
            trap_cause = cause;
            @(posedge clk);
            #1;
            trap = 0;
        end
    endtask

    // one mret edge
    task do_mret;
        begin
            mret = 1;
            @(posedge clk);
            #1;
            mret = 0;
        end
    endtask
    // write, no checks
    task wr(input [11:0] a, input [31:0] v);
        begin
            addr = a;
            op   = 2'b01;
            src  = v;
            we   = 1;
            @(posedge clk);
            #1;
            we = 0;
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        addr = 0;
        src = 0;
        we = 0;
        op = 0;
        trap = 0;
        mret = 0;
        trap_pc = 0;
        trap_cause = 0;
        timer_irq = 0;
        mtime = 64'd0;
        pass = 0;
        fail = 0;
        hpm_ev = 0;
        hpm_flush = 0;
        #12 rst = 0;  // off the clock edge
        // op: 01 W, 10 S, 11 C
        // mstatus: 12:11 MPP, 8 SPP, 7 MPIE, 5 SPIE, 3 MIE, 1 SIE
        run(12'h300, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000,
            32'h000C19AA);  // W all ones: MPP=11, S bits set
        run(12'h300, 2'b11, 32'h00000008, 1'b1, 32'h000C19AA, 32'h000C19A2);  // C bit 3
        run(12'h300, 2'b10, 32'h00000008, 1'b1, 32'h000C19A2, 32'h000C19AA);  // S bit 3
        // mscratch
        run(12'h340, 2'b01, 32'hDEADBEEF, 1'b1, 32'h00000000, 32'hDEADBEEF);  // W
        run(12'h340, 2'b10, 32'h00000010, 1'b1, 32'hDEADBEEF, 32'hDEADBEFF);  // S bit 4
        run(12'h340, 2'b11, 32'h0000000F, 1'b1, 32'hDEADBEFF, 32'hDEADBEF0);  // C low 4
        run(12'h340, 2'b01, 32'hFFFFFFFF, 1'b0, 32'hDEADBEF0, 32'hDEADBEF0);  // we=0, csrr
        // mepc: [1:0] always 0
        run(12'h341, 2'b01, 32'h12345679, 1'b1, 32'h00000000, 32'h12345678);  // W, low bits drop
        run(12'h341, 2'b11, 32'hFFFFFFFF, 1'b1, 32'h12345678, 32'h00000000);  // C all
        // mtvec, mcause
        run(12'h305, 2'b01, 32'h00000100, 1'b1, 32'h00000000, 32'h00000100);  // W
        run(12'h342, 2'b01, 32'h0000000B, 1'b1, 32'h00000000, 32'h0000000B);  // W
        // unknown addr: reads 0, writes ignored
        run(12'h7C0, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h00000000);  // W
        run(12'h7C0, 2'b10, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h00000000);  // S
        // trap / mret
        run(12'h305, 2'b01, 32'h00000101, 1'b1, 32'h00000100, 32'h00000101);  // mtvec, mode bit set
        check(trap_vec_o, 32'h00000100, "trap_vec_o drops mode");
        run(12'h300, 2'b01, 32'h00000008, 1'b1, 32'h000C19AA, 32'h00000008);  // MIE=1, all else 0
        do_trap(32'h00000040, 32'd11);  // ecall at 0x40
        addr = 12'h341;
        #1;
        check(dst, 32'h00000040, "mepc after trap");
        check(mepc_o, 32'h00000040, "mepc_o after trap");
        addr = 12'h342;
        #1;
        check(dst, 32'h0000000B, "mcause after trap");
        addr = 12'h300;
        #1;
        check(dst, 32'h00001880, "mstatus after trap");  // MPP=11
        run(12'h341, 2'b01, 32'h00000044, 1'b1, 32'h00000040, 32'h00000044);  // handler: mepc += 4
        do_mret;
        addr = 12'h300;
        #1;
        check(dst, 32'h00000088, "mstatus after mret");
        check(mepc_o, 32'h00000044, "mepc_o after mret");
        we   = 1;
        op   = 2'b01;
        addr = 12'h340;
        src  = 32'h12345678;  // trap beats csr write
        do_trap(32'h00000080, 32'd2);
        we   = 0;
        addr = 12'h340;
        #1;
        check(dst, 32'hDEADBEF0, "csr write blocked by trap");  // unchanged
        addr = 12'h342;
        #1;
        check(dst, 32'h00000002, "mcause illegal");
        // mie / mip / int_pending   (last trap left mstatus = 0x1880)
        run(12'h300, 2'b10, 32'h00000008, 1'b1, 32'h00001880, 32'h00001888);  // MIE on
        run(12'h304, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h00000AA0);  // mie: MEIE SEIE MTIE STIE stick
        check(int_pending, 1'b0, "no irq: int_pending 0");
        timer_irq = 1;
        addr = 12'h344;
        #1;
        check(dst, 32'h00000080, "mip shows MTIP");
        check(int_pending, 1'b1, "MIE+MTIE+MTIP: pending");
        run(12'h344, 2'b11, 32'h00000080, 1'b1, 32'h00000080, 32'h00000080);  // clear mip: ignored
        check(valid, 1'b1, "mip is valid");
        run(12'h300, 2'b11, 32'h00000008, 1'b1, 32'h00001888, 32'h00001880);  // global MIE off
        check(int_pending, 1'b0, "MIE off: not pending");
        run(12'h300, 2'b10, 32'h00000008, 1'b1, 32'h00001880, 32'h00001888);  // MIE back on
        run(12'h304, 2'b11, 32'h00000080, 1'b1, 32'h00000AA0, 32'h00000A20);  // MTIE off
        run(12'h304, 2'b11, 32'h00000020, 1'b1, 32'h00000A20, 32'h00000A00);  // clear STIE
        check(int_pending, 1'b0, "MTIE off: not pending");
        timer_irq = 0;
        addr = 12'h344;
        #1;
        check(dst, 32'h00000000, "mip follows irq");
        addr = 12'h7C0;
        #1;
        check(valid, 1'b0, "0x7C0 not valid");
        // S csrs
        run(12'h100, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h000C0122);  // sstatus: S bits only
        addr = 12'h300;
        #1;
        check(dst, 32'h000C19AA, "sstatus write kept M bits");
        run(12'h100, 2'b01, 32'h00000000, 1'b1, 32'h000C0122, 32'h00000000);  // clear S bits
        addr = 12'h300;
        #1;
        check(dst, 32'h00001888, "mstatus after sstatus clear");
        run(12'h105, 2'b01, 32'h00000200, 1'b1, 32'h00000000, 32'h00000200);  // stvec
        run(12'h140, 2'b01, 32'hCAFEF00D, 1'b1, 32'h00000000, 32'hCAFEF00D);  // sscratch
        run(12'h141, 2'b01, 32'h00000123, 1'b1, 32'h00000000, 32'h00000120);  // sepc, low bits drop
        run(12'h142, 2'b01, 32'h00000008, 1'b1, 32'h00000000, 32'h00000008);  // scause
        run(12'h143, 2'b01, 32'hDEAD0000, 1'b1, 32'h00000000, 32'hDEAD0000);  // stval
        run(12'h343, 2'b01, 32'hBEEF0000, 1'b1, 32'h00000000, 32'hBEEF0000);  // mtval
        run(12'h302, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'hFFFFF7FF);  // medeleg: bit 11 stuck 0
        // write SATP = 0xffffffff, eexpect 0x803fffff (MODE=8, ASID=0, PPN=0x3fffff)
        run(12'h180, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h803FFFFF);
        check(satp_o, 32'h803FFFFF, "satp_o after write");
        run(12'h180, 2'b01, 32'h80000400, 1'b1, 32'h803FFFFF, 32'h80000400);  // satp: root 0x400000
        // SUM, MXR via mstatus
        run(12'h300, 2'b10, 32'h000C0000, 1'b1, 32'h00001888, 32'h000C1888);
        check(sum_o, 1'b1, "sum_o set");
        check(mxr_o, 1'b1, "mxr_o set");
        // clear SUM via sstatus
        run(12'h100, 2'b11, 32'h00040000, 1'b1, 32'h000C0000, 32'h00080000);
        check(sum_o, 1'b0, "sum_o cleared by sstatus");
        addr = 12'h300;
        #1;
        check(dst, 32'h00081888, "mstatus sees sstatus SUM clear");
        // ---- Sstc ----
        addr = 12'h14D;
        #1;
        check(dst, 32'hFFFFFFFF, "stimecmp reset");
        addr = 12'h15D;
        #1;
        check(dst, 32'hFFFFFFFF, "stimecmph reset");
        addr = 12'h31A;
        #1;
        check(dst, 32'h00000000, "menvcfgh reset");
        run(12'h31A, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h00000000, 32'h80000000);  // only STCE sticks
        addr = 12'h30A;
        #1;
        check(dst, 32'h00000000, "menvcfg reads 0");
        run(12'h15D, 2'b01, 32'h00000000, 1'b1, 32'hFFFFFFFF, 32'h00000000);  // stimecmp hi
        run(12'h14D, 2'b01, 32'd100, 1'b1, 32'hFFFFFFFF, 32'd100);  // stimecmp lo
        // compare: STIP = mtime >= stimecmp
        mtime = 64'd50;
        addr  = 12'h344;
        #1;
        check(dst, 32'h00000000, "STIP: mtime < stimecmp");
        mtime = 64'd100;
        #1;
        check(dst, 32'h00000020, "STIP: mtime == stimecmp");
        mtime = 64'd50;
        run(12'h344, 2'b01, 32'h00000020, 1'b1, 32'h00000000, 32'h00000000);  // STIP write ignored
        // STCE = 0: old software STIP again
        run(12'h31A, 2'b01, 32'h00000000, 1'b1, 32'h80000000, 32'h00000000);
        run(12'h344, 2'b01, 32'h00000020, 1'b1, 32'h00000000, 32'h00000020);  // STIP writable
        run(12'h344, 2'b01, 32'h00000000, 1'b1, 32'h00000020, 32'h00000000);  // clear it
        // ---- mcountinhibit ----
        addr = 12'h320;
        #1;
        check(dst, 32'h0, "mcountinhibit reset");
        run(12'h320, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h0, 32'h7FD);  // bit 1 stuck 0
        addr = 12'hB00;
        #1;
        count = dst;
        repeat (3) @(posedge clk);
        #1;
        check(dst, count, "mcycle frozen");
        run(12'h320, 2'b01, 32'h0, 1'b1, 32'h7FD, 32'h0);  // count again
        addr = 12'hB00;
        #1;
        count = dst;
        repeat (3) @(posedge clk);
        #1;
        check(dst, count + 3, "mcycle +3 after inhibit off");
        // ---- hpm counters ----
        addr = 12'h323;
        #1;
        check(dst, 32'h0, "mhpmevent3 reset");
        run(12'h323, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h0, 32'h1F);  // 5-bit select
        run(12'hB03, 2'b01, 32'h12345678, 1'b1, 32'h0, 32'h12345678);  // mhpmcounter3
        run(12'hB83, 2'b01, 32'h0000CAFE, 1'b1, 32'h0, 32'h0000CAFE);  // mhpmcounter3h
        addr = 12'hB03;
        #1;
        check(dst, 32'h12345678, "mhpmcounter3 lo kept");
        run(12'hB0A, 2'b01, 32'h00000055, 1'b1, 32'h0, 32'h55);  // mhpmcounter10
        run(12'hB0B, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h0, 32'h0);  // 11: reads 0
        check(valid, 1'b1, "mhpmcounter11 legal");
        addr = 12'h33F;
        #1;
        check(dst, 32'h0, "mhpmevent31 reads 0");
        check(valid, 1'b1, "mhpmevent31 legal");
        // ---- counteren widths ----
        wr(12'h306, 32'h0);  // known start
        run(12'h306, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h0, 32'h7FF);  // mcounteren: bits 0-10
        run(12'h306, 2'b01, 32'h0, 1'b1, 32'h7FF, 32'h0);  // back to 0
        run(12'h106, 2'b01, 32'hFFFFFFFF, 1'b1, 32'h0, 32'h7FF);  // scounteren: bits 0-10
        run(12'h106, 2'b01, 32'h0, 1'b1, 32'h7FF, 32'h0);  // back to 0
        // access from S: needs STCE and TM
        wr(12'h31A, 32'h80000000);  // STCE = 1
        wr(12'h306, 32'h00000002);  // mcounteren.TM = 1
        wr(12'h300, 32'h00000800);  // MPP = S
        do_mret;
        check(priv_o, 2'b01, "now in S");
        addr = 12'h14D;
        #1;
        check(valid, 1'b1, "S stimecmp: STCE=1 TM=1");
        addr = 12'h15D;
        #1;
        check(valid, 1'b1, "S stimecmph: STCE=1 TM=1");
        addr = 12'h31A;
        #1;
        check(valid, 1'b0, "S menvcfgh: M only");
        do_trap(32'h00000100, 32'd11);  // to M (bit 11 not delegable)
        wr(12'h31A, 32'h00000000);  // STCE = 0
        do_mret;  // back to S (MPP = S from trap)
        addr = 12'h14D;
        #1;
        check(valid, 1'b0, "S stimecmp: STCE=0");
        do_trap(32'h00000100, 32'd11);
        wr(12'h31A, 32'h80000000);  // STCE = 1
        wr(12'h306, 32'h00000000);  // TM = 0
        do_mret;
        addr = 12'h14D;
        #1;
        check(valid, 1'b0, "S stimecmp: TM=0");
        // from U: blocked by priv
        do_trap(32'h00000100, 32'd11);
        wr(12'h306, 32'h00000002);  // TM = 1
        wr(12'h300, 32'h00000000);  // MPP = U
        do_mret;
        check(priv_o, 2'b00, "now in U");
        addr = 12'h14D;
        #1;
        check(valid, 1'b0, "U stimecmp: blocked");
        addr = 12'h14D;
        #1;
        check(valid, 1'b0, "U stimecmp: blocked");
        do_trap(32'h00000100, 32'd11);  // back to M
        wr(12'hB04, 32'h0000ABCD);  // mhpmcounter4
        wr(12'hB84, 32'h00000012);  // mhpmcounter4h
        addr = 12'hC04;
        #1;
        check(dst, 32'hABCD, "hpmcounter4 = mhpmcounter4");
        check(valid, 1'b1, "hpmcounter4 in M");
        addr = 12'hC84;
        #1;
        check(dst, 32'h12, "hpmcounter4h");
        addr = 12'hC0B;
        #1;
        check(dst, 32'h0, "hpmcounter11 reads 0");
        check(valid, 1'b1, "hpmcounter11 legal in M");
        addr = 12'hC04;
        op   = 2'b01;
        we   = 1;
        #1;
        check(valid, 1'b0, "hpmcounter4 write illegal");
        we = 0;
        // S: needs mcounteren bit
        wr(12'h306, 32'h0);
        wr(12'h300, 32'h00000800);  // MPP = S
        do_mret;
        addr = 12'hC04;
        #1;
        check(valid, 1'b0, "S hpmcounter4, HPM4=0");
        do_trap(32'h100, 32'd11);
        wr(12'h306, 32'h00000010);  // mcounteren.HPM4
        wr(12'h300, 32'h00000800);
        do_mret;
        addr = 12'hC04;
        #1;
        check(valid, 1'b1, "S hpmcounter4, HPM4=1");
        addr = 12'hC05;
        #1;
        check(valid, 1'b0, "S hpmcounter5, HPM5=0");
        // U: needs both
        do_trap(32'h100, 32'd11);
        wr(12'h300, 32'h00000000);  // MPP = U
        do_mret;
        addr = 12'hC04;
        #1;
        check(valid, 1'b0, "U hpmcounter4, sHPM4=0");
        do_trap(32'h100, 32'd11);
        wr(12'h106, 32'h00000010);  // scounteren.HPM4
        wr(12'h300, 32'h00000000);
        do_mret;
        addr = 12'hC04;
        #1;
        check(valid, 1'b1, "U hpmcounter4, both set");
        do_trap(32'h100, 32'd11);  // back to M
        wr(12'h306, 32'h0);
        wr(12'h106, 32'h0);
        wr(12'h323, 32'd1);  // hpm3 counts code 1
        wr(12'hB03, 32'd0);
        wr(12'hB83, 32'd0);
        hpm_ev[1] = 1;
        repeat (5) @(posedge clk);
        #1;
        hpm_ev[1] = 0;
        addr = 12'hB03;
        #1;
        check(dst, 32'd5, "hpm3 +5 on code 1");
        wr(12'h320, 32'h8);  // inhibit HPM3
        hpm_ev[1] = 1;
        repeat (5) @(posedge clk);
        #1;
        hpm_ev[1] = 0;
        addr = 12'hB03;
        #1;
        check(dst, 32'd5, "hpm3 frozen by inhibit");
        wr(12'h320, 32'h0);
        wr(12'h324, 32'd7);  // hpm4 counts flushes
        wr(12'hB04, 32'd0);
        hpm_flush = 2;
        repeat (3) @(posedge clk);
        #1;
        hpm_flush = 0;
        addr = 12'hB04;
        #1;
        check(dst, 32'd6, "hpm4 +2 x3 on flush");
        wr(12'h325, 32'd0);  // hpm5: code 0
        wr(12'hB05, 32'd0);
        wr(12'h326, 32'd20);  // hpm6: unused code
        wr(12'hB06, 32'd0);
        hpm_ev = 11'h7FF;
        hpm_flush = 3;
        repeat (4) @(posedge clk);
        #1;
        hpm_ev = 0;
        hpm_flush = 0;
        addr = 12'hB05;
        #1;
        check(dst, 32'd0, "hpm5 code 0 never counts");
        addr = 12'hB06;
        #1;
        check(dst, 32'd0, "hpm6 code 20 never counts");
        hpm_ev[1] = 1;
        wr(12'hB03, 32'd100);  // write while event fires
        addr = 12'hB03;
        #1;
        check(dst, 32'd100, "write beats count");
        @(posedge clk);
        #1;
        check(dst, 32'd101, "then counts on");
        hpm_ev[1] = 0;
        wr(12'hB03, 32'hFFFFFFFF);  // carry into hi
        wr(12'hB83, 32'h0);
        hpm_ev[1] = 1;
        @(posedge clk);
        #1;
        hpm_ev[1] = 0;
        addr = 12'hB03;
        #1;
        check(dst, 32'h0, "hpm3 lo wraps");
        addr = 12'hB83;
        #1;
        check(dst, 32'h1, "hpm3 hi carries");
        $display("CSR testbench finished: %0d passed / %0d failed", pass, fail);
        $finish;
    end

endmodule
