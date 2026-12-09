`timescale 1ns / 1ps

module rng_tb;
    reg clk = 0;
    reg reset = 1;
    reg enable = 1;
    reg seed_load = 1;
    reg [31:0] seed = 32'h1234_5678;
    wire [31:0] random_word;

    xorshift32_rng dut (
        .clk(clk), .reset(reset), .enable(enable),
        .seed_load(seed_load), .seed(seed), .random_word(random_word)
    );
    always #5 clk = ~clk;

    task check_word(input string label, input [31:0] expected);
        begin
            @(posedge clk);
            #1;
            if (random_word !== expected)
                $fatal(1, "%s: got %08h, expected %08h", label, random_word, expected);
            $display("%-18s %08h", label, random_word);
            @(negedge clk);
        end
    endtask

    initial begin
        // Reset wins even when both other controls are asserted.
        check_word("reset priority", 32'h0000_0001);
        reset = 0;
        seed_load = 0;
        check_word("default step 1", 32'h0004_2021);
        check_word("default step 2", 32'h0408_0601);

        enable = 0;
        check_word("hold", 32'h0408_0601);
        enable = 1;
        check_word("resume", 32'h9dcc_a8c5);

        // Loading a seed replaces the state before any advance.
        seed_load = 1;
        check_word("load seed", 32'h1234_5678);
        seed_load = 0;
        check_word("seeded step 1", 32'h8798_5aa5);
        check_word("seeded step 2", 32'h155b_24a3);

        enable = 0;
        seed_load = 1;
        check_word("reload while held", 32'h1234_5678);
        seed_load = 0;
        enable = 1;
        check_word("replay step 1", 32'h8798_5aa5);
        check_word("replay step 2", 32'h155b_24a3);

        seed_load = 1;
        seed = 0;
        check_word("zero seed", 32'h0000_0001);
        seed_load = 0;
        check_word("after zero seed", 32'h0004_2021);

        $display("rng: PASS (reset, known sequence, hold, reseed, zero seed)");
        $finish;
    end
endmodule
