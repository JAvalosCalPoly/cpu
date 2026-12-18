`default_nettype none
`timescale 1ns / 1ps
// platform-level interrupt controller
module plic #(
    parameter NSRC = 2,
    parameter NCTX = 2
) (
    input  wire            clk,
    input  wire            rst,
    // bus, same as timer/uart
    input  wire [    31:0] addr,
    input  wire [    31:0] wdata,
    input  wire            we,
    output reg  [    31:0] rdata,
    // claim side effect, only on retired loads
    input  wire            load_commit,
    input  wire [    31:0] commit_addr,
    // devices
    input  wire [  NSRC:1] src,
    // to core
    output wire [NCTX-1:0] eip
);

    // offsets
    localparam PRIO = 24'h000000, PEND = 24'h001000, ENAB = 24'h002000, CTXB = 24'h200000;
    localparam IDW  = $clog2(NSRC + 1);

    wire [23:0] off = addr[23:0];

    // state
    reg  [ 2:0] prio             [1:NSRC];
    reg [NSRC:1] ip, busy;
    reg     [  NSRC:1] en                 [0:NCTX-1];
    reg     [     2:0] thresh             [0:NCTX-1];

    reg     [ IDW-1:0] best_id            [0:NCTX-1];
    reg     [     2:0] best_prio          [0:NCTX-1];
    reg     [NCTX-1:0] eip_r;

    integer            i;  // gateway loop
    integer pi, pc;  // config loops
    integer ci, si;  // comb loops (complete)
    integer bc, bs;  // comb loops (best/eip)
    integer ri, rc;  // read loops

    // decode helpers (wires)
    wire [NCTX-1:0] is_en, is_th, is_cc;  // enable / threshold / claim of ctx
    wire [  NSRC:1] is_pr;  // priority of src
    wire            is_pend = (off == PEND);
    wire [    23:0] coff = commit_addr[23:0];
    wire            c_plic = (commit_addr[31:24] == 8'h0C);
    wire [NCTX-1:0] is_cc_c;

    genvar g;
    generate
        for (g = 0; g < NCTX; g = g + 1) begin : ctx_dec
            assign is_en[g]   = (off == ENAB + g * 24'h80);
            assign is_th[g]   = (off == CTXB + g * 24'h1000);
            assign is_cc[g]   = (off == CTXB + g * 24'h1000 + 24'h4);
            assign is_cc_c[g] = c_plic && (coff == CTXB + g * 24'h1000 + 24'h4);
        end
        for (g = 1; g <= NSRC; g = g + 1) begin : src_dec
            assign is_pr[g] = (off == g * 4);
        end
    endgenerate

    assign eip = eip_r;

    // complete: id written to ctx claim reg, src enabled there
    reg [NSRC:1] complete_hit;
    always @(*) begin
        complete_hit = {NSRC{1'b0}};
        for (ci = 0; ci < NCTX; ci = ci + 1) begin
            for (si = 1; si <= NSRC; si = si + 1) begin
                if (we && is_cc[ci] && wdata == si && en[ci][si]) complete_hit[si] = 1'b1;
            end
        end
    end

    // best/eip
    reg [IDW-1:0] bid;  // running best id
    reg [2:0] bp;  // running best prio
    always @(*) begin
        for (bc = 0; bc < NCTX; bc = bc + 1) begin
            bid = {IDW{1'b0}};
            bp  = 3'b0;
            for (bs = 1; bs <= NSRC; bs = bs + 1) begin
                if (ip[bs] && en[bc][bs] && (prio[bs] > bp)) begin
                    bid = bs[IDW-1:0];
                    bp  = prio[bs];
                end
            end
            best_id[bc]   = bid;
            best_prio[bc] = bp;
            eip_r[bc]     = (bp > thresh[bc]);
        end
    end

    // claim: retired load to ctx claim reg
    integer cc;
    reg [NSRC:1] claim_hit;
    always @(*) begin
        claim_hit = {NSRC{1'b0}};
        for (cc = 0; cc < NCTX; cc = cc + 1) begin
            if (load_commit && is_cc_c[cc] && (best_id[cc] != 0)) begin
                claim_hit[best_id[cc]] = 1'b1;
            end
        end
    end

    // gateway
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ip   <= {NSRC{1'b0}};
            busy <= {NSRC{1'b0}};
        end else begin
            for (i = 1; i <= NSRC; i = i + 1) begin
                if (complete_hit[i]) busy[i] <= 1'b0;  // complete
                if (claim_hit[i]) begin  // claim
                    ip[i]   <= 1'b0;
                    busy[i] <= 1'b1;
                end
                if (src[i] && !ip[i] && !busy[i]) ip[i] <= 1'b1;  // new request
            end
        end
    end

    // config
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (pi = 1; pi <= NSRC; pi = pi + 1) begin
                prio[pi] <= 3'b0;
            end
            for (pc = 0; pc < NCTX; pc = pc + 1) begin
                en[pc]     <= {NSRC{1'b0}};
                thresh[pc] <= 3'b0;
            end
        end else if (we) begin
            for (pi = 1; pi <= NSRC; pi = pi + 1) begin
                if (is_pr[pi]) prio[pi] <= wdata[2:0];
            end
            for (pc = 0; pc < NCTX; pc = pc + 1) begin
                if (is_en[pc]) en[pc] <= wdata[NSRC:1];
                if (is_th[pc]) thresh[pc] <= wdata[2:0];
            end
        end
    end

    // read
    always @(posedge clk) begin
        rdata <= 32'b0;
        for (ri = 1; ri <= NSRC; ri = ri + 1) begin
            if (is_pr[ri]) rdata <= {29'b0, prio[ri]};
        end
        if (is_pend) begin
            rdata <= {{(31 - NSRC) {1'b0}}, ip, 1'b0};
        end
        for (rc = 0; rc < NCTX; rc = rc + 1) begin
            if (is_en[rc]) rdata <= {{(31 - NSRC) {1'b0}}, en[rc], 1'b0};
            if (is_th[rc]) rdata <= {29'b0, thresh[rc]};
            if (is_cc[rc]) rdata <= {{(32 - IDW) {1'b0}}, best_id[rc]};
        end
    end

endmodule
`default_nettype wire
