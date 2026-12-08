// vercore_tb.v - VerCore testbench
//
// Responsibilities (mirroring the paper's verification flow):
//   1. Load program image (byte hex, $readmemh format) into the memory model.
//   2. Stream-compare every DUT register write against the Spike commit-log
//      trace (one "pc rd val" line per committed register write, in order).
//   3. Detect program completion via the magic word at RESULT_ADDR (0x10):
//        0x00000001 -> PASS, 0x0000BAAD -> FAIL, 0xDEADC0DE -> DONE.
//   4. Count cycles and instructions entering EX; report CPI.
//
// Plusargs:
//   +hex=<file>     program image (default "prog.hex")
//   +trace=<file>   Spike trace (default "trace.txt"); "none" to skip compare
//   +max=<cycles>   cycle limit (default 50,000,000)
//   +vcd=<file>     optional VCD dump
`timescale 1ns / 1ps

module vercore_tb;

    // ---------------- parameters / plusargs ----------------
    reg [1023:0] hexfile;
    reg [1023:0] tracefile;
    integer      max_cycles;
    reg [1023:0] vcdfile;

    initial begin
        hexfile   = "prog.hex";
        tracefile = "trace.txt";
        max_cycles = 50000000;
        vcdfile   = "";
        void'($value$plusargs("hex=%s",   hexfile));
        void'($value$plusargs("trace=%s", tracefile));
        void'($value$plusargs("max=%d",   max_cycles));
        void'($value$plusargs("vcd=%s",   vcdfile));
    end

    // ---------------- clock / reset ----------------
    reg clk = 1'b0;
    reg reset_n;

    always #5 clk = ~clk;   // 100 MHz sim clock (period irrelevant)

    initial begin
        reset_n = 1'b0;
        #23;
        reset_n = 1'b1;
    end

    // ---------------- DUT + memory ----------------
    wire [31:0] ic_va, ic_din;
    wire        ic_valid;
    wire [31:0] dc_va, dc_d_out, dc_d_in;
    wire        dc_valid, dc_we;
    wire [3:0]  dc_byte_en;
    wire [4:0]  wb_rd;
    wire        wb_reg_write;
    wire [31:0] wb_data, wb_pc;
    wire        insn_enter_ex;

    vercore u_dut (
        .clk           (clk),
        .reset_n       (reset_n),
        .ic_va         (ic_va),
        .ic_valid      (ic_valid),
        .ic_din        (ic_din),
        .dc_va         (dc_va),
        .dc_valid      (dc_valid),
        .dc_we         (dc_we),
        .dc_byte_en    (dc_byte_en),
        .dc_d_out      (dc_d_out),
        .dc_d_in       (dc_d_in),
        .wb_rd         (wb_rd),
        .wb_reg_write  (wb_reg_write),
        .wb_data       (wb_data),
        .wb_pc         (wb_pc),
        .insn_enter_ex (insn_enter_ex)
    );

    cache_model #(.RAM_BYTES(65536), .RESULT_ADDR(32'h10)) u_mem (
        .clk        (clk),
        .reset_n    (reset_n),
        .ic_va      (ic_va),
        .ic_valid   (ic_valid),
        .ic_din     (ic_din),
        .dc_va      (dc_va),
        .dc_valid   (dc_valid),
        .dc_we      (dc_we),
        .dc_byte_en (dc_byte_en),
        .dc_d_out   (dc_d_out),
        .dc_d_in    (dc_d_in)
    );

    // ---------------- program image load ----------------
    integer li;
    initial begin
        // zero-fill first so untouched RAM is deterministic (not x)
        for (li = 0; li < 65536; li = li + 1)
            u_mem.ram[li] = 8'h00;
        $readmemh(hexfile, u_mem.ram);
        $display("[TB] loaded program image: %0s", hexfile);
    end

    // ---------------- optional VCD ----------------
    initial begin
        if (vcdfile != "") begin
            $dumpfile(vcdfile);
            $dumpvars(0, vercore_tb);
        end
    end

    // ---------------- counters ----------------
    integer cycles;
    integer insn_count;
    integer write_count;
    integer mismatches;

    initial begin
        cycles      = 0;
        insn_count  = 0;
        write_count = 0;
        mismatches  = 0;
    end

    always @(posedge clk) begin
        if (reset_n) begin
            cycles = cycles + 1;
            if (insn_enter_ex)
                insn_count = insn_count + 1;
        end
    end

    // ---------------- Spike trace streaming compare ----------------
    integer tf;
    integer tf_ok;
    reg [1023:0] line;
    integer fpc, frd, fval;

    initial begin
        if (tracefile == "none") begin
            tf_ok = 0;
            $display("[TB] trace comparison disabled");
        end else begin
            tf = $fopen(tracefile, "r");
            if (tf == 0) begin
                $display("[TB] WARNING: cannot open trace file %0s", tracefile);
                tf_ok = 0;
            end else begin
                tf_ok = 1;
                $display("[TB] opened trace file: %0s", tracefile);
            end
        end
    end

    // Compare one DUT register-write event against the next trace line.
    // Trace line format: "<pc> <rd> <val>" (hex, no 0x prefix).
    task check_write;
        input [31:0] exp_pc;
        input [4:0]  exp_rd;
        input [31:0] exp_val;
        begin
            write_count = write_count + 1;
            if (tf_ok) begin
                if ($fgets(line, tf) == 0) begin
                    $display("[TB] ERROR: trace exhausted at write #%0d (pc=%08x x%0d=%08x)",
                             write_count, exp_pc, exp_rd, exp_val);
                    mismatches = mismatches + 1;
                end else begin
                    fpc = 0; frd = 0; fval = 0;
                    // $sscanf with %h on integer regs
                    if ($sscanf(line, "%h %h %h", fpc, frd, fval) != 3) begin
                        $display("[TB] ERROR: bad trace line: %0s", line);
                        mismatches = mismatches + 1;
                    end else if (frd != exp_rd || fval != exp_val || fpc != exp_pc) begin
                        $display("[TB] ERROR: write #%0d mismatch: DUT(pc=%08x x%0d=%08x) vs Spike(pc=%08x x%0d=%08x)",
                                 write_count, exp_pc, exp_rd, exp_val, fpc, frd, fval);
                        mismatches = mismatches + 1;
                    end
                end
            end
        end
    endtask

    // DUT register-write events (already gated: valid && rd!=0 && !stall)
    always @(posedge clk) begin
        if (reset_n && wb_reg_write)
            check_write(wb_pc, wb_rd, wb_data);
    end

    // ---------------- CoreMark timing markers ----------------
    // Benchmark programs store marker words to 0x14 immediately before and
    // after their timed region (see sw/coremark_port/cm_main.c). The TB
    // records cycle/instruction counts at those stores so the timed region
    // (and hence the CoreMark score) can be reported. Directed tests never
    // write 0x14, so this is inert for them.
    integer mark_start_cycles, mark_start_insns;
    integer mark_stop_cycles,  mark_stop_insns;
    reg     mark_started, mark_stopped;

    initial begin
        mark_started = 0; mark_stopped = 0;
        mark_start_cycles = 0; mark_start_insns = 0;
        mark_stop_cycles  = 0; mark_stop_insns  = 0;
    end

    always @(posedge clk) begin
        if (reset_n && dc_valid && dc_we && dc_va == 32'h0000_0014) begin
            if (dc_d_out == 32'h5354_4152) begin        // 'STAR'
                mark_started      = 1;
                mark_start_cycles = cycles;
                mark_start_insns  = insn_count;
            end else if (dc_d_out == 32'h5354_4F50) begin // 'STOP'
                mark_stopped     = 1;
                mark_stop_cycles = cycles;
                mark_stop_insns  = insn_count;
            end
        end
    end

    // Result words published by benchmarks at 0x18..0x24 (CoreMark CRCs)
    wire [31:0] crcw[3:0];
    assign crcw[0] = {u_mem.ram[32'h1b], u_mem.ram[32'h1a],
                      u_mem.ram[32'h19], u_mem.ram[32'h18]};
    assign crcw[1] = {u_mem.ram[32'h1f], u_mem.ram[32'h1e],
                      u_mem.ram[32'h1d], u_mem.ram[32'h1c]};
    assign crcw[2] = {u_mem.ram[32'h23], u_mem.ram[32'h22],
                      u_mem.ram[32'h21], u_mem.ram[32'h20]};
    assign crcw[3] = {u_mem.ram[32'h27], u_mem.ram[32'h26],
                      u_mem.ram[32'h25], u_mem.ram[32'h24]};

    task report_timed;
        begin
            if (mark_started && mark_stopped) begin
                $display("[TB] timed region: cycles=%0d insns=%0d CPI=%0.4f",
                         mark_stop_cycles - mark_start_cycles,
                         mark_stop_insns - mark_start_insns,
                         (mark_stop_insns != mark_start_insns) ?
                           ($itor(mark_stop_cycles - mark_start_cycles) /
                            $itor(mark_stop_insns - mark_start_insns)) : 0.0);
            end
            if (mark_started)
                $display("[TB] results: crc_list=%08x crc_matrix=%08x crc_state=%08x crc=%08x",
                         crcw[0], crcw[1], crcw[2], crcw[3]);
        end
    endtask

    // ---------------- completion detection ----------------
    wire [31:0] result_word = {u_mem.ram[32'h13], u_mem.ram[32'h12],
                               u_mem.ram[32'h11], u_mem.ram[32'h10]};

    reg finished = 0;

    always @(posedge clk) begin
        if (reset_n && !finished && cycles > 20) begin
            if (result_word == 32'h0000_0001) begin
                finished = 1;
                $display("[TB] ================================================");
                $display("[TB] RESULT: PASS");
                report_timed;
                $display("[TB] cycles=%0d insns=%0d writes=%0d CPI=%0.4f",
                         cycles, insn_count, write_count,
                         (insn_count != 0) ? ($itor(cycles) / $itor(insn_count)) : 0.0);
                $display("[TB] mismatches=%0d", mismatches);
                $display("[TB] ================================================");
                if (mismatches == 0) $finish;
                else                 $fatal(1, "trace mismatches detected");
            end else if (result_word == 32'h0000_BAAD) begin
                finished = 1;
                $display("[TB] ================================================");
                $display("[TB] RESULT: FAIL");
                report_timed;
                $display("[TB] cycles=%0d insns=%0d writes=%0d", cycles, insn_count, write_count);
                $display("[TB] mismatches=%0d", mismatches);
                $display("[TB] ================================================");
                $fatal(1, "program reported FAIL");
            end else if (result_word == 32'hDEAD_C0DE) begin
                finished = 1;
                $display("[TB] ================================================");
                $display("[TB] RESULT: DONE (magic)");
                report_timed;
                $display("[TB] cycles=%0d insns=%0d writes=%0d CPI=%0.4f",
                         cycles, insn_count, write_count,
                         (insn_count != 0) ? ($itor(cycles) / $itor(insn_count)) : 0.0);
                $display("[TB] mismatches=%0d", mismatches);
                $display("[TB] ================================================");
                if (mismatches == 0) $finish;
                else                 $fatal(1, "trace mismatches detected");
            end
        end
    end

    // ---------------- timeout ----------------
    initial begin
        #1; // wait for plusargs
        wait (reset_n === 1'b1);
        #((max_cycles) * 10);
        $display("[TB] TIMEOUT after %0d cycles (insns=%0d writes=%0d)",
                 cycles, insn_count, write_count);
        $fatal(1, "timeout");
    end

endmodule
