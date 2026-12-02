`timescale 1ns / 1ps
// decoder/control unit
module decoder (
    input  wire [31:0] instr,
    output reg         reg_write,  // write rd
    output reg  [ 2:0] imm_sel,    // 000 I, 001 S, 010 B, 011 U, 100 J
    output reg  [ 1:0] alu_a_sel,  // 00 rs1, 01 PC, 10 zero
    output reg         alu_b_sel,  // 0 rs2, 1 imm
    output reg  [ 5:0] alu_op,     // {unit sub} encoding
    output reg         mem_read,   // load
    output reg         mem_write,  // store
    output reg  [ 1:0] wb_sel,     // 00 ALU, 01 memory, 10 PC+4, 11 multiplier/divider
    output reg         branch,     // branch
    output reg         jal,        // jump to PC + imm
    output reg         jalr,       // jump to rs1 + imm
    output wire        is_csr,
    output wire        is_ecall,
    output wire        is_ebreak,
    output wire        is_mret,
    output wire        is_sret,
    output reg         illegal,
    output wire        is_sfence,
    output wire        is_lr,
    output wire        is_sc,
    output wire        is_amo,
    output wire [ 4:0] funct5,
    output wire        is_fencei
);

    // opcodes (instr[6:0])
    localparam OP         = 7'b0110011;
    localparam OP_IMM     = 7'b0010011;
    localparam LOAD       = 7'b0000011;
    localparam STORE      = 7'b0100011;
    localparam BRANCH     = 7'b1100011;
    localparam LUI        = 7'b0110111;
    localparam AUIPC      = 7'b0010111;
    localparam JAL        = 7'b1101111;
    localparam JALR       = 7'b1100111;
    localparam MISC_MEM   = 7'b0001111;
    localparam SYSTEM     = 7'b1110011;
    localparam AMO        = 7'b0101111;

    // imm_sel
    localparam IMM_I      = 3'b000, IMM_S = 3'b001, IMM_B = 3'b010, IMM_U = 3'b011, IMM_J = 3'b100;

    // alu_a_sel
    localparam A_RS1      = 2'b00, A_PC = 2'b01, A_ZERO = 2'b10;

    // alu_b_sel
    localparam B_RS2      = 1'b0, B_IMM = 1'b1;

    // wb_sel
    localparam WB_ALU     = 2'b00, WB_MEM = 2'b01, WB_PC4 = 2'b10, WB_MUL = 2'b11;

    // alu_op (is {unit , sub})
    localparam ALU_ADD    = 6'b000_000;
    localparam ALU_SUB    = 6'b000_001;
    localparam ALU_SH1ADD = 6'b000_010;
    localparam ALU_SH2ADD = 6'b000_100;
    localparam ALU_SH3ADD = 6'b000_110;

    localparam ALU_XOR    = 6'b001_000;
    localparam ALU_OR     = 6'b001_010;
    localparam ALU_AND    = 6'b001_011;
    localparam ALU_XNOR   = 6'b001_100;
    localparam ALU_ORN    = 6'b001_110;
    localparam ALU_ANDN   = 6'b001_111;

    localparam ALU_BINV   = 6'b010_000;
    localparam ALU_BSET   = 6'b010_010;
    localparam ALU_BCLR   = 6'b010_111;

    localparam ALU_CZEQZ  = 6'b011_011;
    localparam ALU_CZNEZ  = 6'b011_111;

    localparam ALU_SLL    = 6'b100_000;
    localparam ALU_SRL    = 6'b100_001;
    localparam ALU_SRA    = 6'b100_011;
    localparam ALU_ROL    = 6'b100_100;
    localparam ALU_ROR    = 6'b100_101;
    localparam ALU_BEXT   = 6'b100_110;

    localparam ALU_SLT    = 6'b101_000;
    localparam ALU_SLTU   = 6'b101_001;
    localparam ALU_MIN    = 6'b101_010;
    localparam ALU_MINU   = 6'b101_011;
    localparam ALU_MAX    = 6'b101_110;
    localparam ALU_MAXU   = 6'b101_111;

    localparam ALU_CLZ    = 6'b110_000;
    localparam ALU_CTZ    = 6'b110_001;
    localparam ALU_CPOP   = 6'b110_010;

    localparam ALU_SEXTB  = 6'b111_000;
    localparam ALU_SEXTH  = 6'b111_001;
    localparam ALU_ZEXTH  = 6'b111_010;
    localparam ALU_ORCB   = 6'b111_011;
    localparam ALU_REV8   = 6'b111_100;

    // extraction from instruction
    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    assign funct5 = instr[31:27];
    wire [6:0] funct7 = instr[31:25];
    //wire       funct7_5 = instr[30];
    wire       is_wfi;

    // for csr
    assign is_csr = (opcode == SYSTEM) && (funct3[1:0] != 2'b00);
    assign is_sfence = (opcode == SYSTEM) && (funct3 == 3'b000) && (funct7 == 7'b0001001) && (instr[11:7] == 5'd0);
    // for ecall, ebreak, mret
    assign is_ecall = (opcode == SYSTEM) && (funct3 == 3'b000) && (instr[31:20] == 12'h000);
    assign is_ebreak = (opcode == SYSTEM) && (funct3 == 3'b000) && (instr[31:20] == 12'h001);
    assign is_mret = (opcode == SYSTEM) && (funct3 == 3'b000) && (instr[31:20] == 12'h302);
    assign is_sret = (opcode == SYSTEM) && (funct3 == 3'b000) && (instr[31:20] == 12'h102);
    assign is_wfi = (opcode == SYSTEM) && (funct3 == 3'b000) && (instr[31:20] == 12'h105);
    assign is_lr = (opcode == AMO) && (funct3 == 3'b010) && (funct5 == 5'b00010) && instr[24:20] == 5'd0;
    assign is_sc = (opcode == AMO) && (funct3 == 3'b010) && (funct5 == 5'b00011);
    assign is_amo = (opcode == AMO) && (funct3 == 3'b010) && ((funct5[1:0] == 2'b00) || (funct5 == 5'b00001));
    assign is_fencei = (opcode == MISC_MEM) && (funct3 == 3'b001);

    always @(*) begin
        reg_write = 1'b0;
        imm_sel = 3'b000;
        alu_a_sel = 2'b00;
        alu_b_sel = 1'b0;
        alu_op = ALU_ADD;
        mem_read = 1'b0;
        mem_write = 1'b0;
        wb_sel = 2'b00;
        branch = 1'b0;
        jal = 1'b0;
        jalr = 1'b0;
        illegal = 1'b0;
        case (opcode)
            // R-type
            OP: begin
                reg_write = 1'b1;
                alu_a_sel = A_RS1;
                alu_b_sel = B_RS2;
                case (funct7)
                    7'b0000000:
                    case (funct3)
                        3'b000: alu_op = ALU_ADD;
                        3'b001: alu_op = ALU_SLL;
                        3'b010: alu_op = ALU_SLT;
                        3'b011: alu_op = ALU_SLTU;
                        3'b100: alu_op = ALU_XOR;
                        3'b101: alu_op = ALU_SRL;
                        3'b110: alu_op = ALU_OR;
                        3'b111: alu_op = ALU_AND;
                    endcase

                    7'b0100000:
                    case (funct3)
                        3'b000:  alu_op = ALU_SUB;
                        3'b100:  alu_op = ALU_XNOR;
                        3'b101:  alu_op = ALU_SRA;
                        3'b110:  alu_op = ALU_ORN;
                        3'b111:  alu_op = ALU_ANDN;
                        default: illegal = 1'b1;
                    endcase
                    7'b0000001: wb_sel = WB_MUL;
                    7'b0000100: begin  //zext
                        if (funct3 == 3'b100 && instr[24:20] == 5'b00000) alu_op = ALU_ZEXTH;
                        else illegal = 1'b1;
                    end
                    7'b0000101:
                    case (funct3)
                        3'b100:  alu_op = ALU_MIN;
                        3'b101:  alu_op = ALU_MINU;
                        3'b110:  alu_op = ALU_MAX;
                        3'b111:  alu_op = ALU_MAXU;
                        default: illegal = 1'b1;
                    endcase

                    7'b0000111:
                    case (funct3)
                        3'b101:  alu_op = ALU_CZEQZ;
                        3'b111:  alu_op = ALU_CZNEZ;
                        default: illegal = 1'b1;
                    endcase

                    7'b0010000:
                    case (funct3)
                        3'b010:  alu_op = ALU_SH1ADD;
                        3'b100:  alu_op = ALU_SH2ADD;
                        3'b110:  alu_op = ALU_SH3ADD;
                        default: illegal = 1'b1;
                    endcase

                    7'b0010100: begin
                        if (funct3 == 3'b001) alu_op = ALU_BSET;
                        else illegal = 1'b1;
                    end

                    7'b0100100:
                    case (funct3)
                        3'b001:  alu_op = ALU_BCLR;
                        3'b101:  alu_op = ALU_BEXT;
                        default: illegal = 1'b1;
                    endcase

                    7'b0110000:
                    case (funct3)
                        3'b001:  alu_op = ALU_ROL;
                        3'b101:  alu_op = ALU_ROR;
                        default: illegal = 1'b1;
                    endcase

                    7'b0110100: begin
                        if (funct3 == 3'b001) alu_op = ALU_BINV;
                        else illegal = 1'b1;
                    end
                    default: illegal = 1'b1;
                endcase
            end
            // I-type
            OP_IMM: begin
                reg_write = 1'b1;
                imm_sel   = IMM_I;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                case (funct3)
                    3'b000: alu_op = ALU_ADD;
                    3'b010: alu_op = ALU_SLT;
                    3'b011: alu_op = ALU_SLTU;
                    3'b100: alu_op = ALU_XOR;
                    3'b110: alu_op = ALU_OR;
                    3'b111: alu_op = ALU_AND;
                    3'b001:
                    case (funct7)
                        7'b0000000: alu_op = ALU_SLL;
                        7'b0010100: alu_op = ALU_BSET;
                        7'b0100100: alu_op = ALU_BCLR;
                        7'b0110100: alu_op = ALU_BINV;
                        7'b0110000:
                        case (instr[24:20])
                            5'b00000: alu_op = ALU_CLZ;
                            5'b00001: alu_op = ALU_CTZ;
                            5'b00010: alu_op = ALU_CPOP;
                            5'b00100: alu_op = ALU_SEXTB;
                            5'b00101: alu_op = ALU_SEXTH;
                            default:  illegal = 1'b1;
                        endcase
                        default: illegal = 1'b1;
                    endcase
                    3'b101:
                    case (funct7)
                        7'b0000000: alu_op = ALU_SRL;
                        7'b0100000: alu_op = ALU_SRA;
                        7'b0100100: alu_op = ALU_BEXT;
                        7'b0110000: alu_op = ALU_ROR;
                        7'b0010100: begin
                            if (instr[24:20] == 5'b00111) alu_op = ALU_ORCB;
                            else illegal = 1'b1;
                        end
                        7'b0110100: begin
                            if (instr[24:20] == 5'b11000) alu_op = ALU_REV8;
                            else illegal = 1'b1;
                        end
                        default: illegal = 1'b1;
                    endcase
                endcase
            end
            // load
            LOAD: begin
                reg_write = 1'b1;
                imm_sel = IMM_I;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                alu_op = ALU_ADD;
                mem_read = 1'b1;
                wb_sel = WB_MEM;
                if (funct3 == 3'b011 || funct3 == 3'b110 || funct3 == 3'b111) illegal = 1'b1;  // bad funct3
            end
            // store
            STORE: begin
                imm_sel = IMM_S;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                alu_op = ALU_ADD;
                mem_write = 1'b1;
                if (funct3 >= 3'b011) illegal = 1'b1;  // bad funct3
            end
            // branch
            BRANCH: begin
                imm_sel = IMM_B;
                branch  = 1'b1;
                if (funct3 == 3'b010 || funct3 == 3'b011) illegal = 1'b1;  // bad funct3
            end
            // lui
            LUI: begin
                reg_write = 1'b1;
                imm_sel = IMM_U;
                alu_a_sel = A_ZERO;
                alu_b_sel = B_IMM;
                alu_op = ALU_ADD;
            end
            // auipc
            AUIPC: begin
                reg_write = 1'b1;
                imm_sel = IMM_U;
                alu_a_sel = A_PC;
                alu_b_sel = B_IMM;
                alu_op = ALU_ADD;
            end
            // jal
            JAL: begin
                reg_write = 1'b1;
                imm_sel = IMM_J;
                wb_sel = WB_PC4;
                jal = 1'b1;
            end
            // jalr
            JALR: begin
                reg_write = 1'b1;
                imm_sel = IMM_I;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                alu_op = ALU_ADD;
                wb_sel = WB_PC4;
                jalr = 1'b1;
                if (funct3 != 3'b000) illegal = 1'b1;  // bad funct3
            end
            // MISC-MEM (fence) and SYSTEM:
            MISC_MEM: begin
                if (funct3 != 3'b000 && funct3 != 3'b001) illegal = 1'b1;
            end
            SYSTEM: begin
                reg_write = is_csr;
                imm_sel   = IMM_I;
                if ((funct3 == 3'b100 || funct3 == 3'b000) &&
                    !is_ecall && !is_ebreak && !is_mret && !is_sret && !is_wfi && !is_sfence) begin
                    illegal = 1'b1;  // bad funct3
                end
            end
            AMO: begin
                if (is_lr) begin
                    reg_write = 1'b1;
                    mem_read = 1'b1;
                    mem_write = 1'b0;
                    wb_sel = WB_MEM;
                end else if (is_sc || is_amo) begin
                    reg_write = 1'b1;
                    mem_read = 1'b0;
                    mem_write = 1'b1;
                    wb_sel = WB_ALU;
                end else illegal = 1'b1;  // bad funct3/funct5
            end
            default: begin
                illegal = 1'b1;
            end
        endcase
    end
endmodule
