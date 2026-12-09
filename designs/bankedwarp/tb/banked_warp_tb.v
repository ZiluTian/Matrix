`timescale 1ns / 1ps

module banked_warp_tb;
    reg clk = 0, reset_n = 0;
    reg [1:0] start = 0;
    wire [1:0] busy, done, fault, req, compute_issue, load_issue, store_issue;
    wire [3:0] load_banks, store_banks;
    wire [63:0] pc, instruction;
    wire [1:0] valid;
    reg hold_at_word3 = 0;
    reg [31:0] rom0 [0:15], rom1 [0:15];
    wire at_barrier0 = req[0] && pc[31:0] == 32'h0c;
    wire at_barrier1 = req[1] && pc[63:32] == 32'h10c;
    assign valid[0] = req[0] && (!hold_at_word3 || !at_barrier0 || at_barrier1);
    assign valid[1] = req[1] && (!hold_at_word3 || !at_barrier1 || at_barrier0);
    assign instruction = {rom1[pc[37:34]], rom0[pc[5:2]]};

    reg host_valid = 0, host_write = 0;
    reg [31:0] host_addr = 0, host_wdata = 0;
    wire host_ready, host_fault;
    wire [31:0] host_rdata;

    banked_warp_tile dut (
        .clk(clk), .reset_n(reset_n), .start_i(start), .busy_o(busy),
        .done_o(done), .fault_o(fault), .instr_req_o(req), .instr_addr_o(pc),
        .instr_valid_i(valid), .instr_data_i(instruction),
        .compute_issue_o(compute_issue), .load_issue_o(load_issue), .store_issue_o(store_issue),
        .load_banks_o(load_banks), .store_banks_o(store_banks),
        .host_valid_i(host_valid), .host_write_i(host_write),
        .host_addr_i(host_addr), .host_wdata_i(host_wdata),
        .host_ready_o(host_ready), .host_fault_o(host_fault), .host_rdata_o(host_rdata)
    );
    always #5 clk = ~clk;

    if (1) begin : memory
        wire clock = clk;
        wire [31:0] warp0_pc = pc[31:0];
        wire [31:0] warp1_pc = pc[63:32];
        wire [1:0] compute_grant = compute_issue;
        wire [1:0] load_grant = load_issue;
        wire [1:0] store_grant = store_issue;
        wire [3:0] load_bank_mask = load_banks;
        wire [3:0] store_bank_mask = store_banks;
        wire [2:0] read_row = dut.read_row;
        wire [2:0] write_row = dut.write_row;
        wire [3:0] warp0_pending = dut.pending[0];
        wire [3:0] warp1_pending = dut.pending[1];
        wire [1:0] faults = fault;

        string vcd_path;
        initial if ($value$plusargs("memory_vcd=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(1, memory);
        end
    end

    integer load_batches = 0, store_batches = 0, paired_batches = 0;
    reg [7:0] load_history = 0, store_history = 0;
    always @(posedge clk) begin
        if (reset_n) begin
            if (compute_issue == 3 || load_issue == 3 || store_issue == 3 ||
                ((compute_issue & load_issue) | (compute_issue & store_issue) |
                 (load_issue & store_issue)) != 0)
                $fatal(1, "invalid simultaneous grants");
            if (load_banks != 0) begin
                load_batches <= load_batches + 1;
                load_history <= {load_history[3:0], load_banks};
            end
            if (store_banks != 0) begin
                store_batches <= store_batches + 1;
                store_history <= {store_history[3:0], store_banks};
            end
            if (load_banks != 0 && store_banks != 0)
                paired_batches <= paired_batches + 1;
        end
    end

    function [31:0] addi(input [4:0] dst, input [4:0] base, input [11:0] imm);
        addi = {imm, base, 3'd0, dst, 7'h13};
    endfunction
    function [31:0] lw(input [4:0] dst, input [4:0] base, input [11:0] imm);
        lw = {imm, base, 3'd2, dst, 7'h03};
    endfunction
    function [31:0] sw(input [4:0] value, input [4:0] base, input [11:0] imm);
        sw = {imm[11:5], value, base, 3'd2, imm[4:0], 7'h23};
    endfunction
    function [31:0] mask(input [3:0] active);
        mask = {8'b0, active, 5'd0, 3'd1, 5'd0, 7'h0b};
    endfunction
    localparam [31:0] LANE_X1 = 32'h0000008b, SCALE_X1 = 32'h00209093;
    localparam [31:0] LANE_X3 = 32'h0000018b, SCALE_X3 = 32'h00219193;
    localparam [31:0] HALT = 32'h0000200b;

    task host_put(input [31:0] addr, input [31:0] data);
        begin
            @(negedge clk);
            host_addr = addr;
            host_wdata = data;
            host_valid = 1;
            host_write = 1;
            #1;
            if (!host_ready || host_fault)
                $fatal(1, "host write rejected at %h", addr);
            @(negedge clk);
            host_valid = 0;
        end
    endtask

    task expect_word(input [31:0] addr, input [31:0] expected);
        begin
            @(negedge clk);
            host_addr = addr;
            host_valid = 1;
            host_write = 0;
            #1;
            if (!host_ready || host_fault || host_rdata !== expected)
                $fatal(1, "memory[%h]=%h, expected %h", addr, host_rdata, expected);
            host_valid = 0;
        end
    endtask

    task run_warps(input [1:0] selected, input [1:0] expected_fault);
        begin
            @(negedge clk);
            start = selected;
            @(negedge clk);
            start = 0;
            wait ((done & selected) == selected);
            @(negedge clk);
            if ((fault & selected) !== expected_fault || busy != 0)
                $fatal(1, "unexpected status: busy=%b fault=%b", busy, fault);
        end
    endtask

    integer lane, loads_before, stores_before;
    initial begin
        repeat (2) @(negedge clk);
        reset_n = 1;
        for (lane = 0; lane < 4; lane = lane + 1)
            host_put(4 * lane, 10 + lane);

        // Warp 0 loads while warp 1 overwrites the very same words.
        // A fetch barrier aligns the two memory instructions in EXECUTE.
        rom0[0] = LANE_X1; rom0[1] = SCALE_X1; rom0[2] = addi(0, 0, 0);
        rom0[3] = lw(2, 1, 0); rom0[4] = sw(2, 1, 32); rom0[5] = HALT;
        rom1[0] = LANE_X1; rom1[1] = SCALE_X1; rom1[2] = addi(2, 1, 100);
        rom1[3] = sw(2, 1, 0); rom1[4] = HALT;
        hold_at_word3 = 1;
        run_warps(2'b11, 0);
        hold_at_word3 = 0;
        if (paired_batches != 1 || load_batches != 1 || store_batches != 2 ||
            load_history[3:0] != 4'hf || store_history != 8'hff)
            $fatal(1, "contiguous words did not coalesce or overlap");
        for (lane = 0; lane < 4; lane = lane + 1) begin
            expect_word(4 * lane, 100 + 4 * lane);
            expect_word(32 + 4 * lane, 10 + lane);
        end
        $display("contiguous: one four-bank load overlapped a four-bank store; load saw old data");

        // A different read and write row must also work on the same edge.
        rom1[2] = addi(2, 1, 150);
        rom1[3] = sw(2, 1, 16);
        hold_at_word3 = 1;
        run_warps(2'b11, 0);
        hold_at_word3 = 0;
        if (paired_batches != 2)
            $fatal(1, "load and store on different rows did not overlap");
        for (lane = 0; lane < 4; lane = lane + 1) begin
            expect_word(16 + 4 * lane, 150 + 4 * lane);
            expect_word(32 + 4 * lane, 100 + 4 * lane);
        end

        // Starting at byte 12 crosses a line. The load overwrites its own
        // address register, so only completed lanes may change their address.
        host_put(16, 111); host_put(20, 222); host_put(24, 333);
        loads_before = load_batches;
        rom0[2] = lw(1, 1, 12); rom0[3] = LANE_X3; rom0[4] = SCALE_X3;
        rom0[5] = sw(1, 3, 64); rom0[6] = HALT;
        run_warps(2'b01, 0);
        if (load_batches != loads_before + 2 || load_history != 8'h87)
            $fatal(1, "split line did not replay bank masks 8,7");
        expect_word(64, 112); expect_word(68, 111);
        expect_word(72, 222); expect_word(76, 333);
        $display("split line: two load batches with bank masks 8 then 7");

        // Broadcast one word, then make four lanes store to that same word.
        loads_before = load_batches;
        stores_before = store_batches;
        rom0[2] = lw(2, 0, 4); rom0[3] = sw(2, 1, 80); rom0[4] = sw(1, 0, 4);
        rom0[5] = HALT;
        run_warps(2'b01, 0);
        if (load_batches != loads_before + 1 || load_history[3:0] != 4'h2 ||
            store_batches != stores_before + 2 || store_history != 8'hf2)
            $fatal(1, "same-word accesses used the wrong banks");
        for (lane = 0; lane < 4; lane = lane + 1)
            expect_word(80 + 4 * lane, 104);
        expect_word(4, 12);

        // Lane 0 alone has a valid address; the faulting store must not
        // write even that lane. Masking the other lanes makes it legal.
        host_put(124, 99);
        stores_before = store_batches;
        rom0[2] = addi(2, 0, 77); rom0[3] = sw(2, 1, 124); rom0[4] = HALT;
        run_warps(2'b01, 2'b01);
        expect_word(124, 99);
        rom0[3] = mask(0); rom0[4] = sw(2, 1, 124); rom0[5] = mask(1);
        rom0[6] = sw(2, 1, 124); rom0[7] = HALT;
        run_warps(2'b01, 0);
        expect_word(124, 77);
        if (store_batches != stores_before + 1 || store_history[3:0] != 4'h8)
            $fatal(1, "faulted or masked lanes reached memory");

        // Both warps have a two-line store. Warp 0 had the last store grant
        // above, so warp 1 must win first when both reach EXECUTE together.
        // Check the second and third grants while both requests remain live.
        rom0[2] = addi(2, 1, 200); rom0[3] = sw(2, 1, 12); rom0[4] = HALT;
        rom1[2] = addi(2, 1, 300); rom1[3] = sw(2, 1, 44); rom1[4] = HALT;
        stores_before = store_batches;
        hold_at_word3 = 1;
        fork
            run_warps(2'b11, 0);
            begin
                wait (at_barrier0 && at_barrier1);
                // The two fetch responses commit on the same rising edge.
                @(posedge clk);
                @(negedge clk);
                if (store_issue !== 2'b10 || store_banks !== 4'h8)
                    $fatal(1, "first contending store grant was not warp 1");
                @(negedge clk);
                if (store_issue !== 2'b01 || store_banks !== 4'h8)
                    $fatal(1, "second contending store grant was not warp 0");
                @(negedge clk);
                if (store_issue !== 2'b10 || store_banks !== 4'h7)
                    $fatal(1, "warp 1 did not get its replay grant");
            end
        join
        hold_at_word3 = 0;
        if (store_batches != stores_before + 4)
            $fatal(1, "contending stores did not each complete both lines");
        for (lane = 0; lane < 4; lane = lane + 1) begin
            expect_word(12 + 4 * lane, 200 + 4 * lane);
            expect_word(44 + 4 * lane, 300 + 4 * lane);
        end

        // A 16-byte stride hits four rows of bank 0: one word per batch.
        for (lane = 0; lane < 4; lane = lane + 1)
            host_put(16 * lane, 500 + lane);
        loads_before = load_batches;
        rom0[1] = 32'h00409093; // slli x1,x1,4
        rom0[2] = lw(2, 1, 0); rom0[3] = LANE_X3; rom0[4] = SCALE_X3;
        rom0[5] = sw(2, 3, 96); rom0[6] = HALT;
        run_warps(2'b01, 0);
        if (load_batches != loads_before + 4 || load_history != 8'h11)
            $fatal(1, "same-bank strided load did not replay all four lines");
        for (lane = 0; lane < 4; lane = lane + 1)
            expect_word(96 + 4 * lane, 500 + lane);
        $display("strided: four loads from different rows of bank 0");

        $display("bankedwarp: PASS (coalescing, split lines, broadcast, overlap, masking, faults)");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "banked warp test timed out");
    end
endmodule
