`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/19/2026 03:13:05 PM
// Design Name: 
// Module Name: top
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module top #(parameter ADDR_BITS = 11)(
        input clk,
        input reset,
        input i_rx,
        output o_tx,
        output [6:0] seg,
        output [3:0] an,
        output dp,
        
        input [7:0] JA
    );
    wire sync_reset;
    
    
    wire [7:0] status; // to the 7 segment display
    wire [7:0] rx_byte;
    wire rx_valid;
    
    wire [7:0] tx_byte;
    wire tx_start;
    wire tx_busy;
    
    
    debouncer u_debouncer (
        .clk(clk),
        .async_reset(reset),
        .sync_reset(sync_reset)
    );
    
    uart_top u_uart_top (
        .clk(clk),
        .reset(sync_reset),
        .i_rx(i_rx),
        .o_rx_byte(rx_byte),
        .o_rx_valid(rx_valid),
        .i_tx_byte(tx_byte),
        .i_tx_start(tx_start),
        .o_tx(o_tx),
        .o_tx_busy(tx_busy)
    );
        
    logic_analyzer #(.ADDR_BITS(ADDR_BITS)) u_logic_analyzer (
        .clk(clk),
        .reset(sync_reset), 
        .probe(JA),
        .cmd(rx_byte),
        .valid(rx_valid),
        .busy(tx_busy),
        .data(tx_byte),
        .send(tx_start),
        .status(status)
    );

    seven_segment u_seven_segment (
        .digit(status),
        .seg(seg),
        .an(an),
        .dp(dp)
    );
endmodule
