// vercore.v - VerCore top level
//
// RV32I + ZMMUL, 5-stage in-order single-issue pipeline (IF, ID, EX, MEM, WB).
// All pipeline registers live here; stage modules are combinational.
//
// Stall/flush control (paper §3.2 proposal):
//   - mul stall:      EX holds a mul whose result is pending -> global stall
//                     (2 cycles per mul: multiplier is a 2-stage pipeline,
//                     latency 2, see riscv_zmmul_mul.v)
//                     (ALL pipeline regs + PC held; dc_valid/wb_reg_write gated)
//   - load-use stall: IF/ID + PC held, bubble into ID/EX, EX/MEM + MEM/WB advance
//   - taken branch/jump resolved in ID (non-stalled cycles only): PC <- target,
//                     IF/ID flushed (bubble)  => 1-cycle taken penalty
//
// Forwarding (all applied at ID; values latched into ID/EX):
//   distance 1: EX stage canonical result (ALU / mul / pc+4 for JAL*)
//   distance 2: MEM stage value (load data if load, else latched result)
//   distance 3: MEM/WB register wb_data ("WB bypass")
//   else:       regfile (async read)
//
// Trace/debug outputs expose u_vercore.wb_rd / .wb_reg_write / .wb_data
// (paper's TB signal names) plus wb_pc for order-accurate Spike comparison.
// wb_reg_write is the gated retirement event (valid && reg_write && rd!=0 &&
// !global_stall), matching the paper's "wb_reg_write gated by rd!=0".

