// id_stage.v - VerCore ID stage (combinational)
//
// Decode + immediate generation + register-file operand capture.
// Branch/JAL/JALR are resolved HERE (early branch resolution, paper §4.2:
// "early branch resolution whenever possible"), driving PC redirect with a
// 1-cycle taken penalty via IF/ID flush.
//
// Operands rs1_val/rs2_val arrive already forwarded (EX > MEM > WB > regfile;
// forwarding network lives in vercore.v). x0 always reads 0 from regfile.
//
// Also performs load-use hazard detection against the instruction in EX
// (id_ex_* inputs from the ID/EX pipeline register).

module id_stage (
    // from IF/ID pipeline register
    input  wire [31:0] instr_id,
    input  wire [31:0] pc_id,
    input  wire        valid_id,
    // forwarded operands (EX/MEM/WB forwarding applied in vercore)
    input  wire [31:0] rs1_val,
    input  wire [31:0] rs2_val,
    // instruction currently in EX (for load-use detection)
    input  wire        id_ex_valid,
    input  wire        id_ex_reg_write,
    input  wire        id_ex_mem_read,
    input  wire [4:0]  id_ex_rd,
    // to ID/EX pipeline register
    output wire [4:0]  rs1_o,
    output wire [4:0]  rs2_o,
    output wire [4:0]  rd_o,
    output wire [31:0] imm_o,
    output wire        reg_write_o,
    output wire        mem_read_o,
    output wire        mem_write_o,
    output wire [1:0]  wb_sel_o,
    output wire [3:0]  alu_op_o,
    output wire        alu_src_o,
    output wire        mul_en_o,
    output wire [1:0]  mul_op_o,
    output wire [2:0]  funct3_o,
    output wire [6:0]  funct7_o,
    // ID-resolved branch/jump redirect
    output wire        redirect_o,
    output wire [31:0] redirect_target_o,
    // hazard
    output wire        load_use_stall_o
);
`include "vercore_defs.vh"

    wire [6:0] opcode = instr_id[6:0];
    wire [2:0] funct3 = instr_id[14:12];
    wire [6:0] funct7 = instr_id[31:25];
    wire [4:0] rs1    = instr_id[19:15];
    wire [4:0] rs2    = instr_id[24:20];
    wire [4:0] rd     = instr_id[11:7];

    // ---------------- immediates ----------------
    wire [31:0] imm_i = {{20{instr_id[31]}}, instr_id[31:20]};
    wire [31:0] imm_s = {{20{instr_id[31]}}, instr_id[31], instr_id[30:25], instr_id[11:7]};
    wire [31:0] imm_b = {{19{instr_id[31]}}, instr_id[31], instr_id[7],
                         instr_id[30:25], instr_id[11:8], 1'b0};
    wire [31:0] imm_u = {instr_id[31:12], 12'b0};
    wire [31:0] imm_j = {{11{instr_id[31]}}, instr_id[31], instr_id[19:12],
                         instr_id[20], instr_id[30:21], 1'b0};

    // ---------------- branch compare (on forwarded operands) ----------------
    reg branch_taken_c;
    always @* begin
        case (funct3)
            3'b000:  branch_taken_c = (rs1_val == rs2_val);                 // BEQ
            3'b001:  branch_taken_c = (rs1_val != rs2_val);                 // BNE
            3'b100:  branch_taken_c = ($signed(rs1_val) < $signed(rs2_val));   // BLT
            3'b101:  branch_taken_c = ($signed(rs1_val) >= $signed(rs2_val)); // BGE
            3'b110:  branch_taken_c = (rs1_val < rs2_val);                  // BLTU
            3'b111:  branch_taken_c = (rs1_val >= rs2_val);                 // BGEU
            default: branch_taken_c = 1'b0;
        endcase
    end

    // ---------------- main decode ----------------
    reg [3:0]  alu_op_c;
    reg        reg_write_c, mem_read_c, mem_write_c, alu_src_c, mul_en_c;
    reg [1:0]  wb_sel_c, mul_op_c;
    reg [31:0] imm_c;
    reg        redirect_c;
    reg [31:0] target_c;

    always @* begin
        // defaults: bubble / no side effects
        alu_op_c    = ALU_ADD;
        reg_write_c = 1'b0;
        mem_read_c  = 1'b0;
        mem_write_c = 1'b0;
        alu_src_c   = 1'b0;
        mul_en_c    = 1'b0;
        wb_sel_c    = WB_SEL_ALU;
        mul_op_c    = 2'b00;
        imm_c       = 32'b0;
        redirect_c  = 1'b0;
        target_c    = 32'b0;

        if (valid_id) begin
            case (opcode)
                OPC_LUI: begin
                    reg_write_c = 1'b1;
                    alu_op_c    = ALU_LUI;
                    imm_c       = imm_u;
                end
                OPC_AUIPC: begin
                    reg_write_c = 1'b1;
                    alu_op_c    = ALU_AUIPC;
                    imm_c       = imm_u;
                end
                OPC_JAL: begin
                    reg_write_c = 1'b1;
                    wb_sel_c    = WB_SEL_PC4;
                    imm_c       = imm_j;
                    redirect_c  = 1'b1;
                    target_c    = pc_id + imm_j;
                end
                OPC_JALR: begin
                    if (funct3 == 3'b000) begin
                        reg_write_c = 1'b1;
                        wb_sel_c    = WB_SEL_PC4;
                        imm_c       = imm_i;
                        redirect_c  = 1'b1;
                        target_c    = (rs1_val + imm_i) & 32'hFFFF_FFFE;
                    end
                    // other funct3 values: reserved -> NOP
                end
                OPC_BRANCH: begin
                    // branch creates no side effects: bubbles into ID/EX.
                    // Only PC redirect happens (if taken).
                    redirect_c = branch_taken_c;
                    target_c   = pc_id + imm_b;
                end
                OPC_LOAD: begin
                    reg_write_c = 1'b1;
                    mem_read_c  = 1'b1;
                    wb_sel_c    = WB_SEL_MEM;
                    alu_op_c    = ALU_ADD;   // address = rs1 + imm
                    alu_src_c   = 1'b1;
                    imm_c       = imm_i;
                end
                OPC_STORE: begin
                    mem_write_c = 1'b1;
                    alu_op_c    = ALU_ADD;   // address = rs1 + imm
                    alu_src_c   = 1'b1;
                    imm_c       = imm_s;
                end
                OPC_OPIMM: begin
                    reg_write_c = 1'b1;
                    alu_src_c   = 1'b1;
                    imm_c       = imm_i;
                    case (funct3)
                        3'b000:  alu_op_c = ALU_ADD;
                        3'b001:  alu_op_c = ALU_SLL;
                        3'b010:  alu_op_c = ALU_SLT;
                        3'b011:  alu_op_c = ALU_SLTU;
                        3'b100:  alu_op_c = ALU_XOR;
                        3'b101:  alu_op_c = instr_id[30] ? ALU_SRA : ALU_SRL;
                        3'b110:  alu_op_c = ALU_OR;
                        default: alu_op_c = ALU_AND;  // 3'b111
                    endcase
                end
                OPC_OP: begin
                    reg_write_c = 1'b1;
                    if (funct7 == 7'b0000001) begin
                        // ---- ZMMUL ----
                        // funct3: 000=mul 001=mulh 010=mulhsu 011=mulhu
                        // (100..111 are the M-extension div/rem ops, NOT
                        //  implemented by VerCore; treat as NOP.)
                        case (funct3)
                            3'b000: begin mul_en_c = 1'b1; mul_op_c = 2'b00; end // mul
                            3'b001: begin mul_en_c = 1'b1; mul_op_c = 2'b01; end // mulh
                            3'b010: begin mul_en_c = 1'b1; mul_op_c = 2'b10; end // mulhsu
                            3'b011: begin mul_en_c = 1'b1; mul_op_c = 2'b11; end // mulhu
                            default: ; // div/rem/reserved -> NOP
                        endcase
                        if (!mul_en_c) begin
                            // reserved funct7=0000001 encodings: treat as NOP
                            reg_write_c = 1'b0;
                        end
                    end else begin
                        case (funct3)
                            3'b000:  alu_op_c = instr_id[30] ? ALU_SUB : ALU_ADD;
                            3'b001:  alu_op_c = ALU_SLL;
                            3'b010:  alu_op_c = ALU_SLT;
                            3'b011:  alu_op_c = ALU_SLTU;
                            3'b100:  alu_op_c = ALU_XOR;
                            3'b101:  alu_op_c = instr_id[30] ? ALU_SRA : ALU_SRL;
                            3'b110:  alu_op_c = ALU_OR;
                            default: alu_op_c = ALU_AND;  // 3'b111
                        endcase
                    end
                end
                OPC_FENCE: begin
                    // treated as NOP (no side effects)
                end
                default: begin
                    // unknown opcode: NOP (no side effects)
                end
            endcase
        end
    end

    // ---------------- load-use hazard detection ----------------
    // Stall when the ID instruction reads an operand produced by a LOAD in EX.
    wire reads_rs1_c = (opcode == OPC_LOAD)  || (opcode == OPC_STORE) ||
                       (opcode == OPC_OP)    || (opcode == OPC_OPIMM) ||
                       (opcode == OPC_BRANCH)|| (opcode == OPC_JALR);
    wire reads_rs2_c = (opcode == OPC_STORE) || (opcode == OPC_OP)    ||
                       (opcode == OPC_BRANCH);

    wire rs1_dep = reads_rs1_c && (rs1 != 5'd0) && (rs1 == id_ex_rd);
    wire rs2_dep = reads_rs2_c && (rs2 != 5'd0) && (rs2 == id_ex_rd);

    assign load_use_stall_o = valid_id && id_ex_valid && id_ex_reg_write &&
                              id_ex_mem_read && (rs1_dep || rs2_dep);

    // ---------------- outputs ----------------
    assign rs1_o           = rs1;
    assign rs2_o           = rs2;
    assign rd_o            = rd;
    assign imm_o           = imm_c;
    assign reg_write_o     = reg_write_c;
    assign mem_read_o      = mem_read_c;
    assign mem_write_o     = mem_write_c;
    assign wb_sel_o        = wb_sel_c;
    assign alu_op_o        = alu_op_c;
    assign alu_src_o       = alu_src_c;
    assign mul_en_o        = mul_en_c;
    assign mul_op_o        = mul_op_c;
    assign funct3_o        = funct3;
    assign funct7_o        = funct7;
    assign redirect_o      = redirect_c;
    assign redirect_target_o = target_c;

endmodule
