`default_nettype none
`timescale 1ns / 1ps
// pipelined cpu core
module core_pipe #(
    parameter RESET_PC = 32'h00000000
) (
    input  wire        clk,
    rst,
    // instruction memory
    input  wire [31:0] instr,
    output wire [31:0] instr_addr,
    // data memory
    input  wire [31:0] mem_rdata,
    output wire [31:0] mem_addr,
    output wire [31:0] mem_wdata,
    output wire        mem_write,
    output wire        mem_read,
    output wire [ 2:0] mem_funct3,
    // interrupts
    input  wire        timer_irq,    // from timer: mtime >= mtimecmp
    input  wire [ 1:0] ext_irq,      // plic: [0] M, [1] S
    input  wire [63:0] mtime,        // from timer
    output wire        load_commit,
    output wire [31:0] commit_addr,
    output wire        instr_en
);
    //IF/ID
    reg [31:0] if_id_pc, if_id_instr, if_id_pc_plus4;
    reg if_id_valid;
    reg if_id_ipf;  // instruction page fault

    //ID/EX
    reg [31:0] id_ex_pc, id_ex_pc_plus4, id_ex_rs1_data, id_ex_rs2_data, id_ex_imm;
    reg [4:0] id_ex_rd, id_ex_rs1, id_ex_rs2;
    reg [5:0] id_ex_alu_op;
    reg [2:0] id_ex_funct3;
    reg [1:0] id_ex_alu_a_sel, id_ex_wb_sel;
    reg
        id_ex_alu_b_sel,
        id_ex_branch,
        id_ex_jal,
        id_ex_jalr,
        id_ex_mem_read,
        id_ex_mem_write,
        id_ex_reg_write;
    reg id_ex_sfence;
    reg id_ex_is_csr;
    reg id_ex_illegal, id_ex_ecall, id_ex_ebreak, id_ex_mret;  // trap flags
    reg id_ex_sret;  // sret flag
    reg id_ex_valid;
    reg [31:0] id_ex_instr;
    reg id_ex_ipf;
    reg id_ex_is_lr, id_ex_is_sc, id_ex_is_amo;
    reg [4:0] id_ex_funct5;
    reg id_ex_fencei;
    //EX/MEM
    reg [31:0] ex_mem_alu_result, ex_mem_multdiv_result, ex_mem_rs2_data, ex_mem_pc_plus4;
    reg ex_mem_is_csr, ex_mem_csr_we;
    reg [11:0] ex_mem_csr_addr;
    reg [31:0] ex_mem_csr_src;
    reg [ 4:0] ex_mem_rd;
    reg [ 2:0] ex_mem_funct3;
    reg [ 1:0] ex_mem_wb_sel;
    reg ex_mem_mem_read, ex_mem_mem_write, ex_mem_reg_write;
    reg ex_mem_illegal, ex_mem_ecall, ex_mem_ebreak, ex_mem_mret;  // trap flags
    reg ex_mem_sret;
    reg ex_mem_valid;
    reg [31:0] ex_mem_instr;
    reg ex_mem_sfence;
    reg [31:0] ex_mem_va;  // ld/sw addr
    reg ex_mem_is_lr, ex_mem_is_sc, ex_mem_is_amo;
    reg [4:0] ex_mem_funct5;
    reg ex_mem_ipf;
    reg ex_mem_fencei;
    reg ex_mem_cti;  // branch/jump
    reg ex_mem_taken;  // redirected in EX

    //M1/M2
    reg m2_valid;
    reg [31:0] m2_alu_result, m2_multdiv_result, m2_rs2_data, m2_pc_plus4;
    reg m2_is_csr, m2_csr_we;
    reg [11:0] m2_csr_addr;
    reg [31:0] m2_csr_src;
    reg [ 4:0] m2_rd;
    reg [ 2:0] m2_funct3;
    reg [ 1:0] m2_wb_sel;
    reg m2_mem_read, m2_mem_write, m2_reg_write;
    reg m2_illegal, m2_ecall, m2_ebreak, m2_mret, m2_sret;
    reg [31:0] m2_instr;
    reg m2_sfence, m2_ipf, m2_fencei, m2_cti, m2_taken;
    reg [31:0] m2_va, m2_pa;  // ld/st addr
    reg m2_fault;  // page fault
    reg m2_miss;  // needs mmu: walk or port busy
    reg m2_is_lr, m2_is_sc, m2_is_amo;
    reg [4:0] m2_funct5;

    //MEM/WB
    reg [31:0] mem_wb_alu_result, mem_wb_multdiv_result, mem_wb_pc_plus4;
    reg [4:0] mem_wb_rd;
    reg [1:0] mem_wb_wb_sel;
    reg mem_wb_reg_write;

    //IF
    reg [31:0] pc;
    wire [31:0] if_pc_plus4, pc_next;
    wire atom_busy;

    wire ex_redirect;
    wire [31:0] mmu_pa, ptw_addr;  // dtlb out
    wire stall, ex_busy;
    wire mmu_stall, mmu_fault, ptw_busy;  // dtlb miss / page fault
    wire ex_hold = ex_busy;  // hold IF ID EX
    wire m2_walk = m2_valid && m2_miss;  // m2 redoes lookup
    wire m1_req = ex_mem_valid && (ex_mem_mem_read || ex_mem_mem_write);  // ld/st in M1
    wire m2_port = m2_valid && (m2_mem_read || m2_mem_write);  // M2 uses port
    wire mem_hold = m2_walk || atom_busy;  // all from regs
    wire ex_redirect_raw;
    wire [31:0] ex_rs1, ex_rs2;  // forwarded operands
    wire [31:0] csr_satp;
    wire csr_sum, csr_mxr;
    wire csr_valid, csr_int_pending;
    wire [31:0] csr_int_cause;  // M timer -> 0x80000007, S timer -> 0x80000005
    wire [31:0] csr_trap_vec, csr_mepc, csr_sepc;  // trap, mret, sret targets
    wire [1:0] priv_o;  // current privilege mode
    wire take_trap, mem_trap, mret_ok, sret_ok;
    wire [31:0] mem_cause, mem_tval, trap_target, fetch_addr;
    wire refetch, tlb_flush;
    wire mem_flush = mem_trap || refetch;  // flush younger instrs
    wire [31:0] flush_target = mem_trap ? trap_target : m2_pc_plus4;  // trap or pc+4


    wire [31:0] fetch_pa;  // translated fetch
    wire i_ok, i_fault;
    wire f_hold = stall || ex_hold || mem_hold;  // back end not taking
    wire f1_miss = !i_ok && !i_fault;  // itlb walking
    // F2: bram output stage
    reg [31:0] f2_pc;
    reg f2_valid, f2_pf;
    assign instr_en   = !f_hold;  // bram output is F2
    assign instr_addr = fetch_pa;

    // F1: pc -> itlb -> bram addr
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc       <= RESET_PC;
            f2_pc    <= 0;
            f2_valid <= 0;
            f2_pf    <= 0;
        end else if (mem_flush) begin
            pc       <= flush_target;
            f2_valid <= 0;
        end else if (ex_redirect) begin
            pc       <= pc_next;
            f2_valid <= 0;
        end else if (!f_hold) begin
            f2_pc    <= pc;
            f2_valid <= !f1_miss;  // miss: bubble
            f2_pf    <= i_fault;
            if (!f1_miss) pc <= if_pc_plus4;
        end
    end
    assign if_pc_plus4 = pc + 4;
    assign load_commit = m2_valid && m2_mem_read && !mem_trap && !mem_hold;
    assign commit_addr = m2_pa;  // physical, for mmio

    // F2 -> ID
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            if_id_pc       <= 0;
            if_id_instr    <= 32'h00000013;  // addi x0, x0, 0
            if_id_pc_plus4 <= 0;
            if_id_valid    <= 0;
            if_id_ipf      <= 0;
        end else if (mem_flush || ex_redirect) begin  // kill
            if_id_instr <= 32'h00000013;
            if_id_valid <= 0;
            if_id_ipf   <= 0;
        end else if (!f_hold) begin
            if_id_pc       <= f2_pc;
            if_id_instr    <= (f2_valid && !f2_pf) ? instr : 32'h00000013;  // fault or bubble: nop
            if_id_pc_plus4 <= f2_pc + 4;
            if_id_valid    <= f2_valid;
            if_id_ipf      <= f2_valid && f2_pf;
        end
    end
    //ID
    wire [4:0] id_rs1, id_rs2, id_rd;
    wire [5:0] id_alu_op;
    wire [2:0] id_funct3, id_imm_sel;
    wire [1:0] id_alu_a_sel, id_wb_sel;
    wire id_alu_b_sel, id_reg_write, id_mem_read, id_mem_write;
    wire id_branch, id_jal, id_jalr, id_is_csr, id_illegal, id_ecall, id_ebreak, id_mret, id_sret;
    wire id_sfence;
    wire id_is_lr, id_is_sc, id_is_amo;
    wire [4:0] id_funct5;
    wire id_fencei;

    wire [31:0] id_rs1_data, id_rs2_data, id_imm, wb_data;

    assign id_rs1 = if_id_instr[19:15];
    assign id_rs2 = if_id_instr[24:20];
    assign id_rd = if_id_instr[11:7];
    assign id_funct3 = if_id_instr[14:12];
    hazard_unit u_hazard (
        .id_ex_mem_read(id_ex_mem_read || id_ex_is_sc || id_ex_is_amo),
        .id_ex_is_csr(id_ex_is_csr),
        .id_ex_wb_sel(id_ex_wb_sel),
        .id_ex_funct3(id_ex_funct3),
        .id_ex_rd(id_ex_rd),
        .m1_late(ex_mem_mem_read || ex_mem_is_sc || ex_mem_is_amo || ex_mem_is_csr),
        .m1_rd(ex_mem_rd),
        .id_rs1(id_rs1),
        .id_rs2(id_rs2),
        .stall(stall)
    );
    decoder u_decoder (
        .instr(if_id_instr),
        .reg_write(id_reg_write),
        .imm_sel(id_imm_sel),
        .alu_a_sel(id_alu_a_sel),
        .alu_b_sel(id_alu_b_sel),
        .alu_op(id_alu_op),
        .mem_read(id_mem_read),
        .mem_write(id_mem_write),
        .wb_sel(id_wb_sel),
        .branch(id_branch),
        .jal(id_jal),
        .jalr(id_jalr),
        .is_csr(id_is_csr),
        .is_ecall(id_ecall),
        .is_ebreak(id_ebreak),
        .is_mret(id_mret),
        .is_sret(id_sret),
        .illegal(id_illegal),
        .is_sfence(id_sfence),
        .is_lr(id_is_lr),
        .is_sc(id_is_sc),
        .is_amo(id_is_amo),
        .funct5(id_funct5),
        .is_fencei(id_fencei)
    );

    immgen u_immgen (
        .instr(if_id_instr),
        .imm_sel(id_imm_sel),
        .imm(id_imm)
    );

    reg32 u_reg32 (
        .clk(clk),
        .we(mem_wb_reg_write),  // write comes from wb stage
        .reset(rst),
        .rs1(id_rs1),
        .rs2(id_rs2),
        .rd(mem_wb_rd),
        .wd(wb_data),
        .rd1(id_rs1_data),
        .rd2(id_rs2_data)
    );

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            id_ex_pc        <= 0;
            id_ex_pc_plus4  <= 0;
            id_ex_rs1_data  <= 0;
            id_ex_rs2_data  <= 0;
            id_ex_imm       <= 0;
            id_ex_rd        <= 0;
            id_ex_rs1       <= 0;
            id_ex_rs2       <= 0;
            id_ex_alu_op    <= 0;
            id_ex_funct3    <= 0;
            id_ex_alu_a_sel <= 0;
            id_ex_alu_b_sel <= 0;
            id_ex_wb_sel    <= 0;
            id_ex_branch    <= 0;
            id_ex_jal       <= 0;
            id_ex_jalr      <= 0;
            id_ex_mem_read  <= 0;
            id_ex_mem_write <= 0;
            id_ex_reg_write <= 0;
            id_ex_is_csr    <= 0;
            id_ex_illegal   <= 0;
            id_ex_ecall     <= 0;
            id_ex_ebreak    <= 0;
            id_ex_mret      <= 0;
            id_ex_valid     <= 0;
            id_ex_sret      <= 0;
            id_ex_instr     <= 0;
            id_ex_sfence    <= 0;
            id_ex_ipf       <= 0;
            id_ex_is_lr     <= 0;
            id_ex_is_sc     <= 0;
            id_ex_is_amo    <= 0;
            id_ex_funct5    <= 0;
            id_ex_fencei    <= 0;
        end else if (mem_flush || (!ex_hold && !mem_hold && (ex_redirect || stall))) begin
            id_ex_valid     <= 0;  // bubble
            id_ex_reg_write <= 0;  // bubble
            id_ex_mem_write <= 0;
            id_ex_mem_read  <= 0;
            id_ex_branch    <= 0;
            id_ex_wb_sel    <= 0;
            id_ex_jal       <= 0;
            id_ex_jalr      <= 0;
            id_ex_rd        <= 0;
            id_ex_is_csr    <= 0;
            id_ex_illegal   <= 0;
            id_ex_ecall     <= 0;
            id_ex_ebreak    <= 0;
            id_ex_mret      <= 0;
            id_ex_sret      <= 0;
            id_ex_instr     <= 0;
            id_ex_sfence    <= 0;
            id_ex_ipf       <= 0;
            id_ex_is_lr     <= 0;
            id_ex_is_sc     <= 0;
            id_ex_is_amo    <= 0;
            id_ex_fencei    <= 0;
        end else if (ex_hold || mem_hold) begin  // hold, keep forwarded operands
            id_ex_rs1_data <= ex_rs1;
            id_ex_rs2_data <= ex_rs2;
        end else begin
            id_ex_pc        <= if_id_pc;
            id_ex_pc_plus4  <= if_id_pc_plus4;
            id_ex_rs1_data  <= id_rs1_data;
            id_ex_rs2_data  <= id_rs2_data;
            id_ex_imm       <= id_imm;
            id_ex_rd        <= id_rd;
            id_ex_rs1       <= id_rs1;
            id_ex_rs2       <= id_rs2;
            id_ex_alu_op    <= id_alu_op;
            id_ex_funct3    <= id_funct3;
            id_ex_alu_a_sel <= id_alu_a_sel;
            id_ex_alu_b_sel <= id_alu_b_sel;
            id_ex_wb_sel    <= id_wb_sel;
            id_ex_branch    <= id_branch;
            id_ex_jal       <= id_jal;
            id_ex_jalr      <= id_jalr;
            id_ex_mem_read  <= id_mem_read;
            id_ex_mem_write <= id_mem_write;
            id_ex_reg_write <= id_reg_write;
            id_ex_is_csr    <= id_is_csr;
            id_ex_illegal   <= id_illegal;
            id_ex_ecall     <= id_ecall;
            id_ex_ebreak    <= id_ebreak;
            id_ex_mret      <= id_mret;
            id_ex_valid     <= if_id_valid;  // valid instruction moving into EX stage
            id_ex_sret      <= id_sret;
            id_ex_instr     <= if_id_instr;
            id_ex_sfence    <= id_sfence;
            id_ex_ipf       <= if_id_ipf;
            id_ex_is_lr     <= id_is_lr;
            id_ex_is_sc     <= id_is_sc;
            id_ex_is_amo    <= id_is_amo;
            id_ex_funct5    <= id_funct5;
            id_ex_fencei    <= id_fencei;
        end
    end

    //EX
    wire [31:0] ex_alu_a, ex_alu_b, ex_alu_result, mem_mul_result;
    wire [31:0] ex_branch_target, ex_jalr_target;
    wire ex_branch_taken;
    wire ex_atomic = id_ex_is_lr || id_ex_is_sc || id_ex_is_amo;
    wire div_busy, div_done;
    // div result waits here if MEM holds when it finishes
    reg div_ready;
    always @(posedge clk or posedge rst) begin
        if (rst) div_ready <= 0;
        else if (mem_flush || !mem_hold) div_ready <= 0;
        else if (div_done) div_ready <= 1;
    end
    wire ex_is_div = (id_ex_wb_sel == 2'b11) && id_ex_funct3[2];  // funct3[2] = 1 for div/rem, 0 for mul
    wire div_start = ex_is_div && !div_busy && !div_done && !div_ready;
    wire [31:0] div_result;
    forward_unit u_forward (
        .id_ex_rs1(id_ex_rs1),
        .id_ex_rs2(id_ex_rs2),
        .id_ex_rs1_data(id_ex_rs1_data),
        .id_ex_rs2_data(id_ex_rs2_data),
        .ex_mem_reg_write(ex_mem_reg_write),
        .ex_mem_rd(ex_mem_rd),
        .ex_mem_wb_sel(ex_mem_wb_sel),
        .ex_mem_alu_result(ex_mem_alu_result),
        .ex_mem_multdiv_result(ex_mem_multdiv_result),
        .ex_mem_pc_plus4(ex_mem_pc_plus4),
        .m2_reg_write(m2_reg_write),
        .m2_rd(m2_rd),
        .m2_wb_sel(m2_wb_sel),
        .m2_alu_result(m2_alu_result),
        .m2_multdiv_result(m2_multdiv_result),
        .m2_pc_plus4(m2_pc_plus4),
        .mem_wb_reg_write(mem_wb_reg_write),
        .mem_wb_rd(mem_wb_rd),
        .wb_data(wb_data),
        .ex_rs1(ex_rs1),
        .ex_rs2(ex_rs2)
    );

    assign ex_busy = (ex_is_div && !div_done) || atom_busy;
    // alu muxes
    assign ex_alu_a = (id_ex_alu_a_sel == 2'b01) ? id_ex_pc : (id_ex_alu_a_sel == 2'b10) ? 32'b0 : ex_rs1;
    assign ex_alu_b = (id_ex_alu_b_sel == 1'b1) ? id_ex_imm : ex_rs2;
    //jump targets
    assign ex_branch_target = id_ex_pc + id_ex_imm;
    wire [31:0] ex_addr = ex_rs1 + (ex_atomic ? 32'b0 : id_ex_imm);  // rs1 + imm, jalr & ld/st; atomics use rs1
    wire [31:0] ex_csr_src = id_ex_funct3[2] ? {27'b0, id_ex_rs1} : ex_rs1;  // uimm or rs1
    wire ex_csr_we = id_ex_is_csr && ((id_ex_funct3[1:0] == 2'b01) || (id_ex_rs1 != 0)); // W always, S/C only if rs1 != 0
    wire atom_amo_wr, atom_sc_ok;
    wire [31:0] atom_wdata, atom_result;

    assign ex_jalr_target = {ex_addr[31:1], 1'b0};  // rs1 + imm, bit 0 cleared
    assign ex_redirect = ex_redirect_raw && !mem_hold;  // redirect when ex move
    reg ex_redirect_q;
    always @(posedge clk or posedge rst) begin
        if (rst) ex_redirect_q <= 0;
        else ex_redirect_q <= ex_redirect_raw;
    end
    next_pc #(
        .RESET_PC(RESET_PC)
    ) u_next_pc (
        .rst(rst),
        .mem_trap(mem_flush),
        .retry(1'b0),
        .branch(id_ex_branch),
        .branch_taken(ex_branch_taken),
        .jal(id_ex_jal),
        .jalr(id_ex_jalr),
        .pc(pc),
        .pc_plus4(if_pc_plus4),
        .branch_target(ex_branch_target),
        .jalr_target(ex_jalr_target),
        .trap_target(flush_target),
        .redirect(ex_redirect_raw),
        .pc_next(pc_next),
        .fetch_addr(fetch_addr)
    );
    //alu
    alu u_alu (
        .a(ex_alu_a),
        .b(ex_alu_b),
        .alu_op(id_ex_alu_op),
        .result(ex_alu_result)
    );
    multiplier u_multiplier (
        .clk(clk),
        .a(ex_rs1),
        .b(ex_rs2),
        .op(id_ex_funct3[1:0]),
        .result(mem_mul_result)
    );
    divider u_divider (
        .clk(clk),
        .rst(rst),
        .start(div_start),
        .a(ex_rs1),
        .b(ex_rs2),
        .op(id_ex_funct3[1:0]),
        .flush(mem_flush),
        .busy(div_busy),
        .done(div_done),
        .result(div_result)
    );
    branch_unit u_branch_unit (
        .a(ex_rs1),
        .b(ex_rs2),
        .funct3(id_ex_funct3),
        .branch_taken(ex_branch_taken)
    );
    // data mmu
    mmu u_mmu (
        .clk(clk),
        .rst(rst),
        .i_req(1'b1),
        .i_va(pc),  // from f1
        .i_kill(ex_redirect_q || mem_flush),
        .i_pa(fetch_pa),
        .i_ok(i_ok),
        .i_fault(i_fault),
        .req(m2_walk || m1_req || m2_port),  // m2_port blocks i-walk
        .store(m2_walk ? m2_mem_write : ex_mem_mem_write),
        .va(m2_walk ? m2_va : ex_mem_va),  // replay m2
        .walk_en(m2_walk),  // d-walk only from m2
        .priv(priv_o),
        .satp(csr_satp),
        .sum(csr_sum),
        .mxr(csr_mxr),
        .tlb_flush(tlb_flush),
        .kill(mem_flush),
        .pa(mmu_pa),
        .stall(mmu_stall),
        .fault(mmu_fault),
        .ptw_busy(ptw_busy),
        .ptw_addr(ptw_addr),
        .mem_rdata(mem_rdata)
    );
    atomic_unit u_atomic_unit (
        .clk(clk),
        .rst(rst),
        .is_lr(m2_valid && m2_is_lr),
        .is_sc(m2_valid && m2_is_sc),
        .is_amo(m2_valid && m2_is_amo),
        .funct5(m2_funct5),
        .pa(m2_pa),
        .rs2(m2_rs2_data),
        .go(!m2_miss && !m2_fault),
        .advance(!mem_flush && !mem_hold),
        .clear(mem_flush),
        .mem_rdata(mem_rdata),
        .amo_wr(atom_amo_wr),
        .amo_wdata(atom_wdata),
        .sc_ok(atom_sc_ok),
        .busy(atom_busy),
        .result(atom_result)
    );
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ex_mem_alu_result     <= 0;
            ex_mem_multdiv_result <= 0;
            ex_mem_rs2_data       <= 0;
            ex_mem_pc_plus4       <= 0;
            ex_mem_rd             <= 0;
            ex_mem_funct3         <= 0;
            ex_mem_wb_sel         <= 0;
            ex_mem_mem_read       <= 0;
            ex_mem_mem_write      <= 0;
            ex_mem_reg_write      <= 0;
            ex_mem_is_csr         <= 0;
            ex_mem_csr_we         <= 0;
            ex_mem_csr_addr       <= 0;
            ex_mem_csr_src        <= 0;
            ex_mem_illegal        <= 0;
            ex_mem_ecall          <= 0;
            ex_mem_ebreak         <= 0;
            ex_mem_mret           <= 0;
            ex_mem_valid          <= 0;
            ex_mem_sret           <= 0;
            ex_mem_instr          <= 0;
            ex_mem_sfence         <= 0;
            ex_mem_va             <= 0;
            ex_mem_is_lr          <= 0;
            ex_mem_is_sc          <= 0;
            ex_mem_is_amo         <= 0;
            ex_mem_funct5         <= 0;
            ex_mem_ipf            <= 0;
            ex_mem_fencei         <= 0;
            ex_mem_cti            <= 0;
            ex_mem_taken          <= 0;
        end else if (mem_hold && !mem_flush) begin
            // hold: MEM instr stays
        end else if (mem_flush || ex_hold) begin
            ex_mem_valid     <= 0;
            ex_mem_reg_write <= 0;
            ex_mem_mem_write <= 0;
            ex_mem_mem_read  <= 0;
            ex_mem_rd        <= 0;
            ex_mem_is_csr    <= 0;
            ex_mem_csr_we    <= 0;
            ex_mem_illegal   <= 0;
            ex_mem_ecall     <= 0;
            ex_mem_ebreak    <= 0;
            ex_mem_mret      <= 0;
            ex_mem_sret      <= 0;
            ex_mem_instr     <= 0;
            ex_mem_sfence    <= 0;
            ex_mem_is_lr     <= 0;
            ex_mem_is_sc     <= 0;
            ex_mem_is_amo    <= 0;
            ex_mem_ipf       <= 0;
            ex_mem_fencei    <= 0;
            ex_mem_cti       <= 0;
            ex_mem_taken     <= 0;
        end else begin
            ex_mem_valid          <= id_ex_valid;  // valid instruction moving into MEM stage
            ex_mem_alu_result     <= ex_alu_result;
            ex_mem_va             <= ex_addr;
            ex_mem_multdiv_result <= div_result;
            ex_mem_rs2_data       <= ex_rs2;
            ex_mem_pc_plus4       <= id_ex_pc_plus4;
            ex_mem_rd             <= id_ex_rd;
            ex_mem_funct3         <= id_ex_funct3;
            ex_mem_wb_sel         <= id_ex_wb_sel;
            ex_mem_mem_read       <= id_ex_mem_read;
            ex_mem_mem_write      <= id_ex_mem_write;
            ex_mem_reg_write      <= id_ex_reg_write;
            ex_mem_is_csr         <= id_ex_is_csr;
            ex_mem_csr_we         <= ex_csr_we;
            ex_mem_csr_addr       <= id_ex_imm[11:0];  // csr addr
            ex_mem_csr_src        <= ex_csr_src;
            ex_mem_illegal        <= id_ex_illegal;
            ex_mem_ecall          <= id_ex_ecall;
            ex_mem_ebreak         <= id_ex_ebreak;
            ex_mem_mret           <= id_ex_mret;
            ex_mem_sret           <= id_ex_sret;
            ex_mem_instr          <= id_ex_instr;
            ex_mem_sfence         <= id_ex_sfence;
            ex_mem_is_lr          <= id_ex_is_lr;
            ex_mem_is_sc          <= id_ex_is_sc;
            ex_mem_is_amo         <= id_ex_is_amo;
            ex_mem_funct5         <= id_ex_funct5;
            ex_mem_ipf            <= id_ex_ipf;
            ex_mem_fencei         <= id_ex_fencei;
            ex_mem_cti            <= id_ex_branch || id_ex_jal || id_ex_jalr;
            ex_mem_taken          <= ex_redirect;
        end
    end

    //M1: dtlb lookup, mul finishes
    wire m1_is_mul = (ex_mem_wb_sel == 2'b11) && !ex_mem_funct3[2];  // mul in M1
    // mul result changes if M1 holds, keep first one
    reg m1_fresh;
    reg [31:0] m1_mul_q;
    always @(posedge clk or posedge rst) begin
        if (rst) m1_fresh <= 0;
        else m1_fresh <= !(mem_hold && !mem_flush);
    end
    always @(posedge clk) if (m1_fresh) m1_mul_q <= mem_mul_result;
    wire [31:0] m1_mul = m1_fresh ? mem_mul_result : m1_mul_q;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            m2_valid          <= 0;
            m2_alu_result     <= 0;
            m2_multdiv_result <= 0;
            m2_rs2_data       <= 0;
            m2_pc_plus4       <= 0;
            m2_rd             <= 0;
            m2_funct3         <= 0;
            m2_wb_sel         <= 0;
            m2_mem_read       <= 0;
            m2_mem_write      <= 0;
            m2_reg_write      <= 0;
            m2_is_csr         <= 0;
            m2_csr_we         <= 0;
            m2_csr_addr       <= 0;
            m2_csr_src        <= 0;
            m2_illegal        <= 0;
            m2_ecall          <= 0;
            m2_ebreak         <= 0;
            m2_mret           <= 0;
            m2_sret           <= 0;
            m2_instr          <= 0;
            m2_sfence         <= 0;
            m2_ipf            <= 0;
            m2_fencei         <= 0;
            m2_cti            <= 0;
            m2_taken          <= 0;
            m2_va             <= 0;
            m2_pa             <= 0;
            m2_fault          <= 0;
            m2_miss           <= 0;
            m2_is_lr          <= 0;
            m2_is_sc          <= 0;
            m2_is_amo         <= 0;
            m2_funct5         <= 0;
        end else if (mem_flush) begin  // bubble
            m2_valid     <= 0;
            m2_reg_write <= 0;
            m2_mem_read  <= 0;
            m2_mem_write <= 0;
            m2_rd        <= 0;
            m2_is_csr    <= 0;
            m2_csr_we    <= 0;
            m2_illegal   <= 0;
            m2_ecall     <= 0;
            m2_ebreak    <= 0;
            m2_mret      <= 0;
            m2_sret      <= 0;
            m2_instr     <= 0;
            m2_sfence    <= 0;
            m2_ipf       <= 0;
            m2_fencei    <= 0;
            m2_cti       <= 0;
            m2_taken     <= 0;
            m2_fault     <= 0;
            m2_miss      <= 0;
            m2_is_lr     <= 0;
            m2_is_sc     <= 0;
            m2_is_amo    <= 0;
        end else if (m2_walk) begin  // replay lookup on m2_va
            m2_pa    <= mmu_pa;
            m2_fault <= mmu_fault;
            m2_miss  <= mmu_stall;
        end else if (mem_hold) begin
            // amo read: hold
        end else begin
            m2_valid          <= ex_mem_valid;
            m2_alu_result     <= ex_mem_alu_result;
            m2_multdiv_result <= m1_is_mul ? m1_mul : ex_mem_multdiv_result;
            m2_rs2_data       <= ex_mem_rs2_data;
            m2_pc_plus4       <= ex_mem_pc_plus4;
            m2_rd             <= ex_mem_rd;
            m2_funct3         <= ex_mem_funct3;
            m2_wb_sel         <= ex_mem_wb_sel;
            m2_mem_read       <= ex_mem_mem_read;
            m2_mem_write      <= ex_mem_mem_write;
            m2_reg_write      <= ex_mem_reg_write;
            m2_is_csr         <= ex_mem_is_csr;
            m2_csr_we         <= ex_mem_csr_we;
            m2_csr_addr       <= ex_mem_csr_addr;
            m2_csr_src        <= ex_mem_csr_src;
            m2_illegal        <= ex_mem_illegal;
            m2_ecall          <= ex_mem_ecall;
            m2_ebreak         <= ex_mem_ebreak;
            m2_mret           <= ex_mem_mret;
            m2_sret           <= ex_mem_sret;
            m2_instr          <= ex_mem_instr;
            m2_sfence         <= ex_mem_sfence;
            m2_ipf            <= ex_mem_ipf;
            m2_fencei         <= ex_mem_fencei;
            m2_cti            <= ex_mem_cti;
            m2_taken          <= ex_mem_taken;
            m2_va             <= ex_mem_va;
            m2_pa             <= mmu_pa;
            m2_fault          <= m1_req && mmu_fault;
            m2_miss           <= m1_req && mmu_stall;
            m2_is_lr          <= ex_mem_is_lr;
            m2_is_sc          <= ex_mem_is_sc;
            m2_is_amo         <= ex_mem_is_amo;
            m2_funct5         <= ex_mem_funct5;
        end
    end

    //M2: memory, trap, csr
    wire [31:0] mem_pc = m2_pc_plus4 - 32'd4;  // pc of instr in M2
    wire [31:0] mem_cause_early;  // cause without pf
    wire mem_pf_win;  // pf is the cause
    trap_unit u_trap (
        .priv(priv_o),
        .valid(m2_valid),
        .mem_write(m2_mem_write),
        .illegal(m2_illegal),
        .ecall(m2_ecall),
        .ebreak(m2_ebreak),
        .mret(m2_mret),
        .sret(m2_sret),
        .is_csr(m2_is_csr),
        .csr_valid(csr_valid),
        .int_pending(csr_int_pending),
        .int_cause(csr_int_cause),
        .instr(m2_instr),
        .pc(mem_pc),
        .trap_vec(csr_trap_vec),
        .mepc(csr_mepc),
        .sepc(csr_sepc),
        .pf(m2_valid && m2_fault),
        .pf_store(m2_mem_write),
        .va(m2_va),
        .take_trap(take_trap),
        .mem_trap(mem_trap),
        .mret_ok(mret_ok),
        .sret_ok(sret_ok),
        .cause(mem_cause),
        .tval(mem_tval),
        .trap_target(trap_target),
        .sfence(m2_sfence),
        .csr_we(m2_csr_we),
        .csr_addr(m2_csr_addr),
        .refetch(refetch),
        .tlb_flush(tlb_flush),
        .ipf(m2_ipf),
        .fencei(m2_fencei),
        .cause_early(mem_cause_early),
        .pf_win(mem_pf_win)
    );
    assign mem_addr  = ptw_busy ? ptw_addr : m2_pa;  // walker owns port
    assign mem_wdata = m2_is_amo ? atom_wdata : m2_rs2_data;
    wire store_en = m2_is_amo ? atom_amo_wr : m2_is_sc ? atom_sc_ok : m2_mem_write;
    assign mem_write  = m2_valid && store_en && !m2_miss && !m2_fault && !ptw_busy;  // no bad store
    assign mem_read   = ptw_busy || (m2_valid && (m2_mem_read || m2_is_amo));
    assign mem_funct3 = ptw_busy ? 3'b010 : m2_funct3;  // walker reads words
    wb_mux u_wb_mux (
        .sel(mem_wb_wb_sel),
        .alu_result(mem_wb_alu_result),
        .mem_rdata(mem_rdata),
        .pc_plus4(mem_wb_pc_plus4),
        .multdiv_result(mem_wb_multdiv_result),
        .wb_data(wb_data)
    );
    wire [31:0] mem_csr_rdata;  // old csr value

    // hpm events
    wire mem_retire = m2_valid && !take_trap && !mem_hold;  // instr in M2 retires
    wire [11:1] hpm_ev = {
        take_trap && !mem_cause[31],  // 11 exceptions
        take_trap,  // 10 traps
        mem_retire && m2_mem_write,  // 9 stores retired
        mem_retire && m2_mem_read,  // 8 loads retired
        1'b0,  // 7 uses hpm_flush
        mem_retire && m2_cti,  // 6 branches/jumps retired
        mem_retire && m2_taken,  // 5 taken redirects, at retire
        m2_walk,  // 4 mmu stall cycles
        ex_hold || mem_hold,  // 3 hold cycles
        div_busy,  // 2 div busy cycles
        stall && !ex_hold && !mem_hold && !mem_flush  // 1 load-use stall cycles
    };
    wire [1:0] hpm_flush = mem_flush ? (if_id_valid + id_ex_valid + ex_mem_valid) :  // kills ID, EX, M1
    ex_redirect ? {1'b0, if_id_valid} : 2'b0;  // kills ID

    // hpm: register events
    reg [11:1] hpm_ev_q;
    reg [1:0] hpm_flush_q;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            hpm_ev_q    <= 0;
            hpm_flush_q <= 0;
        end else begin
            hpm_ev_q    <= hpm_ev;
            hpm_flush_q <= hpm_flush;
        end
    end

    csr u_csr (
        .clk(clk),
        .rst(rst),
        .addr(m2_csr_addr),
        .src(m2_csr_src),
        .dst(mem_csr_rdata),
        .we(m2_csr_we),
        .op(m2_funct3[1:0]),
        .trap(take_trap),  // save epc/cause
        .trap_cause_early(mem_cause_early),
        .trap_pf(mem_pf_win),
        .trap_pf_store(m2_mem_write),
        .retire(mem_retire),  // finishes next edge
        .trap_pc(mem_pc),
        .trap_cause(mem_cause),
        .mret(mret_ok),
        .sret(sret_ok),
        .hpm_ev(hpm_ev_q),
        .hpm_flush(hpm_flush_q),
        .trap_vec_o(csr_trap_vec),  // u_csr uses trap_vec_o, not mtvec_o
        .trap_val(mem_tval),
        .mepc_o(csr_mepc),
        .sepc_o(csr_sepc),
        .valid(csr_valid),
        .timer_irq(timer_irq),
        .ext_irq(ext_irq),
        .mtime(mtime),
        .int_pending(csr_int_pending),
        .priv_o(priv_o),
        .int_cause(csr_int_cause),
        .satp_o(csr_satp),
        .sum_o(csr_sum),
        .mxr_o(csr_mxr)
    );
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mem_wb_alu_result     <= 0;
            mem_wb_multdiv_result <= 0;
            mem_wb_pc_plus4       <= 0;
            mem_wb_rd             <= 0;
            mem_wb_wb_sel         <= 0;
            mem_wb_reg_write      <= 0;
        end else begin
            mem_wb_alu_result     <= m2_is_csr ? mem_csr_rdata : (m2_is_sc || m2_is_amo) ? atom_result : m2_alu_result;
            mem_wb_multdiv_result <= m2_multdiv_result;
            mem_wb_pc_plus4       <= m2_pc_plus4;
            mem_wb_rd             <= m2_rd;
            mem_wb_wb_sel         <= m2_wb_sel;
            mem_wb_reg_write      <= m2_reg_write && !mem_trap && !mem_hold;
        end
    end

endmodule
`default_nettype wire
