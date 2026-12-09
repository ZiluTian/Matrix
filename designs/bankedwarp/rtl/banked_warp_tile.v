// Two four-lane warps with one compute grant, one load grant, and one
// store grant per clock. Read and write paths to the banks are independent.
module banked_warp_tile (
    input wire clk, reset_n,
    input wire [1:0] start_i,
    output wire [1:0] busy_o, done_o, fault_o,
    output wire [1:0] instr_req_o,
    output wire [63:0] instr_addr_o,
    input wire [1:0] instr_valid_i,
    input wire [63:0] instr_data_i,
    output wire [1:0] compute_issue_o, load_issue_o, store_issue_o,
    output wire [3:0] load_banks_o, store_banks_o,
    input wire host_valid_i, host_write_i,
    input wire [31:0] host_addr_i, host_wdata_i,
    output wire host_ready_o, host_fault_o,
    output wire [31:0] host_rdata_o
);
    wire [1:0] issue_req, vector_req, vector_write;
    wire [1:0] request [0:2], grant [0:2];
    wire [3:0] pending [0:1], served [0:1], bank_mask [0:1];
    wire [127:0] lane_addr [0:1], lane_wdata [0:1], bank_wdata [0:1];
    wire [2:0] row [0:1];
    wire [1:0] vector_fault;

    assign request[0] = issue_req & ~vector_req;
    assign request[1] = vector_req & ~vector_write;
    assign request[2] = vector_req & vector_write;
    assign compute_issue_o = grant[0];
    assign load_issue_o = grant[1];
    assign store_issue_o = grant[2];

    genvar port;
    generate for (port = 0; port < 3; port = port + 1) begin : arbitration
        reg prefer_warp1;
        assign grant[port][0] = request[port][0] && (!request[port][1] || !prefer_warp1);
        assign grant[port][1] = request[port][1] && (!request[port][0] || prefer_warp1);
        always @(posedge clk or negedge reset_n) begin
            if (!reset_n)
                prefer_warp1 <= 1'b0;
            else if (|grant[port])
                prefer_warp1 <= grant[port][0];
        end
    end endgenerate

    assign host_ready_o = reset_n && !(|busy_o) && !(|start_i);
    wire host_access = host_valid_i && host_ready_o;
    wire host_bad_addr = host_addr_i[31:7] != 0 || host_addr_i[1:0] != 0;
    wire host_read = host_access && !host_bad_addr && !host_write_i;
    wire host_store = host_access && !host_bad_addr && host_write_i;
    wire [1:0] host_bank = host_addr_i[3:2];
    wire [2:0] host_row = host_addr_i[6:4];
    assign host_fault_o = host_access && host_bad_addr;

    wire [2:0] read_row = load_issue_o[1] ? row[1] : load_issue_o[0] ? row[0] : host_row;
    wire [2:0] write_row = store_issue_o[1] ? row[1] : store_issue_o[0] ? row[0] : host_row;
    assign load_banks_o = load_issue_o[1] ? bank_mask[1] :
                          load_issue_o[0] ? bank_mask[0] : 4'b0;
    assign store_banks_o = store_issue_o[1] ? bank_mask[1] :
                           store_issue_o[0] ? bank_mask[0] : 4'b0;
    wire [127:0] store_data = store_issue_o[1] ? bank_wdata[1] : bank_wdata[0];
    wire [31:0] read_word [0:3];
    wire [31:0] host_word [0:3];
    // The host reads its own row directly. A host access is accepted only
    // when host_ready_o is high, which requires every warp idle and no
    // start pending, so no warp load is in flight and read_row would equal
    // host_row for any host read. Reading words[host_row] here keeps the
    // warp row/address decode off the host_rdata_o output path; the result
    // is identical to read_word[host_bank] during every host read, and the
    // output stays combinational.
    assign host_rdata_o = host_read ? host_word[host_bank] : 32'b0;

    genvar bank;
    generate for (bank = 0; bank < 4; bank = bank + 1) begin : banks
        reg [31:0] words [0:7];
        assign read_word[bank] = words[read_row];
        assign host_word[bank] = words[host_row];
        // Loads sample the old value when the same word is also written
        // at this edge. The write becomes visible on subsequent edges.
        always @(posedge clk) begin
            if (store_banks_o[bank])
                words[write_row] <= store_data[32*bank +: 32];
            else if (host_store && host_bank == bank)
                words[write_row] <= host_wdata_i;
        end
    end endgenerate

    genvar warp, lane;
    generate for (warp = 0; warp < 2; warp = warp + 1) begin : warps
        wire [127:0] load_data;
        for (lane = 0; lane < 4; lane = lane + 1) begin : load_route
            // More than one lane may pick the same bank's result.
            assign load_data[32*lane +: 32] = read_word[lane_addr[warp][32*lane + 2 +: 2]];
        end
        coalesce_line u_coalesce (
            .pending_i(pending[warp]), .addr_i(lane_addr[warp]), .data_i(lane_wdata[warp]),
            .row_o(row[warp]), .served_o(served[warp]), .bank_mask_o(bank_mask[warp]),
            .bank_wdata_o(bank_wdata[warp]), .fault_o(vector_fault[warp])
        );
        warp_core #(.ENTRY_PC(warp * 32'h100), .ENABLE_DIVERGENCE(1), .PARALLEL_MEMORY(1)) u_warp (
            .clk(clk), .reset_n(reset_n), .start_i(start_i[warp]),
            .busy_o(busy_o[warp]), .done_o(done_o[warp]), .fault_o(fault_o[warp]),
            .issue_req_o(issue_req[warp]),
            .issue_grant_i(compute_issue_o[warp] || load_issue_o[warp] || store_issue_o[warp]),
            .instr_req_o(instr_req_o[warp]), .instr_addr_o(instr_addr_o[32*warp +: 32]),
            .instr_valid_i(instr_valid_i[warp]), .instr_data_i(instr_data_i[32*warp +: 32]),
            .mem_rdata_i(32'b0), .mem_fault_i(1'b0),
            .vector_req_o(vector_req[warp]), .vector_write_o(vector_write[warp]),
            .vector_pending_o(pending[warp]), .vector_addr_o(lane_addr[warp]),
            .vector_wdata_o(lane_wdata[warp]), .vector_served_i(served[warp]),
            .vector_rdata_i(load_data), .vector_fault_i(vector_fault[warp])
        );
    end endgenerate
endmodule