module vercore (
    input  wire        clk,
    input  wire        reset_n,
    // instruction cache interface
    output wire [31:0] ic_va,
    output wire        ic_valid,
    input  wire [31:0] ic_din,
    // data cache interface
    output wire [31:0] dc_va,
    output wire        dc_valid,
    output wire        dc_we,
    output wire [3:0]  dc_byte_en,
    output wire [31:0] dc_d_out,
    input  wire [31:0] dc_d_in,
    // trace / debug
    output wire [4:0]  wb_rd,
    output wire        wb_reg_write,
    output wire [31:0] wb_data,
    output wire [31:0] wb_pc,
    // debug: high on cycles where a valid instruction is captured into EX
    // (counted by the TB as committed-instruction progress; no traps exist,
    // so every instruction entering EX eventually commits)
    output wire        insn_enter_ex
);
`include "vercore_defs.vh"

    // ==================================================================
    // IF stage
    // ==================================================================
    reg  [31:0] pc_q;
    wire [31:0] pc_plus4_f;

    if_stage u_stage_if (
        .pc_f       (pc_q),
        .reset_n    (reset_n),
        .pc_plus4_f (pc_plus4_f),
        .ic_va      (ic_va),
        .ic_valid   (ic_valid)
    );

    // ==================================================================
    // IF/ID pipeline register
    // ==================================================================
    reg        valid_id_r;
    reg [31:0] pc_id_r;
    reg [31:0] instr_id_r;
    reg [31:0] pc_plus4_id_r;

    // ==================================================================
    // Register file + operand forwarding network
    // ==================================================================
    wire [4:0]  id_rs1, id_rs2, id_rd;
    wire [31:0] rf_rd1, rf_rd2;
    wire [31:0] rs1_val_fwd, rs2_val_fwd;
    wire        reg_write_en;

    // ==================================================================
    // ID stage (combinational decode; early branch resolution)
    // ==================================================================
    wire [31:0] id_imm;
    wire [3:0]  id_alu_op;
    wire        id_reg_write, id_mem_read, id_mem_write, id_alu_src, id_mul_en;
    wire [1:0]  id_wb_sel, id_mul_op;
    wire [2:0]  id_funct3;
    wire        id_redirect;
    wire [31:0] id_redirect_target;
    wire        load_use_stall;

    // ==================================================================
    // ID/EX pipeline register
    // ==================================================================
    reg        valid_idex;
    reg [31:0] pc_idex;
    reg [31:0] pc4_idex;
    reg [31:0] rs1v_idex;
    reg [31:0] rs2v_idex;
    reg [4:0]  rs1_idex;
    reg [4:0]  rs2_idex;
    reg [4:0]  rd_idex;
    reg [31:0] imm_idex;
    reg        regw_idex;
    reg        memr_idex;
    reg        memw_idex;
    reg [1:0]  wbsel_idex;
    reg [3:0]  aluop_idex;
    reg        alusrc_idex;
    reg        mulen_idex;
    reg [1:0]  mulop_idex;
    reg [2:0]  f3_idex;

    // ==================================================================
    // EX stage (combinational ALU + mul result selection)
    // ==================================================================
    wire [31:0] ex_alu_result;
    wire        mul_start;
    wire        mul_out_ready;
    wire [31:0] mul_a;
    wire [31:0] mul_b;
    wire        mul_out_valid;
    wire [31:0] mul_result;

    // ==================================================================
    // EX/MEM pipeline register
    // ==================================================================
    reg        valid_exmem;
    reg [31:0] alur_exmem;
    reg [31:0] stdata_exmem;
    reg [4:0]  rd_exmem;
    reg [2:0]  f3_exmem;
    reg        regw_exmem;
    reg        memr_exmem;
    reg        memw_exmem;
    reg [1:0]  wbsel_exmem;
    reg [31:0] pc_exmem;

    // ==================================================================
    // MEM stage (combinational dc drive + load extract + wb select)
    // ==================================================================
    wire [31:0] mem_fwd_value;
    wire [31:0] mem_wb_data;

    // ==================================================================
    // MEM/WB pipeline register
    // ==================================================================
    reg        valid_memwb;
    reg [31:0] wbdata_memwb;
    reg [4:0]  rd_memwb;
    reg        regw_memwb;
    reg [31:0] pc_memwb;

    // ==================================================================
    // Hazard / stall control
    // ==================================================================
    wire mul_stall    = valid_idex && mulen_idex && !mul_out_valid;
    wire global_stall = mul_stall;
    wire stall_lu     = load_use_stall;
    wire stall_any    = global_stall || stall_lu;
    wire redirect     = id_redirect && !stall_any;

    // ==================================================================
    // PC register: reset -> stall hold -> redirect -> pc+4
    // ==================================================================
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            pc_q <= RESET_PC;
        else if (stall_any)
            pc_q <= pc_q;
        else if (redirect)
            pc_q <= id_redirect_target;
        else
            pc_q <= pc_plus4_f;
    end

    // ==================================================================
    // IF/ID register: hold on any stall, bubble on redirect (flush)
    // ==================================================================
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            valid_id_r    <= 1'b0;
            pc_id_r       <= 32'b0;
            instr_id_r    <= 32'b0;
            pc_plus4_id_r <= 32'b0;
        end else if (stall_any) begin
            ; // hold
        end else if (redirect) begin
            valid_id_r    <= 1'b0;
            pc_id_r       <= 32'b0;
            instr_id_r    <= 32'b0;
            pc_plus4_id_r <= 32'b0;
        end else begin
            valid_id_r    <= 1'b1;
            pc_id_r       <= pc_q;
            instr_id_r    <= ic_din;
            pc_plus4_id_r <= pc_plus4_f;
        end
    end

    // ==================================================================
    // Register file (flip-flop based; async reads, sync write)
    // ==================================================================
    regfile u_regfile (
        .clk     (clk),
        .reset_n (reset_n),
        .we3     (reg_write_en),
        .wa3     (wb_rd),
        .wd3     (wbdata_memwb),
        .ra1     (id_rs1),
        .rd1     (rf_rd1),
        .ra2     (id_rs2),
        .rd2     (rf_rd2)
    );

    // ==================================================================
    // Forwarding network (distance 1: EX, 2: MEM, 3: WB bypass)
    // ==================================================================
    wire fwd_ex_r1  = valid_idex && regw_idex && !memr_idex &&
                      (rd_idex == id_rs1) && (id_rs1 != 5'd0);
    wire fwd_ex_r2  = valid_idex && regw_idex && !memr_idex &&
                      (rd_idex == id_rs2) && (id_rs2 != 5'd0);
    wire fwd_mem_r1 = valid_exmem && regw_exmem &&
                      (rd_exmem == id_rs1) && (id_rs1 != 5'd0);
    wire fwd_mem_r2 = valid_exmem && regw_exmem &&
                      (rd_exmem == id_rs2) && (id_rs2 != 5'd0);
    wire fwd_wb_r1  = valid_memwb && regw_memwb &&
                      (rd_memwb == id_rs1) && (id_rs1 != 5'd0);
    wire fwd_wb_r2  = valid_memwb && regw_memwb &&
                      (rd_memwb == id_rs2) && (id_rs2 != 5'd0);

    assign rs1_val_fwd = fwd_ex_r1  ? ex_alu_result  :
                         fwd_mem_r1 ? mem_fwd_value  :
                         fwd_wb_r1  ? wbdata_memwb   :
                         rf_rd1;
    assign rs2_val_fwd = fwd_ex_r2  ? ex_alu_result  :
                         fwd_mem_r2 ? mem_fwd_value  :
                         fwd_wb_r2  ? wbdata_memwb   :
                         rf_rd2;

    // ==================================================================
    // ID stage instance
    // ==================================================================
    id_stage u_stage_id (
        .instr_id          (instr_id_r),
        .pc_id             (pc_id_r),
        .valid_id          (valid_id_r),
        .rs1_val           (rs1_val_fwd),
        .rs2_val           (rs2_val_fwd),
        .id_ex_valid       (valid_idex),
        .id_ex_reg_write   (regw_idex),
        .id_ex_mem_read    (memr_idex),
        .id_ex_rd          (rd_idex),
        .rs1_o             (id_rs1),
        .rs2_o             (id_rs2),
        .rd_o              (id_rd),
        .imm_o             (id_imm),
        .reg_write_o       (id_reg_write),
        .mem_read_o        (id_mem_read),
        .mem_write_o       (id_mem_write),
        .wb_sel_o          (id_wb_sel),
        .alu_op_o          (id_alu_op),
        .alu_src_o         (id_alu_src),
        .mul_en_o          (id_mul_en),
        .mul_op_o          (id_mul_op),
        .funct3_o          (id_funct3),
        .funct7_o          (),
        .redirect_o        (id_redirect),
        .redirect_target_o (id_redirect_target),
        .load_use_stall_o  (load_use_stall)
    );

    // ==================================================================
    // ID/EX register: hold on global (mul) stall, bubble on load-use stall
    // ==================================================================
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            valid_idex <= 1'b0;
            pc_idex    <= 32'b0;
            pc4_idex   <= 32'b0;
            rs1v_idex  <= 32'b0;
            rs2v_idex  <= 32'b0;
            rs1_idex   <= 5'b0;
            rs2_idex   <= 5'b0;
            rd_idex    <= 5'b0;
            imm_idex   <= 32'b0;
            regw_idex  <= 1'b0;
            memr_idex  <= 1'b0;
            memw_idex  <= 1'b0;
            wbsel_idex <= 2'b0;
            aluop_idex <= 4'b0;
            alusrc_idex<= 1'b0;
            mulen_idex <= 1'b0;
            mulop_idex <= 2'b0;
            f3_idex    <= 3'b0;
        end else if (global_stall) begin
            ; // hold everything (mul stall)
        end else if (stall_lu) begin
            valid_idex <= 1'b0;   // bubble
            pc_idex    <= 32'b0;
            pc4_idex   <= 32'b0;
            rs1v_idex  <= 32'b0;
            rs2v_idex  <= 32'b0;
            rs1_idex   <= 5'b0;
            rs2_idex   <= 5'b0;
            rd_idex    <= 5'b0;
            imm_idex   <= 32'b0;
            regw_idex  <= 1'b0;
            memr_idex  <= 1'b0;
            memw_idex  <= 1'b0;
            wbsel_idex <= 2'b0;
            aluop_idex <= 4'b0;
            alusrc_idex<= 1'b0;
            mulen_idex <= 1'b0;
            mulop_idex <= 2'b0;
            f3_idex    <= 3'b0;
        end else begin
            valid_idex <= valid_id_r;
            pc_idex    <= pc_id_r;
            pc4_idex   <= pc_plus4_id_r;
            rs1v_idex  <= rs1_val_fwd;
            rs2v_idex  <= rs2_val_fwd;
            rs1_idex   <= id_rs1;
            rs2_idex   <= id_rs2;
            rd_idex    <= id_rd;
            imm_idex   <= id_imm;
            regw_idex  <= id_reg_write;
            memr_idex  <= id_mem_read;
            memw_idex  <= id_mem_write;
            wbsel_idex <= id_wb_sel;
            aluop_idex <= id_alu_op;
            alusrc_idex<= id_alu_src;
            mulen_idex <= id_mul_en;
            mulop_idex <= id_mul_op;
            f3_idex    <= id_funct3;
        end
    end

    // ==================================================================
    // EX stage instance + ZMMUL multiplier
    // ==================================================================
    ex_stage u_stage_ex (
        .pc_ex         (pc_idex),
        .pc_plus4_ex   (pc4_idex),
        .rs1_val       (rs1v_idex),
        .rs2_val       (rs2v_idex),
        .imm           (imm_idex),
        .alu_op        (aluop_idex),
        .alu_src       (alusrc_idex),
        .wb_sel        (wbsel_idex),
        .mul_en        (mulen_idex),
        .mul_op        (mulop_idex),
        .valid_ex      (valid_idex),
        .mul_start     (mul_start),
        .mul_out_ready (mul_out_ready),
        .mul_result    (mul_result),
        .mul_out_valid (mul_out_valid),
        .alu_result    (ex_alu_result),
        .mul_a         (mul_a),
        .mul_b         (mul_b)
    );

    riscv_zmmul_mul u_mul (
        .clk           (clk),
        .reset_n       (reset_n),
        .mul_start     (mul_start),
        .mul_opa       (mul_a),
        .mul_opb       (mul_b),
        .mul_op        (mulop_idex),
        .mul_out_valid (mul_out_valid),
        .mul_out_ready (mul_out_ready),
        .mul_result    (mul_result)
    );

    // ==================================================================
    // EX/MEM register
    // ==================================================================
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            valid_exmem <= 1'b0;
            alur_exmem  <= 32'b0;
            stdata_exmem<= 32'b0;
            rd_exmem    <= 5'b0;
            f3_exmem    <= 3'b0;
            regw_exmem  <= 1'b0;
            memr_exmem  <= 1'b0;
            memw_exmem  <= 1'b0;
            wbsel_exmem <= 2'b0;
            pc_exmem    <= 32'b0;
        end else if (global_stall) begin
            ; // hold (mul stall)
        end else begin
            valid_exmem <= valid_idex;
            alur_exmem  <= ex_alu_result;
            stdata_exmem<= rs2v_idex;
            rd_exmem    <= rd_idex;
            f3_exmem    <= f3_idex;
            regw_exmem  <= regw_idex;
            memr_exmem  <= memr_idex;
            memw_exmem  <= memw_idex;
            wbsel_exmem <= wbsel_idex;
            pc_exmem    <= pc_idex;
        end
    end

    // ==================================================================
    // MEM stage instance
    // ==================================================================
    mem_stage u_stage_mem (
        .alu_result   (alur_exmem),
        .store_data   (stdata_exmem),
        .funct3       (f3_exmem),
        .mem_read     (memr_exmem),
        .mem_write    (memw_exmem),
        .wb_sel       (wbsel_exmem),
        .valid_mem    (valid_exmem),
        .global_stall (global_stall),
        .dc_va        (dc_va),
        .dc_valid     (dc_valid),
        .dc_we        (dc_we),
        .dc_byte_en   (dc_byte_en),
        .dc_d_out     (dc_d_out),
        .dc_d_in      (dc_d_in),
        .mem_fwd_value(mem_fwd_value),
        .wb_data      (mem_wb_data)
    );

    // ==================================================================
    // MEM/WB register
    // ==================================================================
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            valid_memwb  <= 1'b0;
            wbdata_memwb <= 32'b0;
            rd_memwb     <= 5'b0;
            regw_memwb   <= 1'b0;
            pc_memwb     <= 32'b0;
        end else if (global_stall) begin
            ; // hold (mul stall)
        end else begin
            valid_memwb  <= valid_exmem;
            wbdata_memwb <= mem_wb_data;
            rd_memwb     <= rd_exmem;
            regw_memwb   <= regw_exmem;
            pc_memwb     <= pc_exmem;
        end
    end

    // ==================================================================
    // WB stage instance + trace outputs
    // ==================================================================
    wb_stage u_stage_wb (
        .valid_wb     (valid_memwb),
        .wb_rd        (rd_memwb),
        .wb_reg_write (regw_memwb),
        .global_stall (global_stall),
        .reg_write_en (reg_write_en)
    );

    assign wb_rd        = rd_memwb;
    assign wb_reg_write = reg_write_en;   // gated retirement event
    assign wb_data      = wbdata_memwb;
    assign wb_pc        = pc_memwb;

    // instruction capture event: ID/EX loads a valid instruction this edge
    assign insn_enter_ex = reset_n && valid_id_r && !global_stall && !stall_lu;

endmodule
