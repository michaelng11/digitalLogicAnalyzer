`timescale 1ns/1ps
module analyzer_tb;
    reg clk=0, rx=1, valid=0, busy=0, reset=0;
    always #5 clk=~clk;
    reg [7:0] probe=0, cmd;
    wire [7:0] data,status;
    wire send,tx;
    logic_analyzer core(clk,reset,probe,cmd,valid,busy,data,send,status);
    top #(.ADDR_BITS(4)) board(.clk(clk),.reset(1'b0),.JA(probe),.i_rx(rx),.o_tx(tx));
    integer i,j,k;
    reg [7:0] received;
    task issue;
        input [7:0] c;
        begin
            @(negedge clk); cmd=c; valid=1;
            @(negedge clk); valid=0;
        end
    endtask
    task edge_test;
        input polarity;
        begin
            probe=polarity ? 8'h04 : 0;
            issue(polarity ? 8'h9a : 8'h92);
            repeat(10000) @(negedge clk);
            if(status!==2) $fatal(1,"early trigger");
            probe=probe ^ 4;
            wait(send);
            for(i=0;i<2048;i=i+1) begin
                @(negedge clk);
                if(send!==1 || data!== (i<1024 ? (probe ^ 8'h04) : probe))
                    $fatal(1,"trigger alignment %d",i);
                busy=1;
                repeat(2) @(negedge clk);
                busy=0;
            end
            @(negedge clk);
            if(status!==0) $fatal(1,"length");
        end
    endtask
    initial begin
        #5000000; $fatal(1,"timeout");
    end
    initial begin
        #200;
        issue(8'h80);
        wait(status==2);
        issue("X");
        if(status!==0) $fatal(1,"abort");
        edge_test(0);
        edge_test(1);
        issue(8'h47);
        repeat(128) @(negedge clk);
        if(core.ptr!==1) $fatal(1,"divider");
        wait(send);
        for(i=0;i<2048;i=i+1) begin
            @(negedge clk);
            if(!send || data!==probe) $fatal(1,"immediate");
        end
        // Real serial command and independent receiver at nominal 115200 baud.
        cmd="P";
        rx=0; #8681;
        for(j=0;j<8;j=j+1) begin rx=cmd[j]; #8681; end
        rx=1;
        for(k=0;k<16;k=k+1) begin
            @(negedge tx); #13021;
            for(j=0;j<8;j=j+1) begin received[j]=tx; #8681; end
            if(received!==k[7:0] || tx!==1) $fatal(1,"UART %d %h",k,received);
        end
        #90000;
        if(board.status!==0 || tx!==1) $fatal(1,"UART idle");
        $display("PASS analyzer");
        $finish;
    end
endmodule
