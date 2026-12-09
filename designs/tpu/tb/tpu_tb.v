`timescale 1ns / 1ps

module tpu_tb;
    reg clk = 0, reset = 1;
    reg start = 0, input_valid = 0;
    reg [7:0] k_count = 0;
    reg [31:0] a_column = 0, b_row = 0;
    reg [3:0] result_index = 0;
    wire input_ready, busy, done, error;
    wire [31:0] result;

    tpu_tile dut (
        .clk(clk), .reset(reset), .start_i(start), .k_i(k_count),
        .input_valid_i(input_valid), .input_ready_o(input_ready),
        .a_column_i(a_column), .b_row_i(b_row), .busy_o(busy),
        .done_o(done), .error_o(error), .result_index_i(result_index), .result_o(result)
    );
    always #5 clk = ~clk;

    task launch(input [7:0] count);
        begin
            @(negedge clk);
            start = 1;
            k_count = count;
            @(posedge clk);
            #1;
            if (count == 0 ? (busy || !done || !error) : (!busy || done || error || !input_ready))
                $fatal(1, "unexpected launch status for K=%0d", count);
            start = 0;
        end
    endtask

    task send(input [31:0] a, input [31:0] b);
        begin
            @(negedge clk);
            if (!input_ready)
                $fatal(1, "tile stopped accepting operands early");
            a_column = a;
            b_row = b;
            input_valid = 1;
            @(posedge clk);
            #1 input_valid = 0;
        end
    endtask

    task drain;
        begin
            repeat (5) begin
                @(posedge clk);
                #1;
                if (!busy || done || input_ready || error)
                    $fatal(1, "tile finished before the last beat reached all cells");
            end
            @(posedge clk);
            #1;
            if (busy || !done || input_ready || error)
                $fatal(1, "tile did not finish on its sixth drain edge");
        end
    endtask

    reg profile_enabled = 0;
    integer busy_cycles = 0, accepted_beats = 0, stall_cycles = 0, drain_cycles = 0;
    // Sample pre-edge signals: the launch edge is idle; the done edge
    // still has busy asserted and counts as the last drain edge.
    always @(posedge clk) begin
        if (profile_enabled && !reset && busy) begin
            busy_cycles = busy_cycles + 1;
            if (!input_ready)
                drain_cycles = drain_cycles + 1;
            else if (input_valid)
                accepted_beats = accepted_beats + 1;
            else
                stall_cycles = stall_cycles + 1;
        end
    end

    // Optional matrix service for the Python hosts: one K followed by
    // K pairs of packed operand words; write 16 row-major results.
    task run_file(input string input_path, input string output_path);
        integer input_file, output_file, count, beat, index, stall;
        reg [31:0] a_word, b_word;
        begin
            input_file = $fopen(input_path, "r");
            if (!input_file)
                $fatal(1, "cannot open %s", input_path);
            if ($fscanf(input_file, "%d", count) != 1 || count < 1 || count > 255)
                $fatal(1, "matrix input needs K in the range 1..255");
            if (!$value$plusargs("matrix_stall=%d", stall))
                stall = 0;
            if (stall < 0 || stall > 1000)
                $fatal(1, "matrix stall must be in the range 0..1000");
            launch(count[7:0]);
            for (beat = 0; beat < count; beat = beat + 1) begin
                if ($fscanf(input_file, "%h %h", a_word, b_word) != 2)
                    $fatal(1, "missing operand beat %0d in %s", beat, input_path);
                send(a_word, b_word);
                if (beat == 0 && count > 1)
                    repeat (stall) @(posedge clk);
            end
            $fclose(input_file);
            drain();
            if (profile_enabled)
                $display("TPU_PROFILE %0d %0d %0d %0d",
                         busy_cycles, accepted_beats, stall_cycles, drain_cycles);
            output_file = $fopen(output_path, "w");
            if (!output_file)
                $fatal(1, "cannot open %s", output_path);
            for (index = 0; index < 16; index = index + 1) begin
                result_index = index[3:0];
                #1 $fdisplay(output_file, "%08x", result);
            end
            $fclose(output_file);
        end
    endtask

    reg [31:0] columns [0:2];
    reg [31:0] rows [0:2];
    integer row, col, k, expected;
    string matrix_in, matrix_out;
    initial begin
        repeat (2) @(negedge clk);
        reset = 0;
        if ($value$plusargs("matrix_in=%s", matrix_in)) begin
            if (!$value$plusargs("matrix_out=%s", matrix_out))
                $fatal(1, "matrix service needs +matrix_out=PATH");
            profile_enabled = $test$plusargs("matrix_profile");
            run_file(matrix_in, matrix_out);
            $finish;
        end

        launch(0);
        columns[0] = 32'hfd020401; rows[0] = 32'hf901fa04;
        columns[1] = 32'h0600fbfe; rows[1] = 32'h09fe0805;
        columns[2] = 32'hfe070103; rows[2] = 32'h0403fefa;
        launch(3);
        send(columns[0], rows[0]);
        // With no valid beat, the skew delays and every PE must pause.
        repeat (2) @(posedge clk);
        send(columns[1], rows[1]);
        send(columns[2], rows[2]);
        drain();
        for (row = 0; row < 4; row = row + 1) begin
            for (col = 0; col < 4; col = col + 1) begin
                expected = 0;
                for (k = 0; k < 3; k = k + 1)
                    expected = expected + $signed(columns[k][8*row +: 8]) *
                                          $signed(rows[k][8*col +: 8]);
                result_index = 4*row + col;
                #1;
                if ($signed(result) !== expected)
                    $fatal(1, "C[%0d,%0d]: got %0d, expected %0d",
                           row, col, $signed(result), expected);
                if (row == 0 && col == 0)
                    $display("tpu: C[0,0] = %0d for [1,-2,3] dot [4,5,-6]", $signed(result));
            end
        end

        // Restart must clear the previous tile. Test the largest K and
        // both ends of the signed byte range at the same time.
        launch(255);
        for (k = 0; k < 255; k = k + 1)
            send(32'h80808080, 32'h7f807f80);
        drain();
        for (k = 0; k < 16; k = k + 1) begin
            result_index = k[3:0];
            expected = k[0] ? 255 * (-128 * 127) : 255 * (-128 * -128);
            #1;
            if ($signed(result) !== expected)
                $fatal(1, "long dot product %0d: got %0d, expected %0d", k, $signed(result), expected);
        end
        $display("tpu: PASS (signed MACs, input stalls, restart, K=255, invalid K)");
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "matrix tile test timed out");
    end
endmodule
