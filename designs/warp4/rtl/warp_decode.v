// Shared decode for the warp's supported RV32I subset and custom-0 controls.
module warp_decode (
    input wire [31:0] instr,
    output reg [3:0] kind,
    output reg [3:0] alu_op,
    output reg use_imm,
    output reg [31:0] imm
);
`include "warp_ops.vh"
`include "rv32_alu_ops.vh"

    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    wire [6:0] funct7 = instr[31:25];
    wire alternate_op = (funct7 == 7'h20);

    always @* begin
        kind = W_BAD;
        alu_op = ALU_ADD;
        use_imm = 1'b1;
        imm = {{20{instr[31]}}, instr[31:20]};
        case (opcode)
            7'h33, 7'h13: begin // OP, OP-IMM
                kind = W_ALU;
                use_imm = (opcode == 7'h13);
                case (funct3)
                    3'h0: alu_op = (!use_imm && alternate_op) ? ALU_SUB : ALU_ADD;
                    3'h1: alu_op = ALU_SLL;
                    3'h2: alu_op = ALU_SLT;
                    3'h3: alu_op = ALU_SLTU;
                    3'h4: alu_op = ALU_XOR;
                    3'h5: alu_op = alternate_op ? ALU_SRA : ALU_SRL;
                    3'h6: alu_op = ALU_OR;
                    3'h7: alu_op = ALU_AND;
                endcase
                // Reject unsupported encodings (including M/Zmmul).
                if (!use_imm && funct7 != 0 &&
                    !(alternate_op && (funct3 == 0 || funct3 == 5)))
                    kind = W_BAD;
                if (use_imm && (funct3 == 1 || funct3 == 5) && funct7 != 0 &&
                    !(alternate_op && funct3 == 5))
                    kind = W_BAD;
            end
            7'h37: begin // LUI
                kind = W_LUI;
                imm = {instr[31:12], 12'b0};
            end
            7'h03: if (funct3 == 3'h2) kind = W_LOAD; // LW
            7'h23: if (funct3 == 3'h2) begin // SW
                kind = W_STORE;
                imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            end
            7'h0b: case (funct3) // custom-0; reserved bits must be zero
                3'h0: if (instr[31:15] == 0) kind = W_LANE_ID;
                3'h1: if ({instr[31:24], instr[19:15], instr[11:7]} == 0)
                          kind = W_MASK;
                3'h2: if ({instr[31:15], instr[11:7]} == 0) kind = W_HALT;
                default: kind = W_BAD;
            endcase
            default: kind = W_BAD;
        endcase
    end
endmodule
