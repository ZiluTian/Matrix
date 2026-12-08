// One in-order, four-lane warp. One fetched instruction controls all lanes.
// The memory port serves one lane per cycle; the instruction stays resident
// until all four lane slots have been visited.
module warp_core (
    input wire clk,
    input wire reset_n,
    input wire start_i,
    output wire busy_o,
    output reg done_o,
    output reg fault_o,

    output wire instr_req_o,
    output wire [31:0] instr_addr_o,
    input wire instr_valid_i,
    input wire [31:0] instr_data_i,

    output wire mem_valid_o,
    output wire mem_write_o,
    output wire [31:0] mem_addr_o,
    output wire [31:0] mem_wdata_o,
    input wire [31:0] mem_rdata_i,
    input wire mem_fault_i
);
`include "warp_ops.vh"

    localparam [1:0] IDLE = 2'd0, FETCH = 2'd1, EXECUTE = 2'd2;
    reg [1:0] state_q;
    reg [31:0] pc_q, instr_q;
    reg [3:0] mask_q;
    reg [1:0] mem_lane_q;

    wire [3:0] kind, alu_op;
    wire use_imm;
    wire [31:0] imm;
    wire [4:0] rs1 = instr_q[19:15];
    wire [4:0] rs2 = instr_q[24:20];
    wire [4:0] rd = instr_q[11:7];
    wire is_memory = (kind == W_LOAD || kind == W_STORE);
    wire writes_lanes = (kind == W_ALU || kind == W_LUI || kind == W_LANE_ID);
    wire [31:0] lane_result [0:3];
    wire [31:0] lane_rs2 [0:3];

    warp_decode u_decode (
        .instr(instr_q), .kind(kind), .alu_op(alu_op), .use_imm(use_imm), .imm(imm)
    );

    assign busy_o = (state_q != IDLE);
    assign instr_req_o = (state_q == FETCH);
    assign instr_addr_o = pc_q;
    assign mem_valid_o = (state_q == EXECUTE) && is_memory && mask_q[mem_lane_q];
    assign mem_write_o = mem_valid_o && (kind == W_STORE);
    assign mem_addr_o = lane_result[mem_lane_q];
    assign mem_wdata_o = lane_rs2[mem_lane_q];

    genvar lane;
    generate for (lane = 0; lane < 4; lane = lane + 1) begin : lanes
        localparam [31:0] LANE_ID = lane;
        wire [31:0] a;
        wire [31:0] b = use_imm ? imm : lane_rs2[lane];
        wire load_write = mem_valid_o && !mem_fault_i && (kind == W_LOAD) &&
                          (mem_lane_q == lane);
        wire alu_write = (state_q == EXECUTE) && writes_lanes && mask_q[lane];
        wire [31:0] write_value = (kind == W_LOAD) ? mem_rdata_i :
                                  (kind == W_LANE_ID) ? LANE_ID :
                                  (kind == W_LUI) ? imm : lane_result[lane];

        regfile u_regs (
            .clk(clk), .reset_n(reset_n), .we3(load_write || alu_write),
            .wa3(rd), .wd3(write_value), .ra1(rs1), .rd1(a),
            .ra2(rs2), .rd2(lane_rs2[lane])
        );
        rv32_alu u_alu (.a(a), .b(b), .op(alu_op), .result(lane_result[lane]));
    end endgenerate

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q <= IDLE;
            pc_q <= 0;
            instr_q <= 0;
            mask_q <= 4'b1111;
            mem_lane_q <= 0;
            done_o <= 0;
            fault_o <= 0;
        end else begin
            case (state_q)
                IDLE: if (start_i) begin
                    pc_q <= 0;
                    mask_q <= 4'b1111;
                    done_o <= 0;
                    fault_o <= 0;
                    state_q <= FETCH;
                end
                FETCH: if (instr_valid_i) begin
                    instr_q <= instr_data_i;
                    mem_lane_q <= 0;
                    state_q <= EXECUTE;
                end
                EXECUTE: begin
                    if (kind == W_BAD || (mem_valid_o && mem_fault_i)) begin
                        done_o <= 1;
                        fault_o <= 1;
                        state_q <= IDLE;
                    end else if (kind == W_HALT) begin
                        done_o <= 1;
                        state_q <= IDLE;
                    end else if (is_memory && mem_lane_q != 2'd3) begin
                        mem_lane_q <= mem_lane_q + 2'd1;
                    end else begin
                        if (kind == W_MASK)
                            mask_q <= instr_q[23:20];
                        pc_q <= pc_q + 32'd4;
                        state_q <= FETCH;
                    end
                end
                default: state_q <= IDLE;
            endcase
        end
    end
endmodule
