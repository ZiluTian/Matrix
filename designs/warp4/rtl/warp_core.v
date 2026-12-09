// One in-order, four-lane warp. One fetched instruction controls all lanes.
// Memory instructions may visit lanes one at a time or send the pending
// lanes to a vector memory unit. The instruction stays resident until done.
module warp_core #(
    parameter [31:0] ENTRY_PC = 32'd0,
    parameter ENABLE_DIVERGENCE = 0,
    parameter PARALLEL_MEMORY = 0
) (
    input wire clk,
    input wire reset_n,
    input wire start_i,
    output wire busy_o,
    output reg done_o,
    output reg fault_o,
    output wire issue_req_o,
    input wire issue_grant_i,

    output wire instr_req_o,
    output wire [31:0] instr_addr_o,
    input wire instr_valid_i,
    input wire [31:0] instr_data_i,

    output wire mem_valid_o,
    output wire mem_write_o,
    output wire [31:0] mem_addr_o,
    output wire [31:0] mem_wdata_o,
    input wire [31:0] mem_rdata_i,
    input wire mem_fault_i,

    output wire vector_req_o, vector_write_o,
    output wire [3:0] vector_pending_o,
    output wire [127:0] vector_addr_o, vector_wdata_o,
    input wire [3:0] vector_served_i,
    input wire [127:0] vector_rdata_i,
    input wire vector_fault_i
);
`include "warp_ops.vh"

    localparam [1:0] IDLE = 2'd0, FETCH = 2'd1, EXECUTE = 2'd2;
    reg [1:0] state_q;
    reg [31:0] pc_q, instr_q;
    reg [3:0] mask_q;
    reg [1:0] mem_lane_q;
    reg [3:0] pending_lanes_q;
    // A single pending split per warp. Finish the taken path first, then
    // run the saved fallthrough path and restore the original active mask.
    localparam [1:0] NO_SPLIT = 0, TAKEN_PATH = 1, FALLTHROUGH_PATH = 2;
    reg [1:0] split_q;
    reg [3:0] saved_mask_q, deferred_mask_q;
    reg [31:0] deferred_pc_q, join_pc_q;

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
    wire [3:0] lane_equal;
    wire is_branch = ENABLE_DIVERGENCE && (instr_q[6:0] == 7'h63) &&
                     (instr_q[14:12] == 3'd0 || instr_q[14:12] == 3'd1);
    // Custom-0 funct3=3: signed PC-relative immediate in [31:20].
    wire is_join = ENABLE_DIVERGENCE && (instr_q[14:12] == 3'd3) &&
                   (instr_q[6:0] == 7'h0b) && ({rs1, rd} == 10'd0);
    wire [31:0] branch_offset = {{19{instr_q[31]}}, instr_q[31], instr_q[7],
                                 instr_q[30:25], instr_q[11:8], 1'b0};
    wire [31:0] branch_target = pc_q + branch_offset;
    wire [31:0] join_target = pc_q + imm;
    wire [3:0] taken_mask = mask_q & (instr_q[12] ? ~lane_equal : lane_equal);
    wire [3:0] fallthrough_mask = mask_q & ~taken_mask;
    wire divergent = (taken_mask != 0) && (fallthrough_mask != 0);
    wire branch_fault = is_branch && ((taken_mask != 0 && branch_target[1:0] != 0) ||
                                         (divergent && split_q != NO_SPLIT));
    wire join_fault = is_join && (join_target[1:0] != 0 ||
                                  (split_q == FALLTHROUGH_PATH && join_target != join_pc_q));
    wire split_control_fault = (split_q != NO_SPLIT) && (kind == W_HALT || kind == W_MASK);
    wire executing = issue_req_o && issue_grant_i;
    wire [3:0] remaining_lanes = pending_lanes_q & ~vector_served_i;

    warp_decode u_decode (
        .instr(instr_q), .kind(kind), .alu_op(alu_op), .use_imm(use_imm), .imm(imm)
    );

    assign busy_o = (state_q != IDLE);
    assign instr_req_o = (state_q == FETCH);
    assign instr_addr_o = pc_q;
    assign issue_req_o = (state_q == EXECUTE);
    assign mem_valid_o = !PARALLEL_MEMORY && executing && is_memory && mask_q[mem_lane_q];
    assign mem_write_o = mem_valid_o && (kind == W_STORE);
    assign mem_addr_o = lane_result[mem_lane_q];
    assign mem_wdata_o = lane_rs2[mem_lane_q];
    assign vector_req_o = PARALLEL_MEMORY && issue_req_o && is_memory;
    assign vector_write_o = (kind == W_STORE);
    assign vector_pending_o = pending_lanes_q;

    genvar lane;
    generate for (lane = 0; lane < 4; lane = lane + 1) begin : lanes
        localparam [31:0] LANE_ID = lane;
        wire [31:0] a;
        wire [31:0] b = use_imm ? imm : lane_rs2[lane];
        wire load_write = (kind == W_LOAD) &&
                          (PARALLEL_MEMORY ?
                           (executing && !vector_fault_i &&
                            pending_lanes_q[lane] && vector_served_i[lane]) :
                           (mem_valid_o && !mem_fault_i && mem_lane_q == lane));
        wire alu_write = executing && writes_lanes && mask_q[lane];
        wire [31:0] load_data = PARALLEL_MEMORY ? vector_rdata_i[32*lane +: 32] :
                                mem_rdata_i;
        wire [31:0] write_value = (kind == W_LOAD) ? load_data :
                                  (kind == W_LANE_ID) ? LANE_ID :
                                  (kind == W_LUI) ? imm : lane_result[lane];

        regfile u_regs (
            .clk(clk), .reset_n(reset_n), .we3(load_write || alu_write),
            .wa3(rd), .wd3(write_value), .ra1(rs1), .rd1(a),
            .ra2(rs2), .rd2(lane_rs2[lane])
        );
        rv32_alu u_alu (.a(a), .b(b), .op(alu_op), .result(lane_result[lane]));
        assign lane_equal[lane] = (a == lane_rs2[lane]);
        assign vector_addr_o[32*lane +: 32] = lane_result[lane];
        assign vector_wdata_o[32*lane +: 32] = lane_rs2[lane];
    end endgenerate

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q <= IDLE;
            pc_q <= 0;
            instr_q <= 0;
            mask_q <= 4'b1111;
            mem_lane_q <= 0;
            pending_lanes_q <= 0;
            split_q <= NO_SPLIT;
            saved_mask_q <= 0;
            deferred_mask_q <= 0;
            deferred_pc_q <= 0;
            join_pc_q <= 0;
            done_o <= 0;
            fault_o <= 0;
        end else begin
            case (state_q)
                IDLE: if (start_i) begin
                    pc_q <= ENTRY_PC;
                    mask_q <= 4'b1111;
                    split_q <= NO_SPLIT;
                    done_o <= 0;
                    fault_o <= 0;
                    state_q <= FETCH;
                end
                FETCH: if (instr_valid_i) begin
                    instr_q <= instr_data_i;
                    mem_lane_q <= 0;
                    pending_lanes_q <= mask_q;
                    state_q <= EXECUTE;
                end
                EXECUTE: if (executing) begin
                    if ((kind == W_BAD && !is_branch && !is_join) ||
                        branch_fault || join_fault || split_control_fault ||
                        (mem_valid_o && mem_fault_i) ||
                        (vector_req_o && vector_fault_i)) begin
                        done_o <= 1;
                        fault_o <= 1;
                        state_q <= IDLE;
                    end else if (kind == W_HALT) begin
                        done_o <= 1;
                        state_q <= IDLE;
                    end else if (vector_req_o && remaining_lanes != 0) begin
                        pending_lanes_q <= remaining_lanes;
                    end else if (!PARALLEL_MEMORY && is_memory && mem_lane_q != 2'd3) begin
                        mem_lane_q <= mem_lane_q + 2'd1;
                    end else if (is_branch) begin
                        if (divergent) begin
                            split_q <= TAKEN_PATH;
                            saved_mask_q <= mask_q;
                            deferred_mask_q <= fallthrough_mask;
                            deferred_pc_q <= pc_q + 32'd4;
                            mask_q <= taken_mask;
                        end
                        pc_q <= (taken_mask != 0) ? branch_target : pc_q + 32'd4;
                        state_q <= FETCH;
                    end else if (is_join) begin
                        if (split_q == TAKEN_PATH) begin
                            join_pc_q <= join_target;
                            mask_q <= deferred_mask_q;
                            pc_q <= deferred_pc_q;
                            split_q <= FALLTHROUGH_PATH;
                        end else begin
                            if (split_q == FALLTHROUGH_PATH)
                                mask_q <= saved_mask_q;
                            pc_q <= join_target;
                            split_q <= NO_SPLIT;
                        end
                        state_q <= FETCH;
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
