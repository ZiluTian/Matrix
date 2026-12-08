`timescale 1ns / 1ps

module counter_tb;
    reg clk = 0;
    reg reset = 1;
    reg enable = 0;
    wire [7:0] count;

    demo_counter dut (.clk(clk), .reset(reset), .enable(enable), .count(count));
    always #5 clk = ~clk;

    task expect_count(input [7:0] expected);
        begin
            @(negedge clk);
            if (count !== expected)
                $fatal(1, "count=%0d expected=%0d", count, expected);
        end
    endtask

    integer step;
    initial begin
        expect_count(8'd0);
        reset = 0;
        expect_count(8'd0);
        enable = 1;
        for (step = 1; step <= 256; step = step + 1)
            expect_count(step[7:0]);
        $display("counter: PASS (reset, hold, increment, wrap)");
        $finish;
    end
endmodule
