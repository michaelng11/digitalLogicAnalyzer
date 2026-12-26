`timescale 1ns/1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 12/24/2026 03:29:49 PM
// Design Name: 
// Module Name: logic_analyzer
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


module logic_analyzer #(parameter ADDR_BITS = 11)(
        input clk,
        input reset,
        input [7:0] probe, 
        input [7:0] cmd,
        input valid, 
        input busy,
        output reg [7:0] data,
        output send,
        output [7:0] status
    );

    localparam HALF = 1 << (ADDR_BITS-1); // defines the # of samples for half

    
    // FSM States
    localparam IDLE = 0; // wait for cmd
    localparam FILL = 1; // record HALF # of samples
    localparam WAIT_EDGE = 2; // continuous sampling until a trigger
    localparam POST = 3; // record for HALF # of samples
    localparam DUMP = 4; // prepare data to send
    localparam DRAIN = 5; // send data through UART
    
    reg [2:0] state = IDLE;
    assign status = {5'b0,state}; // display the FSM state in the 7 segment
    
    // 2 stage synchronizer
    (* ASYNC_REG="TRUE" *) 
    reg [7:0] meta, synced;
    always @(posedge clk) begin
        meta <= probe;
        synced <= meta;
    end

    reg [7:0] memory [0:(1<<ADDR_BITS)-1];
    reg [ADDR_BITS-1:0] ptr, count;
    
    reg [6:0] timer; // counts down to the next sample
    reg [6:0] reload; // reload sets the gap in clocks (reload = 3 means sample every 4 clocks).
    
    reg [2:0] channel; // selects which channel to watch for trigger
    
    reg falling;
    reg immediate;
    reg demo;
    reg previous;
    
    wire [7:0] sample = demo ? ptr : synced; // if demo, use ptr as an incrementing counter
    wire bit = sample[channel];
    
    wire rising_edge;
    wire falling_edge;
    
    assign rising_edge  = (previous == 0 && bit == 1);
    assign falling_edge = (previous == 1 && bit == 0);
    
    assign hit = immediate || (falling && falling_edge) || (!falling && rising_edge);
     
    wire abort_cmd = valid && cmd == "X";
    wire capturing = state == FILL || state == WAIT_EDGE || state == POST;
    wire tick = capturing && timer == 0;
    
    // Synchronous block RAM read; Prefetch the next byte on UART acceptance.
    assign send = (state == DUMP) && (!busy) && (!abort_cmd) && (!reset);
    wire [ADDR_BITS-1:0] read_addr = ptr + send;
    always @(posedge clk) begin
        if (tick) 
            memory[ptr] <= sample;
        data <= memory[read_addr];
    end

    always @(posedge clk) begin
        if (reset || abort_cmd)
            state <= IDLE;
        else if (state == IDLE) begin
            if (valid && (cmd[7] || cmd[7:3] == 5'b01000 || cmd == "P")) begin
                channel <= cmd[2:0];
                falling <= cmd[3];
                immediate <= !cmd[7];
                demo <= cmd == "P";
                reload <= (7'd1 << (cmd[7] ? cmd[6:4] : cmd[2:0])) - 1'b1;
                timer <= 0;
                count <= 0;
                ptr <= 0;
                state <= FILL;
            end
        end else if (capturing) begin
            if (!tick)
                timer <= timer - 1'b1;
            else begin
                timer <= reload;
                ptr <= ptr + 1'b1;
                previous <= bit;
                case (state)
                    FILL: begin
                        count <= count + 1'b1;
                        if (count == HALF-1) state <= WAIT_EDGE;
                    end
                    WAIT_EDGE: if (hit) begin
                        count <= HALF-1;
                        state <= POST;
                    end
                    POST: begin
                        count <= count - 1'b1;
                        // ptr advances to the oldest sample. Allow one RAM read cycle.
                        if (count == 1) state <= DRAIN;
                    end
                endcase
            end
        end else if (state == DRAIN)
            state <= DUMP;
        else if (send) begin
            ptr <= ptr + 1'b1;
            count <= count + 1'b1;
            if (&count) state <= IDLE;
        end
    end
endmodule
