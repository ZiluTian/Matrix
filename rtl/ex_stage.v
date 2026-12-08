// ex_stage.v - VerCore EX stage (combinational)
//
// ALU + ZMMUL result selection. Operands arrive fully forwarded via the ID/EX
// register (rs1_val/rs2_val). alu_result is the CANONICAL result value of the
// instruction in EX:
//   - normal ops:   ALU result
//   - mul ops:      multiplier result (when mul_out_valid; 0 while pending,
//                   which also keeps forwarding free of x's during the stall)
//   - JAL/JALR:     pc_plus4 (link value) - so all forwarding sources and
//                   writeback see a consistent value
//
// ZMMUL handshake (paper §3.2): mul_start pulses when a mul enters EX and the
// unit is idle; the pipeline global-stalls until mul_out_valid; then the result
// is consumed and mul_out_ready clears the unit.
module ex_stage (
    input  wire [31:0] pc_ex,
    input  wire [31:0] pc_plus4_ex,
    input  wire [31:0] rs1_val,
    input  wire [31:0] rs2_val,
    input  wire [31:0] imm,
    input  wire [3:0]  alu_op,
    input  wire        alu_src,
    input  wire [1:0]  wb_sel,
    input  wire        mul_en,
    input  wire [1:0]  mul_op,
    input  wire        valid_ex,
    // multiplier handshake
    output wire        mul_start,
    output wire        mul_out_ready,
    input  wire [31:0] mul_result,
    input  wire        mul_out_valid,
    // result
    output wire [31:0] alu_result,
    output wire [31:0] mul_a,
    output wire [31:0] mul_b
);
`include "vercore_defs.vh"

    // Operand B: register or immediate
    wire [31:0] opb       = alu_src ? imm : rs2_val;
    // Shift amount: OP-IMM shifts (slli/srli/srai) encode it in imm;
    // OP shifts (sll/srl/sra) take it from rs2. Both masked to 5 bits
    // (RV32). Unused by non-shift ops.
    wire [4:0]  shift_amt = alu_src ? imm[4:0] : rs2_val[4:0];

    reg [31:0] alu_res_c;
    always @* begin
        case (alu_op)
            ALU_ADD:   alu_res_c = rs1_val + opb;
            ALU_SUB:   alu_res_c = rs1_val - opb;
            ALU_AND:   alu_res_c = rs1_val & opb;
            ALU_OR:    alu_res_c = rs1_val | opb;
            ALU_XOR:   alu_res_c = rs1_val ^ opb;
            ALU_SLL:   alu_res_c = rs1_val << shift_amt;
            ALU_SRL:   alu_res_c = rs1_val >> shift_amt;
            ALU_SRA:   alu_res_c = $signed(rs1_val) >>> shift_amt;
            ALU_SLT:   alu_res_c = {31'b0, $signed(rs1_val) < $signed(opb)};
            ALU_SLTU:  alu_res_c = {31'b0, rs1_val < opb};
            ALU_AUIPC: alu_res_c = pc_ex + imm;
            ALU_LUI:   alu_res_c = imm;
            default:   alu_res_c = 32'b0;
        endcase
    end

    // Multiplier interface
    assign mul_start     = valid_ex && mul_en && !mul_out_valid;
    assign mul_out_ready = valid_ex && mul_en &&  mul_out_valid;
    assign mul_a         = rs1_val;
    assign mul_b         = rs2_val;

    // Canonical result value
    assign alu_result = !valid_ex              ? 32'b0 :
                        mul_en                 ? (mul_out_valid ? mul_result : 32'b0) :
                        (wb_sel == WB_SEL_PC4) ? pc_plus4_ex :
                        alu_res_c;

endmodule
