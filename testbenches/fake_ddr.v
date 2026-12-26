`timescale 1ns / 1ps

module fake_ddr #(
    parameter WORDS   = 4096,
    parameter MAX_DLY = 8
) (
    input wire clk,
    input wire rst,
    // AW
    input wire awvalid,
    input wire [31:0] awaddr,
    output reg awready,
    // W
    input wire wvalid,
    input wire [31:0] wdata,
    input wire [3:0] wstrb,
    output reg wready,
    // B
    input wire bready,
    output reg bvalid,
    output wire [1:0] bresp,
    // AR
    input wire arvalid,
    input wire [31:0] araddr,
    output reg arready,
    // R
    input wire rready,
    output reg rvalid,
    output reg [31:0] rdata,
    output wire [1:0] rresp
);

    assign bresp = 2'b00;
    assign rresp = 2'b00;

    reg [31:0] mem[0:WORDS-1];
    localparam IW = $clog2(WORDS);

    reg [31:0] rd_addr;
    reg [31:0] wr_addr;

    wire [IW-1:0] rd_idx = rd_addr[IW+1:2];
    wire [IW-1:0] wr_idx = wr_addr[IW+1:2];

    integer seed;
    initial if (!$value$plusargs("seed=%d", seed)) seed = 1;

    localparam [1:0] R_IDLE = 2'd0, R_AR = 2'd1, R_LAT = 2'd2, R_RESP = 2'd3;

    reg [1:0] r_state;
    reg [7:0] r_cnt;

    wire ar_hs = arvalid && arready;

    always @(posedge clk) begin
        if (rst) begin
            r_state <= R_IDLE;
            r_cnt   <= 8'd0;
            rd_addr <= 32'd0;
            arready <= 1'b0;
            rvalid  <= 1'b0;
            rdata   <= 32'd0;
        end else begin
            case (r_state)
                R_IDLE: begin
                    if (arvalid) begin
                        r_cnt   <= $urandom(seed) % (MAX_DLY + 1);
                        r_state <= R_AR;
                    end
                end

                R_AR: begin
                    if (ar_hs) begin
                        rd_addr <= araddr;
                        arready <= 1'b0;
                        r_cnt   <= $urandom(seed) % (MAX_DLY + 1);
                        r_state <= R_LAT;
                    end else if (r_cnt == 8'd0) begin
                        arready <= 1'b1;
                    end else begin
                        r_cnt <= r_cnt - 8'd1;
                    end
                end

                R_LAT: begin
                    if (r_cnt == 8'd0) begin
                        rdata   <= mem[rd_idx];
                        rvalid  <= 1'b1;
                        r_state <= R_RESP;
                    end else begin
                        r_cnt <= r_cnt - 8'd1;
                    end
                end

                R_RESP: begin
                    if (rvalid && rready) begin
                        rvalid  <= 1'b0;
                        r_state <= R_IDLE;
                    end
                end

                default: r_state <= R_IDLE;
            endcase
        end
    end

endmodule

