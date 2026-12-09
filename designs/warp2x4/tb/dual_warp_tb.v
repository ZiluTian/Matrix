`timescale 1ns / 1ps

module dual_warp_tb;
    reg clk = 0;
    reg reset_n = 0;
    reg [1:0] start = 0;
    wire [1:0] busy, done, fault, req, issue;
    wire [63:0] pc, instr;
    wire [1:0] valid;
    reg stall_warp0 = 0;
    reg [31:0] rom [0:9];

    assign valid[0] = req[0] && (!stall_warp0 || pc[31:0] != 32'h14);
    assign valid[1] = req[1];
    assign instr[31:0] = pc[31:0] < 40 ? rom[pc[5:2]] : 0;
    // Both warps run the same kernel but write distinct output arrays.
    localparam [31:0] WARP1_STORE = 32'h0440a023;
    assign instr[63:32] = pc[63:32] == 32'h11c ? WARP1_STORE :
                         (pc[63:32] >= 256 && pc[63:32] < 296) ? rom[pc[37:34]] : 0;

    reg host_valid = 0, host_write = 0;
    reg [31:0] host_addr = 0, host_wdata = 0;
    wire host_ready, host_fault;
    wire [31:0] host_rdata;

    dual_warp_tile dut (
        .clk(clk), .reset_n(reset_n), .start_i(start), .busy_o(busy),
        .done_o(done), .fault_o(fault), .instr_req_o(req), .instr_addr_o(pc),
        .instr_valid_i(valid), .instr_data_i(instr), .issue_o(issue),
        .host_valid_i(host_valid), .host_write_i(host_write), .host_addr_i(host_addr),
        .host_wdata_i(host_wdata), .host_ready_o(host_ready),
        .host_fault_o(host_fault), .host_rdata_o(host_rdata)
    );
    always #5 clk = ~clk;

    if (1) begin : simt
        wire clock = clk;
        wire [31:0] warp0_pc = pc[31:0];
        wire [31:0] warp1_pc = pc[63:32];
        wire [31:0] warp0_instruction = dut.warps[0].u_warp.instr_q;
        wire [31:0] warp1_instruction = dut.warps[1].u_warp.instr_q;
        wire [1:0] fetch_wait = req & ~valid;
        wire [1:0] execute_grant = issue;
        wire [1:0] completed = done;
        wire [1:0] faults = fault;
        wire [3:0] warp0_mask = dut.warps[0].u_warp.mask_q;
        wire [3:0] warp1_mask = dut.warps[1].u_warp.mask_q;
        wire [1:0] warp0_split = dut.warps[0].u_warp.split_q;
        wire [1:0] warp1_split = dut.warps[1].u_warp.split_q;

        string vcd_path;
        initial if ($value$plusargs("simt_vcd=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(1, simt);
        end
    end

    reg last_issue = 1; // reset priority is warp 0
    integer contentions = 0;
    integer bypasses = 0;
    always @(posedge clk) begin
        if (reset_n) begin
            if (issue == 2'b11)
                $fatal(1, "both warps granted the same execution slot");
            if (dut.issue_req == 2'b11) begin
                contentions <= contentions + 1;
                if (!issue[!last_issue])
                    $fatal(1, "round-robin did not grant the other warp");
            end
            if (|issue)
                last_issue <= issue[1];
            if (stall_warp0 && req[0] && pc[31:0] == 32'h14) begin
                if (issue[0] || host_ready)
                    $fatal(1, "waiting warp issued or unlocked the host port");
                if (issue[1])
                    bypasses <= bypasses + 1;
            end
        end
    end

    task expect_word(input [31:0] addr, input [31:0] expected,
                     input [8*7-1:0] scenario, input integer warp, input integer lane);
        begin
            @(negedge clk);
            host_addr = addr;
            host_valid = 1;
            host_write = 0;
            #1;
            if (!host_ready || host_fault || host_rdata !== expected)
                $fatal(1, "scratchpad[%h]=%h, expected %h", addr, host_rdata, expected);
            $display("branch case=%0s warp=%0d lane=%0d out=%08h", scenario, warp, lane, host_rdata);
            host_valid = 0;
        end
    endtask

    task launch(input [1:0] selected);
        begin
            @(negedge clk);
            start = selected;
            @(negedge clk);
            start = 0;
        end
    endtask

    // JOIN uses an I-type immediate; both arms name the same join PC.
    function [31:0] join_at(input [11:0] offset);
        join_at = {offset, 5'd0, 3'd3, 5'd0, 7'h0b};
    endfunction

    task dump_rom(input [8*7-1:0] scenario, input integer warp);
        integer word_index;
        reg [31:0] word;
        begin
            if ($test$plusargs("reference_rom"))
                for (word_index = 0; word_index < 9; word_index = word_index + 1) begin
                    word = (warp == 1 && word_index == 7) ? WARP1_STORE : rom[word_index];
                    $display("rom %0s %0d %08h %08h", scenario, warp,
                             256 * warp + 4 * word_index, word);
                end
        end
    endtask

    integer lane;
    initial begin
        rom[0] = 32'h0000008b; // lane_id x1
        rom[1] = 32'h00209093; // slli x1,x1,2
        rom[2] = 32'h00008663; // beq x1,x0,+12
        rom[3] = 32'h01400213; // addi x4,x0,20  (fallthrough)
        rom[4] = join_at(12'd12);
        rom[5] = 32'h00a00213; // addi x4,x0,10  (taken)
        rom[6] = join_at(12'd4);
        rom[7] = 32'h0240a023; // sw x4,32(x1)  (warp 1 uses 64)
        rom[8] = 32'h0000200b; // halt
        rom[9] = 0;

        // Compare byte offset x1 against zero: lane 0 goes taken;
        // lanes 1–3 fall through, then all four store after the join.
        repeat (2) @(negedge clk);
        reset_n = 1;
        stall_warp0 = 1;
        dump_rom("beq", 0);
        dump_rom("beq", 1);
        launch(2'b11);
        wait (done[1]);
        @(negedge clk);
        if (!busy[0] || done[0] || fault != 0 || !req[0] ||
            pc[31:0] != 32'h14 || bypasses == 0 || contentions == 0)
            $fatal(1, "warp 1 did not finish independently of warp 0");
        $display("warp 1 finished with warp 0 stalled at PC=%h (%0d bypass grants)",
                 pc[31:0], bypasses);
        stall_warp0 = 0;
        wait (&done);
        @(negedge clk);
        if (fault != 0 || busy != 0)
            $fatal(1, "unexpected fault or busy state after reconvergence");
        for (lane = 0; lane < 4; lane = lane + 1) begin
            expect_word(32 + 4 * lane, (lane == 0) ? 10 : 20, "beq", 0, lane);
            expect_word(64 + 4 * lane, (lane == 0) ? 10 : 20, "beq", 1, lane);
        end

        // A mismatched second JOIN must fault only the launched warp.
        rom[4] = join_at(12'd16);
        launch(2'b01);
        wait (done[0]);
        @(negedge clk);
        if (fault !== 2'b01 || busy != 0 || done !== 2'b11)
            $fatal(1, "mismatched join did not isolate its fault");

        // A uniform branch has no saved path; JOIN acts as a direct jump.
        rom[2] = 32'h00000663; // beq x0,x0,+12
        dump_rom("uniform", 0);
        launch(2'b01);
        wait (done[0]);
        @(negedge clk);
        if (fault != 0)
            $fatal(1, "uniform branch or restart failed");
        for (lane = 0; lane < 4; lane = lane + 1)
            expect_word(32 + 4 * lane, 10, "uniform", 0, lane);

        rom[2] = 32'h00009663; // bne x1,x0,+12: swap the taken and deferred masks
        rom[4] = join_at(12'd12);
        dump_rom("bne", 0);
        launch(2'b01);
        wait (done[0]);
        @(negedge clk);
        if (fault != 0)
            $fatal(1, "BNE failed after restart");
        for (lane = 0; lane < 4; lane = lane + 1)
            expect_word(32 + 4 * lane, (lane == 0) ? 20 : 10, "bne", 0, lane);

        $display("warp2x4: PASS (divergence, join, independent issue, fault isolation)");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "dual warp test timed out");
    end
endmodule
