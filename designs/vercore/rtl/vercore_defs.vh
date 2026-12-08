// vercore_defs.vh - shared encodings for VerCore
// ALU operations
localparam [3:0] ALU_ADD   = 4'd0;
localparam [3:0] ALU_SUB   = 4'd1;
localparam [3:0] ALU_AND   = 4'd2;
localparam [3:0] ALU_OR    = 4'd3;
localparam [3:0] ALU_XOR   = 4'd4;
localparam [3:0] ALU_SLL   = 4'd5;
localparam [3:0] ALU_SRL   = 4'd6;
localparam [3:0] ALU_SRA   = 4'd7;
localparam [3:0] ALU_SLT   = 4'd8;
localparam [3:0] ALU_SLTU  = 4'd9;
localparam [3:0] ALU_AUIPC = 4'd10;
localparam [3:0] ALU_LUI   = 4'd11;

// Writeback source select
localparam [1:0] WB_SEL_ALU = 2'd0;  // ALU / mul result
localparam [1:0] WB_SEL_MEM = 2'd1;  // load data
localparam [1:0] WB_SEL_PC4 = 2'd2;  // pc_plus4 (JAL/JALR link)

// Opcodes (RV32I + ZMMUL under OP/funct7=0000001)
localparam [6:0] OPC_LUI    = 7'b0110111;
localparam [6:0] OPC_AUIPC  = 7'b0010111;
localparam [6:0] OPC_JAL    = 7'b1101111;
localparam [6:0] OPC_JALR   = 7'b1100111;
localparam [6:0] OPC_BRANCH = 7'b1100011;
localparam [6:0] OPC_LOAD   = 7'b0000011;
localparam [6:0] OPC_STORE  = 7'b0100011;
localparam [6:0] OPC_OPIMM  = 7'b0010011;
localparam [6:0] OPC_OP     = 7'b0110011;
localparam [6:0] OPC_FENCE  = 7'b0001111;

// Misc constants
localparam [31:0] RESET_PC = 32'h0000_2000;
