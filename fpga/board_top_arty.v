`default_nettype none
// arty s7 top: cpu at 12 MHz, uart on usb, last store on the LEDs
module board_top_arty (
    input  wire       CLK12MHZ,
    input  wire       ck_rst,        // red RESET, active low
    output reg  [3:0] led,           // 4 green LEDs
    output wire       uart_rxd_out,  // fpga tx
    input  wire       uart_txd_in    // fpga rx
);
    wire clk = CLK12MHZ;  // no clk_wiz: 12 MHz straight in

    // sync the reset button
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) rst_sync <= {rst_sync[0], ~ck_rst};
    wire rst = rst_sync[1];

    wire        store;
    wire [31:0] store_data;

    top_pipe #(
        .ADDR_BITS(12),
        .CLK_HZ   (12_000_000),  // must match CLK12MHZ
        .BAUD     (115_200),
        .INIT_FILE("/home/javalos/Documents/VerilogClass/cpu/testbenches/echo_plic.hex")  // full path: no stale copy
    ) u_top (
        .clk       (clk),
        .rst       (rst),
        .store     (store),
        .store_data(store_data),
        .uart_tx   (uart_rxd_out),
        .uart_rx   (uart_txd_in)
    );

    // latch every store, DONE marker shows as D (1101)
    always @(posedge clk)
        if (rst)        led <= 0;
        else if (store) led <= store_data[3:0];
endmodule
`default_nettype wire