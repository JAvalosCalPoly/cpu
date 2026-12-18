module csr (
    input  wire        clk,
    input  wire        rst,
    input  wire [11:0] addr,
    input  wire [31:0] src,
    output reg  [31:0] dst,
    input  wire        we,
    input  wire [ 1:0] op,
    input  wire        trap,              // exception in MEM
    input  wire [31:0] trap_pc,           // to mepc
    input  wire [31:0] trap_cause,        // to mcause
    output wire [31:0] trap_vec_o,
    input  wire [31:0] trap_val,          // to mtval stval
    input  wire        mret,              // mret in MEM
    input  wire        sret,              // sret in MEM
    input  wire [11:1] hpm_ev,            // event
    input  wire [ 1:0] hpm_flush,
    //output wire [31:0] mtvec_o,      // trap target
    output wire [31:0] mepc_o,            // mret target
    output wire [31:0] sepc_o,            // sret target
    output wire        valid,             // is csr addr valid
    input  wire        timer_irq,         // when mtime >= mtimecmp
    input  wire [ 1:0] ext_irq,           // plic: [0] M, [1] S
    output wire        int_pending,       // take that interrupt
    output wire [ 1:0] priv_o,            // priveledge mode
    output wire [31:0] int_cause,         // which interrupt
    output wire [31:0] satp_o,
    output wire        sum_o,
    output wire        mxr_o,
    input  wire [31:0] trap_cause_early,  // cause without pf
    input  wire        trap_pf,           // pf is the cause
    input  wire        trap_pf_store,     // store pf (15)
    input  wire        retire,            // an instr finished this cycle
    input  wire [63:0] mtime              // from the timer, for time/timeh
);

    localparam MSTATUS = 12'h300, MTVEC = 12'h305, MSCRATCH = 12'h340, MEPC = 12'h341, MCAUSE = 12'h342,
    MIE = 12'h304, MIP = 12'h344, MTVAL = 12'h343, MCYCLE = 12'hB00, MINSTRET = 12'hB02, MCYCLEH = 12'hB80,
    MINSTRETH = 12'hB82;
    localparam SATP = 12'h180;

    // user counters (read-only)
    localparam CYCLE = 12'hC00;
    localparam TIME = 12'hC01;
    localparam INSTRET = 12'hC02;
    localparam CYCLEH = 12'hC80;
    localparam TIMEH = 12'hC81;
    localparam INSTRETH = 12'hC82;

    // counter permissions
    localparam MCOUNTEREN = 12'h306;
    localparam SCOUNTEREN = 12'h106;

    // other counters
    localparam MCOUNTINHIBIT = 12'h320;

    // info
    localparam MISA = 12'h301;
    localparam MVENDORID = 12'hF11;
    localparam MARCHID = 12'hF12;
    localparam MIMPID = 12'hF13;
    localparam MHARTID = 12'hF14;
    localparam MENVCFG = 12'h30A;
    localparam MENVCFGH = 12'h31A;

    localparam STIMECMP = 12'h14D;
    localparam STIMECMPH = 12'h15D;

    localparam SSTATUS = 12'h100, STVEC = 12'h105, SSCRATCH = 12'h140, SEPC = 12'h141, SCAUSE = 12'h142,
    STVAL = 12'h143, MEDELEG = 12'h302, MIDELEG = 12'h303, SIE = 12'h104, SIP = 12'h144;

    reg mie_mtie;  // mie bit 7: timer enable
    reg [31:0] mtvec, mscratch, mcause;
    reg [31:2] mepc;  // mepc[1:0] always 0
    reg mstatus_mie, mstatus_mpie;
    reg [1:0] mstatus_mpp;
    reg mstatus_sum, mstatus_mxr;
    reg [ 1:0] priv;
    reg [31:0] mtval;

    reg [63:0] mcycle, minstret;  // cycle/instret read these too
    reg [10:0] mcountinhibit;
    reg [63:0] hpm[3:10];  // mhpmcounter3-10
    reg [4:0] hpm_sel[3:10];  // mhpmevent3-10

    // counteren registers
    reg [10:0] mcounteren;
    reg [10:0] scounteren;
    reg menvcfgh_stce;  // menvcfgh[31] (menvcfg[63])
    reg [63:0] stimecmp;
    wire is_ctr = (addr[11:8] == 4'hC) && (addr[6:5] == 2'b00);  // 0xC00-0xC1F, 0xC80-0xC9F
    wire is_stimecmp = (addr == STIMECMP) || (addr == STIMECMPH);

    reg [31:0] satp;

    wire meip = ext_irq[0];
    wire seip = ext_irq[1];

    // S
    reg mstatus_sie, mstatus_spie, mstatus_spp;
    reg mie_stie, mip_stip, mideleg_sti, mie_meie, mie_seie, mideleg_sei;
    reg [31:0] stvec, sscratch, scause, stval, medeleg;
    reg [31:2] sepc;  // sepc[1:0] always 0

    wire [31:0] wdata = (op == 2'b01) ? src : (op == 2'b10) ? (dst | src) : (dst & ~src);  // W, S, C
    wire csr_ok = (priv >= addr[9:8]);  // mode high enough
    //wire csr_ok = 1'b1; // for testing
    wire ro_write = (addr[11:10] == 2'b11) && we;  // write to read-only
    wire [4:0] idx = addr[4:0];  // counter number
    wire hpm_impl = (idx >= 3) && (idx <= 10);  // built
    wire is_hpmevent = (addr[11:5] == 7'b0011001) && (idx >= 3);  // 0x323-0x33F
    wire is_mhpm_lo = (addr[11:5] == 7'b1011000) && (idx >= 3);  // 0xB03-0xB1F
    wire is_mhpm_hi = (addr[11:5] == 7'b1011100) && (idx >= 3);  // 0xB83-0xB9F
    wire is_hpm_lo = (addr[11:5] == 7'b1100000) && (idx >= 3);  // 0xC03-0xC1F
    wire is_hpm_hi = (addr[11:5] == 7'b1100100) && (idx >= 3);  // 0xC83-0xC9F
    wire csr_exists = (addr == MSTATUS) || (addr == MTVEC) || (addr == MSCRATCH) ||
    (addr == MEPC) || (addr == MCAUSE) || (addr == MIE) || (addr == MIP) ||
    (addr == MCYCLE) || (addr == MCYCLEH) || (addr == MINSTRET) ||
    (addr == MINSTRETH) || (addr == CYCLE) || (addr == CYCLEH) ||
    (addr == INSTRET) || (addr == INSTRETH) || (addr == TIME) ||
    (addr == TIMEH) ||
    (addr == SSTATUS) || (addr == STVEC) || (addr == SSCRATCH) || (addr == SEPC)
    || (addr == SCAUSE) || (addr == STVAL) || (addr == MEDELEG) ||
        (addr == MIDELEG) || (addr == SIE) || (addr == SIP) || (addr == MTVAL) || (addr == SATP) ||
        (addr == MCOUNTEREN) || (addr == SCOUNTEREN) || (addr == MISA) || (addr == MVENDORID) ||
        (addr == MARCHID) || (addr == MIMPID) || (addr == MHARTID) || (addr == MENVCFG) || (addr == MENVCFGH) ||
        (addr == STIMECMP) || (addr == STIMECMPH) || (addr == MCOUNTINHIBIT) ||
        is_hpmevent || is_mhpm_lo || is_mhpm_hi || is_hpmevent || is_mhpm_lo || is_mhpm_hi || is_hpm_lo ||
        is_hpm_hi;

    wire [31:0] ev_bus = {20'b0, hpm_ev, 1'b0};
    // S-mode access to stimecmp/h requires menvcfgh.STCE and mcounteren.TM
    wire stimecmp_ok = (priv == 2'b11) || (menvcfgh_stce && mcounteren[1]);
    // Sstc timer pending when STCE=1, otherwise fallback to mip.STIP
    wire s_timer_pending = menvcfgh_stce ? (mtime >= stimecmp) : mip_stip;

    wire m_on = (priv != 2'b11) || mstatus_mie;
    wire s_on = (priv == 2'b00) || (priv == 2'b01 && mstatus_sie);
    //wire mti = timer_irq && mie_mtie;
    //wire sti = s_timer_pending && mie_stie && mideleg_sti;
    wire m_mei = meip && mie_meie;  // machine external to M
    wire m_mti = timer_irq && mie_mtie;  // machine timerr to M
    wire m_sei = seip && mie_seie && !mideleg_sei;  // S external not delegated to m
    wire m_sti = s_timer_pending && mie_stie && !mideleg_sti;  // S timer not delegated to m
    wire s_sei = seip && mie_seie && mideleg_sei;  // s external delegated to s
    wire s_sti = s_timer_pending && mie_stie && mideleg_sti;  // s timer to s
    wire take_m = (m_mei || m_mti || m_sei || m_sti) && m_on;
    wire take_s = (s_sei || s_sti) && s_on && !take_m;  // m wins if both pending
    // pf only picks between two early answers
    wire deleg_e = trap_cause_early[31] ? take_s : (priv != 2'b11) && medeleg[trap_cause_early[4:0]];
    wire deleg_pf = (priv != 2'b11) && (trap_pf_store ? medeleg[15] : medeleg[13]);
    wire to_s = trap_pf ? deleg_pf : deleg_e;

    // assign mtvec_o = {mtvec[31:2], 2'b00};  // direct mode
    assign mepc_o = {mepc, 2'b00};
    assign sepc_o = {sepc, 2'b00};
    assign int_pending = take_m || take_s;
    assign int_cause = take_m ? (m_mei ? 32'h8000_000B : m_mti ? 32'h8000_0007 :
                                 m_sei ? 32'h8000_0009 : 32'h8000_0005) :
                       take_s ? (s_sei ? 32'h8000_0009 : 32'h8000_0005) : 32'b0;

    wire [31:0] men = {21'b0, mcounteren};  // bits 11-31 = 0
    wire [31:0] sen = {21'b0, scounteren};
    wire ctr_ok = (priv == 2'b00) ? (men[addr[4:0]] && sen[addr[4:0]]) :
        (priv == 2'b01) ? men[addr[4:0]] : 1'b1;

    assign valid = csr_exists && csr_ok && !ro_write && (!is_ctr || ctr_ok) && (!is_stimecmp || stimecmp_ok);
    assign priv_o = priv;
    assign trap_vec_o = to_s ? {stvec[31:2], 2'b00} : {mtvec[31:2], 2'b00};
    assign satp_o = satp;
    assign sum_o = mstatus_sum;
    assign mxr_o = mstatus_mxr;
    wire [31:0] mstatus_val = {
        12'b0,
        mstatus_mxr,
        mstatus_sum,
        5'b0,
        mstatus_mpp,
        2'b0,
        mstatus_spp,
        mstatus_mpie,
        1'b0,
        mstatus_spie,
        1'b0,
        mstatus_mie,
        1'b0,
        mstatus_sie,
        1'b0
    };

    function [1:0] ev_inc(input [4:0] sel);
        ev_inc = (sel == 5'd7) ? hpm_flush : {1'b0, ev_bus[sel]};
    endfunction

    always @(*) begin
        case (addr)
            MSTATUS: dst = mstatus_val;
            MTVEC: dst = mtvec;
            MSCRATCH: dst = mscratch;
            MEPC: dst = {mepc, 2'b0};
            MCAUSE: dst = mcause;
            MIE:
            dst = {
                20'b0, mie_meie, 1'b0, mie_seie, 1'b0, mie_mtie, 1'b0, mie_stie, 5'b0
            };  // MEIE 11, SEIE 9, MTIE 7, STIE 5
            MIP:
            dst = {
                20'b0, meip, 1'b0, seip, 1'b0, timer_irq, 1'b0, s_timer_pending, 5'b0
            };  // MEIP 11, SEIP 9, MTIP bit 7, STIP 5
            MCYCLE, CYCLE: dst = mcycle[31:0];
            MCYCLEH, CYCLEH: dst = mcycle[63:32];
            MINSTRET, INSTRET: dst = minstret[31:0];
            MINSTRETH, INSTRETH: dst = minstret[63:32];
            TIME: dst = mtime[31:0];
            TIMEH: dst = mtime[63:32];
            SSTATUS: dst = mstatus_val & 32'h000C_0122;
            STVEC: dst = stvec;
            SSCRATCH: dst = sscratch;
            SEPC: dst = {sepc, 2'b0};
            SCAUSE: dst = scause;
            STVAL: dst = stval;
            MTVAL: dst = mtval;
            MEDELEG: dst = medeleg;
            MIDELEG: dst = {22'b0, mideleg_sei, 3'b0, mideleg_sti, 5'b0};  // SEI 9, MIDELEG STI at bit 5
            SIE:
            dst = {22'b0, mie_seie & mideleg_sei, 3'b0, mie_stie & mideleg_sti, 5'b0};  // SIE STI at bit 5
            SIP:
            dst = {22'b0, seip & mideleg_sei, 3'b0, s_timer_pending & mideleg_sti, 5'b0};  // SIP STI at bit 5
            SATP: dst = satp;
            MCOUNTEREN: dst = {21'b0, mcounteren};
            SCOUNTEREN: dst = {21'b0, scounteren};  // mcounteren and scounteren 0exted
            MENVCFG: dst = 32'b0;
            MENVCFGH: dst = {menvcfgh_stce, 31'b0};
            STIMECMP: dst = stimecmp[31:0];
            STIMECMPH: dst = stimecmp[63:32];
            MISA: dst = 32'h4014_1103;
            MVENDORID, MARCHID, MIMPID, MHARTID: dst = 32'b0;  // non-commercial, 1 hart
            MCOUNTINHIBIT: dst = {21'b0, mcountinhibit};
            default:
            dst = !hpm_impl ? 32'b0 :  // 11-31 read 0
            is_hpmevent ? {27'b0, hpm_sel[idx]} :
                    (is_mhpm_lo || is_hpm_lo)  ? hpm[idx][31:0] :
                    (is_mhpm_hi || is_hpm_hi)  ? hpm[idx][63:32] : 32'b0;
        endcase
    end
    integer i;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mcycle   <= 64'b0;
            minstret <= 64'b0;
            for (i = 3; i <= 10; i = i + 1) begin
                hpm[i]     <= 64'b0;
                hpm_sel[i] <= 5'b0;
            end
        end else begin
            if (we && !trap && (addr == MCYCLE)) mcycle[31:0] <= wdata;
            else if (we && !trap && (addr == MCYCLEH)) mcycle[63:32] <= wdata;
            else if (!mcountinhibit[0]) mcycle <= mcycle + 64'd1;

            if (we && !trap && (addr == MINSTRET)) minstret[31:0] <= wdata;
            else if (we && !trap && (addr == MINSTRETH)) minstret[63:32] <= wdata;
            else if (retire && !mcountinhibit[2]) minstret <= minstret + 64'd1;
            for (i = 3; i <= 10; i = i + 1) begin
                if (we && !trap && is_mhpm_lo && idx == i) hpm[i][31:0] <= wdata;
                else if (we && !trap && is_mhpm_hi && idx == i) hpm[i][63:32] <= wdata;
                else if (!mcountinhibit[i]) hpm[i] <= hpm[i] + ev_inc(hpm_sel[i]);
                if (we && !trap && is_hpmevent && idx == i) hpm_sel[i] <= wdata[4:0];
            end
        end
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mtvec <= 32'b0;
            mscratch <= 32'b0;
            mepc <= 30'b0;
            mcause <= 32'b0;
            mstatus_mie <= 1'b0;
            mstatus_mpie <= 1'b0;
            mie_mtie <= 1'b0;
            mstatus_mpp <= 2'b00;
            priv <= 2'b11;
            mstatus_sie <= 1'b0;
            mstatus_spie <= 1'b0;
            mstatus_spp <= 1'b0;
            stvec <= 32'b0;
            sscratch <= 32'b0;
            sepc <= 30'b0;
            scause <= 32'b0;
            stval <= 32'b0;
            medeleg <= 32'b0;
            mideleg_sti <= 1'b0;
            mie_stie <= 1'b0;
            mip_stip <= 1'b0;
            mie_meie    <= 1'b0;
            mie_seie    <= 1'b0;
            mideleg_sei <= 1'b0;
            mtval <= 32'b0;
            satp <= 32'b0;
            mstatus_sum <= 1'b0;
            mstatus_mxr <= 1'b0;
            mcountinhibit <= 11'b0;
            mcounteren <= 11'b0;
            scounteren <= 11'b0;
            menvcfgh_stce <= 1'b0;
            stimecmp <= 64'hFFFF_FFFF_FFFF_FFFF;
        end else if (trap && to_s) begin
            sepc <= trap_pc[31:2];
            scause <= trap_cause;
            mstatus_spie <= mstatus_sie;
            mstatus_sie <= 1'b0;  // disable interrupts on trap
            mstatus_spp <= priv[0];
            priv <= 2'b01;
            stval <= trap_val;
        end else if (trap) begin
            mepc <= trap_pc[31:2];
            mcause <= trap_cause;
            mstatus_mpie <= mstatus_mie;
            mstatus_mie <= 1'b0;  // disable interrupts on trap
            mstatus_mpp <= priv;
            priv <= 2'b11;
            mtval <= trap_val;
        end else if (mret) begin
            mstatus_mie <= mstatus_mpie;  // restore mie from mpie
            mstatus_mpie <= 1'b1;  // set mpie to 1 on mret
            priv <= mstatus_mpp;
            mstatus_mpp <= 2'b00;
        end else if (sret) begin
            mstatus_sie <= mstatus_spie;  // restore sie from spie
            mstatus_spie <= 1'b1;  // set spie to 1
            priv <= {1'b0, mstatus_spp};
            mstatus_spp <= 1'b0;
        end else if (we) begin
            case (addr)
                MSTATUS: begin
                    {mstatus_mxr, mstatus_sum} <= {wdata[19], wdata[18]};
                    {mstatus_mpie, mstatus_mie} <= {wdata[7], wdata[3]};
                    {mstatus_spp, mstatus_spie, mstatus_sie} <= {wdata[8], wdata[5], wdata[1]};
                    mstatus_mpp <= (wdata[12:11] == 2'b10) ? 2'b00 : wdata[12:11];  // 10 reserved
                end
                MTVEC: mtvec <= wdata;
                MSCRATCH: mscratch <= wdata;
                MEPC: mepc <= wdata[31:2];
                MCAUSE: mcause <= wdata;
                MIE: {mie_meie, mie_seie, mie_mtie, mie_stie} <= {wdata[11], wdata[9], wdata[7], wdata[5]};
                MIP: if (!menvcfgh_stce) mip_stip <= wdata[5];
                MIDELEG: {mideleg_sei, mideleg_sti} <= {wdata[9], wdata[5]};
                SSTATUS: begin
                    {mstatus_mxr, mstatus_sum} <= {wdata[19], wdata[18]};
                    {mstatus_spp, mstatus_spie, mstatus_sie} <= {
                        wdata[8], wdata[5], wdata[1]
                    };  // S bits only
                end
                STVEC: stvec <= wdata;
                SSCRATCH: sscratch <= wdata;
                SEPC: sepc <= wdata[31:2];
                SCAUSE: scause <= wdata;
                STVAL: stval <= wdata;
                MTVAL: mtval <= wdata;
                SIE: begin
                    if (mideleg_sei) mie_seie <= wdata[9];  // only if delegated
                    if (mideleg_sti) mie_stie <= wdata[5];
                end
                SIP: ;
                MEDELEG: medeleg <= wdata & ~32'h0000_0800;  // ecall from M can't delegate
                SATP: satp <= {wdata[31], 9'b0, wdata[21:0]};  // MODE, no ASID, PPN
                MCOUNTEREN: mcounteren <= wdata[10:0];
                SCOUNTEREN: scounteren <= wdata[10:0];
                MCOUNTINHIBIT: mcountinhibit <= {wdata[10:2], 1'b0, wdata[0]};  // bit 1 stays 0
                MENVCFG: ;  // all bits read-only 0
                MENVCFGH: menvcfgh_stce <= wdata[31];
                STIMECMP: stimecmp[31:0] <= wdata;
                STIMECMPH: stimecmp[63:32] <= wdata;
                MISA: ;
                default: ;
            endcase
        end
    end

endmodule
