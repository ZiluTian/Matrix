`timescale 1ns / 1ps

module warp4_tb;
    reg clk = 0;
    reg reset_n = 0;
    reg start = 0;
    reg fetch_enable = 0;
    wire busy, done, fault, instr_req;
    wire [31:0] instr_addr;
    reg [31:0] program_rom [0:15];
    wire instr_valid = instr_req && fetch_enable;
    wire [31:0] instr_data = (instr_addr < 64) ? program_rom[instr_addr[5:2]] : 0;

    reg host_valid = 0;
    reg host_write = 0;
    reg [31:0] host_addr = 0, host_wdata = 0;
    wire host_ready, host_fault;
    wire [31:0] host_rdata;

    gpu_warp_tile dut (
        .clk(clk), .reset_n(reset_n), .start_i(start),
        .busy_o(busy), .done_o(done), .fault_o(fault),
        .instr_req_o(instr_req), .instr_addr_o(instr_addr),
        .instr_valid_i(instr_valid), .instr_data_i(instr_data),
        .host_valid_i(host_valid), .host_write_i(host_write),
        .host_addr_i(host_addr), .host_wdata_i(host_wdata),
        .host_ready_o(host_ready), .host_rdata_o(host_rdata), .host_fault_o(host_fault)
    );
    always #5 clk = ~clk;

    // Optional compact waveform: one instruction and the visible state
    // of each lane. Keep the trace independent of the normal PASS output.
    if (1) begin : simt
        wire clock = clk;
        wire [31:0] pc = instr_addr;
        wire [31:0] instruction = dut.u_warp.instr_q;
        wire [3:0] active_mask = dut.u_warp.mask_q;
        wire add_execute = dut.u_warp.executing && pc == 32'h18 &&
                           instruction == 32'h00310233; // add x4,x2,x3
        wire [3:0] lane_write;
        wire [31:0] lane0_x4 = dut.u_warp.lanes[0].u_regs.mem[4];
        wire [31:0] lane1_x4 = dut.u_warp.lanes[1].u_regs.mem[4];
        wire [31:0] lane2_x4 = dut.u_warp.lanes[2].u_regs.mem[4];
        wire [31:0] lane3_x4 = dut.u_warp.lanes[3].u_regs.mem[4];
        genvar lane;
        for (lane = 0; lane < 4; lane = lane + 1) begin : write_enable
            assign lane_write[lane] = dut.u_warp.lanes[lane].u_regs.we3;
        end

        string vcd_path;
        initial if ($value$plusargs("simt_vcd=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(1, simt);
        end
    end

    function [31:0] op_i(input [11:0] imm, input [4:0] src,
                         input [2:0] funct, input [4:0] dst, input [6:0] opcode);
        op_i = {imm, src, funct, dst, opcode};
    endfunction

    function [31:0] store(input [11:0] imm, input [4:0] value, input [4:0] base);
        store = {imm[11:5], value, base, 3'd2, imm[4:0], 7'h23};
    endfunction

    function [31:0] set_mask(input [3:0] active);
        set_mask = {8'b0, active, 5'b0, 3'd1, 5'b0, 7'h0b};
    endfunction

    task host_put(input [31:0] addr, input [31:0] value);
        begin
            @(negedge clk);
            host_addr = addr;
            host_wdata = value;
            host_write = 1;
            host_valid = 1;
            #1;
            if (!host_ready || host_fault)
                $fatal(1, "host write was not accepted at address %h", addr);
            @(negedge clk);
            host_valid = 0;
        end
    endtask

    task host_get(input [31:0] addr, output [31:0] value);
        begin
            @(negedge clk);
            host_addr = addr;
            host_write = 0;
            host_valid = 1;
            #1;
            if (!host_ready || host_fault)
                $fatal(1, "host read was not accepted at address %h", addr);
            value = host_rdata;
            host_valid = 0;
        end
    endtask

    task launch(input expected_fault);
        begin
            @(negedge clk);
            fetch_enable = 0;
            start = 1;
            @(negedge clk);
            start = 0;
            repeat (2) begin
                if (!busy || done || fault || !instr_req ||
                    instr_addr !== 32'b0 || host_ready)
                    $fatal(1, "warp did not hold the first fetch while waiting");
                @(negedge clk);
            end
            fetch_enable = 1;
            wait (done === 1'b1);
            @(negedge clk);
            if (busy || fault !== expected_fault)
                $fatal(1, "unexpected completion status: busy=%b fault=%b", busy, fault);
        end
    endtask

    localparam [31:0] SENTINEL = 32'hdead_beef;
    reg [31:0] input_a [0:3];
    reg [31:0] input_b [0:3];
    reg [31:0] actual;

    task vector_add(input [3:0] active);
        integer lane;
        integer word_index;
        reg [31:0] expected;
        begin
            program_rom[5] = set_mask(active);
            if ($test$plusargs("reference_rom"))
                for (word_index = 0; word_index < 12; word_index = word_index + 1)
                    $display("rom vector_%h 0 %08h %08h", active, 4 * word_index,
                             program_rom[word_index]);
            for (lane = 0; lane < 4; lane = lane + 1) begin
                host_put(4 * lane, input_a[lane]);
                host_put(16 + 4 * lane, input_b[lane]);
                host_put(32 + 4 * lane, SENTINEL);
            end
            launch(0);
            for (lane = 0; lane < 4; lane = lane + 1) begin
                expected = input_a[lane] + input_b[lane];
                host_get(32 + 4 * lane, actual);
                if (actual !== (active[lane] ? expected : SENTINEL))
                    $fatal(1, "mask %b lane %0d: unexpected vector output %h",
                           active, lane, actual);
                $display("vector mask=%h lane=%0d a=%h b=%h out=%h",
                         active, lane, input_a[lane], input_b[lane], actual);

                // After unmasking, the formerly inactive lane must still
                // have its original x4, not a result written by the add.
                host_get(48 + 4 * lane, actual);
                if (actual !== (active[lane] ? expected : 32'd7))
                    $fatal(1, "mask %b lane %0d: unexpected register value %h",
                           active, lane, actual);
            end
            // All lanes store to one word, in ascending lane order.
            host_get(64, actual);
            if (actual !== 32'd12)
                $fatal(1, "shared scratchpad store ordering failed: %h", actual);
        end
    endtask

    initial begin
        program_rom[0] = 32'h0000008b;                   // lane_id x1
        program_rom[1] = op_i(12'd2, 5'd1, 1, 5'd1, 7'h13); // slli x1,x1,2
        program_rom[2] = op_i(12'd0, 5'd1, 2, 5'd2, 7'h03); // lw x2,0(x1)
        program_rom[3] = op_i(12'd16, 5'd1, 2, 5'd3, 7'h03); // lw x3,16(x1)
        program_rom[4] = op_i(12'd7, 5'd0, 0, 5'd4, 7'h13); // addi x4,x0,7
        program_rom[6] = {7'b0, 5'd3, 5'd2, 3'b0, 5'd4, 7'h33}; // add x4,x2,x3
        program_rom[7] = store(12'd32, 5'd4, 5'd1);
        program_rom[8] = set_mask(4'b1111);
        program_rom[9] = store(12'd48, 5'd4, 5'd1);
        program_rom[10] = store(12'd64, 5'd1, 5'd0);
        program_rom[11] = 32'h0000200b;                  // halt

        input_a[0] = 32'd11;        input_b[0] = 32'd3;
        input_a[1] = 32'hffffffff;  input_b[1] = 32'd2;
        input_a[2] = 32'd33;        input_b[2] = 32'd9;
        input_a[3] = 32'h7fffffff;  input_b[3] = 32'd1;

        repeat (2) @(negedge clk);
        reset_n = 1;
        vector_add(4'b1111);
        vector_add(4'b1011);

        // Only lane 0 may touch the last scratchpad word. The three masked
        // lanes would address beyond the scratchpad if allowed to issue.
        host_put(124, 32'hcafef00d);
        program_rom[2] = op_i(12'd124, 5'd1, 0, 5'd1, 7'h13); // addi x1,x1,124
        program_rom[3] = set_mask(4'b0001);
        program_rom[4] = op_i(12'd0, 5'd1, 2, 5'd5, 7'h03); // lw x5,0(x1)
        program_rom[5] = store(12'd68, 5'd5, 5'd0);
        program_rom[6] = 32'h0000200b;
        launch(0);
        host_get(68, actual);
        if (actual !== 32'hcafef00d)
            $fatal(1, "masked load did not return the active lane's word: %h", actual);

        program_rom[0] = op_i(12'd2, 5'd0, 2, 5'd1, 7'h03); // unaligned LW
        launch(1);
        program_rom[0] = 32'h02000033; // unsupported MUL encoding
        launch(1);

        $display("warp4: PASS (vector add, mask, shared scratchpad, faults)");
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "warp4 testbench timed out");
    end
endmodule
