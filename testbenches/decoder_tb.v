`timescale 1ns / 1ps
module decoder_tb;

    reg  [31:0] instr;
    wire        reg_write;
    wire [ 2:0] imm_sel;
    wire [ 1:0] alu_a_sel;
    wire        alu_b_sel;
    wire [ 5:0] alu_op;
    wire        mem_read;
    wire        mem_write;
    wire [ 1:0] wb_sel;
    wire        branch;
    wire        jal;
    wire        jalr;
    wire        is_sfence;
    wire        illegal;
    wire        is_lr;
    wire        is_sc;
    wire        is_amo;
    wire [ 4:0] funct5;
    wire        is_fencei;

    decoder dut (
        .instr(instr),
        .reg_write(reg_write),
        .imm_sel(imm_sel),
        .alu_a_sel(alu_a_sel),
        .alu_b_sel(alu_b_sel),
        .alu_op(alu_op),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .wb_sel(wb_sel),
        .branch(branch),
        .jal(jal),
        .jalr(jalr),
        .is_sfence(is_sfence),
        .illegal(illegal),
        .is_lr(is_lr),
        .is_sc(is_sc),
        .is_amo(is_amo),
        .funct5(funct5),
        .is_fencei(is_fencei)
    );

    // All 20 control bits glued together so each instruction is checked in one line.
    // written with _ between fields in this same order so I can see them all in the output:
    //
    //   reg_write _ imm_sel _ alu_a_sel _ alu_b_sel _ alu_op _ mem_read _ mem_write _ wb_sel _ branch _ jal _ jalr
    //       1         3          2           1          6         1          1          2        1       1     1
    //
    // imm_sel:   000 I   001 S   010 B   011 U   100 J
    // alu_a_sel: 00 rs1  01 PC   10 zero
    // alu_b_sel: 0 rs2   1 imm
    // wb_sel:    00 ALU  01 mem  10 PC+4  11 mul/div
    //
    wire [19:0] ctrl = {
        reg_write,
        imm_sel,
        alu_a_sel,
        alu_b_sel,
        alu_op,
        mem_read,
        mem_write,
        wb_sel,
        branch,
        jal,
        jalr
    };

    integer pass = 0, fail = 0;

    task check(input [31:0] i, input [19:0] exp, input ill, input [8*16:1] name);
        begin
            instr = i;
            #10;
            if (ctrl !== exp || illegal !== ill) begin
                $display("FAIL: %0s ctrl = %b illegal = %b", name, ctrl, illegal);
                fail = fail + 1;
            end else begin
                $display("PASS: %0s", name);
                pass = pass + 1;
            end
        end
    endtask
    task check_ill(input [31:0] i, input [8*16:1] name);
        begin
            instr = i;
            #10;
            if (illegal !== 1) begin
                $display("FAIL: %0s not illegal", name);
                fail = fail + 1;
            end else begin
                $display("PASS: %0s illegal", name);
                pass = pass + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("decoder.vcd");
        $dumpvars(0, decoder_tb);

        // R-type: rs1 op rs2, alu_op = {unit , sub}

        // add x3, x1, x2
        instr = 32'h0020_81B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_0_00_0_0_0) begin
            $display("FAIL: add  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: add  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sub x3, x1, x2
        instr = 32'h4020_81B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_000001_0_0_00_0_0_0) begin
            $display("FAIL: sub  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: sub  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sll x3, x1, x2
        instr = 32'h0020_91B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_100000_0_0_00_0_0_0) begin
            $display("FAIL: sll  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: sll  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // slt x3, x1, x2
        instr = 32'h0020_A1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_101000_0_0_00_0_0_0) begin
            $display("FAIL: slt  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: slt  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sltu x3, x1, x2
        instr = 32'h0020_B1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_101001_0_0_00_0_0_0) begin
            $display("FAIL: sltu ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: sltu ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // xor x3, x1, x2
        instr = 32'h0020_C1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_001000_0_0_00_0_0_0) begin
            $display("FAIL: xor  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: xor  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // srl x3, x1, x2
        instr = 32'h0020_D1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_100001_0_0_00_0_0_0) begin
            $display("FAIL: srl  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: srl  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sra x3, x1, x2
        instr = 32'h4020_D1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_100011_0_0_00_0_0_0) begin
            $display("FAIL: sra  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: sra  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // or x3, x1, x2
        instr = 32'h0020_E1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_001010_0_0_00_0_0_0) begin
            $display("FAIL: or   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: or   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // and x3, x1, x2
        instr = 32'h0020_F1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_001011_0_0_00_0_0_0) begin
            $display("FAIL: and  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: and  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // M extension

        // mul x3, x1, x2
        instr = 32'h0220_81B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_0_11_0_0_0) begin
            $display("FAIL: mul  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: mul  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // div x3, x1, x2
        instr = 32'h0220_C1B3;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_0_11_0_0_0) begin
            $display("FAIL: div  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: div  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // I-type ALU: rs1 op imm

        // addi x1, x0, 5
        instr = 32'h0050_0093;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_0_0_00_0_0_0) begin
            $display("FAIL: addi 5    ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: addi 5    ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // addi x1, x0, -1
        instr = 32'hFFF0_0093;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_0_0_00_0_0_0) begin
            $display("FAIL: addi -1   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: addi -1   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // xori x1, x1, -1
        instr = 32'hFFF0_C093;
        #10;
        if (ctrl !== 20'b1_000_00_1_001000_0_0_00_0_0_0) begin
            $display("FAIL: xori -1   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: xori -1   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // slli x1, x1, 3
        instr = 32'h0030_9093;
        #10;
        if (ctrl !== 20'b1_000_00_1_100000_0_0_00_0_0_0) begin
            $display("FAIL: slli 3    ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: slli 3    ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // srli x1, x1, 3
        instr = 32'h0030_D093;
        #10;
        if (ctrl !== 20'b1_000_00_1_100001_0_0_00_0_0_0) begin
            $display("FAIL: srli 3    ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: srli 3    ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // srai x1, x1, 3
        instr = 32'h4030_D093;
        #10;
        if (ctrl !== 20'b1_000_00_1_100011_0_0_00_0_0_0) begin
            $display("FAIL: srai 3    ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: srai 3    ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // loads: address = rs1 + imm, write memory data to rd

        // lw x5, 8(x1)
        instr = 32'h0080_A283;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_1_0_01_0_0_0) begin
            $display("FAIL: lw   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: lw   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // lb x5, 0(x1)  (same control; the byte/half/word choice comes from funct3 in memory.v)
        instr = 32'h0000_8283;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_1_0_01_0_0_0) begin
            $display("FAIL: lb   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: lb   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // stores: address = rs1 + S-imm, no register write

        // sw x2, 8(x1)
        instr = 32'h0020_A423;
        #10;
        if (ctrl !== 20'b0_001_00_1_000000_0_1_00_0_0_0) begin
            $display("FAIL: sw   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: sw   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // branches: B-imm, no register write

        // beq x3, x3, 8
        instr = 32'h0031_8463;
        #10;
        if (ctrl !== 20'b0_010_00_0_000000_0_0_00_1_0_0) begin
            $display("FAIL: beq  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: beq  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // bne x1, x2, 8
        instr = 32'h0020_9463;
        #10;
        if (ctrl !== 20'b0_010_00_0_000000_0_0_00_1_0_0) begin
            $display("FAIL: bne  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: bne  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // upper immediates

        // lui x1, 0x12345  (0 + imm)
        instr = 32'h1234_50B7;
        #10;
        if (ctrl !== 20'b1_011_10_1_000000_0_0_00_0_0_0) begin
            $display("FAIL: lui   ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: lui   ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // auipc x1, 0x12345  (PC + imm)
        instr = 32'h1234_5097;
        #10;
        if (ctrl !== 20'b1_011_01_1_000000_0_0_00_0_0_0) begin
            $display("FAIL: auipc ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: auipc ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // jumps: write PC+4 to rd

        // jal x4, 4  (target = PC + imm, computed in core.v, not the ALU)
        instr = 32'h0040_026F;
        #10;
        if (ctrl !== 20'b1_100_00_0_000000_0_0_10_0_1_0) begin
            $display("FAIL: jal  ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: jal  ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // jalr x1, 0(x5)  (target = rs1 + imm, computed by the ALU)
        instr = 32'h0002_80E7;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_0_0_10_0_0_1) begin
            $display("FAIL: jalr ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: jalr ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // atomoic
        // lr.w a0, (a1)
        instr = 32'h1005_A52F;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_1_0_01_0_0_0 || is_lr !== 1) begin
            $display("FAIL: lr.w ctrl = %b is_lr = %b", ctrl, is_lr);
            fail = fail + 1;
        end else begin
            $display("PASS: lr.w ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sc.w a2, a3, (a1)
        instr = 32'h18D5_A62F;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_1_00_0_0_0 || is_sc !== 1) begin
            $display("FAIL: sc.w ctrl = %b is_sc = %b", ctrl, is_sc);
            fail = fail + 1;
        end else begin
            $display("PASS: sc.w ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // amoswap.w.aq t0, t1, (a0)
        instr = 32'h0C65_22AF;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_1_00_0_0_0 || is_amo !== 1) begin
            $display("FAIL: amoswap.w.aq ctrl = %b is_amo = %b", ctrl, is_amo);
            fail = fail + 1;
        end else begin
            $display("PASS: amoswap.w.aq ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // amoadd.w x0, a1, (a0)
        instr = 32'h00B5_202F;
        #10;
        if (ctrl !== 20'b1_000_00_0_000000_0_1_00_0_0_0 || is_amo !== 1) begin
            $display("FAIL: amoadd.w ctrl = %b is_amo = %b", ctrl, is_amo);
            fail = fail + 1;
        end else begin
            $display("PASS: amoadd.w ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // AMO opcode, funct3 = 011 (no .d on RV32): illegal
        instr = 32'h00B5_302F;
        #10;
        if (ctrl !== 20'b0 || illegal !== 1) begin
            $display("FAIL: amo funct3=011 ctrl = %b illegal = %b", ctrl, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: amo funct3=011 illegal");
            pass = pass + 1;
        end

        // lr.w with rs2 = x1: illegal
        instr = 32'h1015_A52F;
        #10;
        if (ctrl !== 20'b0 || illegal !== 1) begin
            $display("FAIL: lr.w rs2!=0 ctrl = %b illegal = %b", ctrl, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: lr.w rs2!=0 illegal");
            pass = pass + 1;
        end

        // funct5 = 00101 (not an AMO): illegal
        instr = 32'h28B5_202F;
        #10;
        if (ctrl !== 20'b0 || illegal !== 1) begin
            $display("FAIL: funct5=00101 ctrl = %b illegal = %b", ctrl, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: funct5=00101 illegal");
            pass = pass + 1;
        end

        // addi x1, x0, 0x81 (top bits 00001): not an AMO
        instr = 32'h0810_0093;
        #10;
        if (ctrl !== 20'b1_000_00_1_000000_0_0_00_0_0_0 || is_amo !== 0) begin
            $display("FAIL: addi 0x81 ctrl = %b is_amo = %b", ctrl, is_amo);
            fail = fail + 1;
        end else begin
            $display("PASS: addi 0x81 not amo");
            pass = pass + 1;
        end
	// B + Zicond
        check(32'h4020_F1B3, 20'b1_000_00_0_001111_0_0_00_0_0_0, 0, "andn");
        check(32'h4020_E1B3, 20'b1_000_00_0_001110_0_0_00_0_0_0, 0, "orn");
        check(32'h4020_C1B3, 20'b1_000_00_0_001100_0_0_00_0_0_0, 0, "xnor");
        check(32'h0800_C1B3, 20'b1_000_00_0_111010_0_0_00_0_0_0, 0, "zext.h");
        check(32'h0A20_C1B3, 20'b1_000_00_0_101010_0_0_00_0_0_0, 0, "min");
        check(32'h0A20_D1B3, 20'b1_000_00_0_101011_0_0_00_0_0_0, 0, "minu");
        check(32'h0A20_E1B3, 20'b1_000_00_0_101110_0_0_00_0_0_0, 0, "max");
        check(32'h0A20_F1B3, 20'b1_000_00_0_101111_0_0_00_0_0_0, 0, "maxu");
        check(32'h0E20_D1B3, 20'b1_000_00_0_011011_0_0_00_0_0_0, 0, "czero.eqz");
        check(32'h0E20_F1B3, 20'b1_000_00_0_011111_0_0_00_0_0_0, 0, "czero.nez");
        check(32'h2020_A1B3, 20'b1_000_00_0_000010_0_0_00_0_0_0, 0, "sh1add");
        check(32'h2020_C1B3, 20'b1_000_00_0_000100_0_0_00_0_0_0, 0, "sh2add");
        check(32'h2020_E1B3, 20'b1_000_00_0_000110_0_0_00_0_0_0, 0, "sh3add");
        check(32'h2820_91B3, 20'b1_000_00_0_010010_0_0_00_0_0_0, 0, "bset");
        check(32'h4820_91B3, 20'b1_000_00_0_010111_0_0_00_0_0_0, 0, "bclr");
        check(32'h4820_D1B3, 20'b1_000_00_0_100110_0_0_00_0_0_0, 0, "bext");
        check(32'h6820_91B3, 20'b1_000_00_0_010000_0_0_00_0_0_0, 0, "binv");
        check(32'h6020_91B3, 20'b1_000_00_0_100100_0_0_00_0_0_0, 0, "rol");
        check(32'h6020_D1B3, 20'b1_000_00_0_100101_0_0_00_0_0_0, 0, "ror");
        check(32'h6000_9193, 20'b1_000_00_1_110000_0_0_00_0_0_0, 0, "clz");
        check(32'h6010_9193, 20'b1_000_00_1_110001_0_0_00_0_0_0, 0, "ctz");
        check(32'h6020_9193, 20'b1_000_00_1_110010_0_0_00_0_0_0, 0, "cpop");
        check(32'h6040_9193, 20'b1_000_00_1_111000_0_0_00_0_0_0, 0, "sext.b");
        check(32'h6050_9193, 20'b1_000_00_1_111001_0_0_00_0_0_0, 0, "sext.h");
        check(32'h2850_9193, 20'b1_000_00_1_010010_0_0_00_0_0_0, 0, "bseti");
        check(32'h4850_9193, 20'b1_000_00_1_010111_0_0_00_0_0_0, 0, "bclri");
        check(32'h6850_9193, 20'b1_000_00_1_010000_0_0_00_0_0_0, 0, "binvi");
        check(32'h4850_D193, 20'b1_000_00_1_100110_0_0_00_0_0_0, 0, "bexti");
        check(32'h6050_D193, 20'b1_000_00_1_100101_0_0_00_0_0_0, 0, "rori");
        check(32'h2870_D193, 20'b1_000_00_1_111011_0_0_00_0_0_0, 0, "orc.b");
        check(32'h6980_D193, 20'b1_000_00_1_111100_0_0_00_0_0_0, 0, "rev8");

        // near-misses: illegal
        check_ill(32'h0C20_E1B3, "max f7 0000110");
        check_ill(32'h6030_9193, "clz rs2=00011");
        check_ill(32'h2880_D193, "orc.b rs2=01000");
        check_ill(32'h0820_C1B3, "zext.h rs2=x2");
        check_ill(32'h6250_D193, "rori imm[5]=1");
        check_ill(32'h6990_D193, "rev8 rs2=11001");
        check_ill(32'h0E20_E1B3, "czero f3=110");
        check_ill(32'h2020_B1B3, "sh1add f3=011");

        // fence  (MISC-MEM: a no-op on this CPU)
        instr = 32'h0FF0_000F;
        #10;
        if (ctrl !== 20'b0) begin
            $display("FAIL: fence ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: fence ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sfence.vma x0, x0
        instr = 32'h1200_0073;
        #10;
        if (ctrl !== 20'b0 || is_sfence !== 1 || illegal !== 0) begin
            $display("FAIL: sfence.vma x0,x0 ctrl = %b sfence = %b illegal = %b", ctrl, is_sfence,
                     illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: sfence.vma x0,x0 ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sfence.vma a0, a1  (rs1, rs2 can be anything)
        instr = 32'h12B5_0073;
        #10;
        if (ctrl !== 20'b0 || is_sfence !== 1 || illegal !== 0) begin
            $display("FAIL: sfence.vma a0,a1 ctrl = %b sfence = %b illegal = %b", ctrl, is_sfence,
                     illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: sfence.vma a0,a1 ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // sfence funct7 with rd = x1  (reserved: illegal)
        instr = 32'h1200_00F3;
        #10;
        if (is_sfence !== 0 || illegal !== 1) begin
            $display("FAIL: sfence rd!=0 sfence = %b illegal = %b", is_sfence, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: sfence rd!=0 illegal");
            pass = pass + 1;
        end

        // fence.i
        instr = 32'h0000_100F;
        #10;
        if (ctrl !== 20'b0 || is_fencei !== 1 || illegal !== 0) begin
            $display("FAIL: fence.i ctrl = %b is_fencei = %b illegal = %b", ctrl, is_fencei, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: fence.i ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // fence.i with rd=5, rs1=6, imm=0x123  (reserved fields: ignored)
        instr = 32'h1233_128F;
        #10;
        if (ctrl !== 20'b0 || is_fencei !== 1 || illegal !== 0) begin
            $display("FAIL: fence.i fields set ctrl = %b is_fencei = %b illegal = %b", ctrl, is_fencei,
                     illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: fence.i fields set ignored");
            pass = pass + 1;
        end

        // MISC-MEM funct3 = 010: illegal
        instr = 32'h0000_200F;
        #10;
        if (is_fencei !== 0 || illegal !== 1) begin
            $display("FAIL: misc-mem funct3=010 is_fencei = %b illegal = %b", is_fencei, illegal);
            fail = fail + 1;
        end else begin
            $display("PASS: misc-mem funct3=010 illegal");
            pass = pass + 1;
        end

        // ecall  (SYSTEM: a no-op for now, gets real behaviour in stage 3)
        instr = 32'h0000_0073;
        #10;
        if (ctrl !== 20'b0) begin
            $display("FAIL: ecall ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: ecall ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // all zeros  (not a valid instruction: opcode 0000000)
        instr = 32'h0000_0000;
        #10;
        if (ctrl !== 20'b0) begin
            $display("FAIL: 00000000 ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: 00000000 ctrl = %b", ctrl);
            pass = pass + 1;
        end

        // all ones  (not a valid instruction: opcode 1111111)
        instr = 32'hFFFF_FFFF;
        #10;
        if (ctrl !== 20'b0) begin
            $display("FAIL: FFFFFFFF ctrl = %b", ctrl);
            fail = fail + 1;
        end else begin
            $display("PASS: FFFFFFFF ctrl = %b", ctrl);
            pass = pass + 1;
        end

        $display("decoder testbench finished: %0d passed / %0d failed", pass, fail);
        $finish;
    end
endmodule
