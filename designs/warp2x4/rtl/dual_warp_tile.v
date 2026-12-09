// Two independent four-lane contexts share one issue slot and a scratchpad.
module dual_warp_tile (
    input wire clk,
    input wire reset_n,
    input wire [1:0] start_i,
    output wire [1:0] busy_o, done_o, fault_o,

    output wire [1:0] instr_req_o,
    output wire [63:0] instr_addr_o,
    input wire [1:0] instr_valid_i,
    input wire [63:0] instr_data_i,
    output wire [1:0] issue_o,

    input wire host_valid_i, host_write_i,
    input wire [31:0] host_addr_i, host_wdata_i,
    output wire host_ready_o, host_fault_o,
    output wire [31:0] host_rdata_o
);
    wire [1:0] issue_req, mem_valid, mem_write;
    wire [31:0] mem_addr [0:1], mem_wdata [0:1];
    reg prefer_warp1;
    reg [31:0] scratchpad [0:31];

    assign issue_o[0] = issue_req[0] && (!issue_req[1] || !prefer_warp1);
    assign issue_o[1] = issue_req[1] && (!issue_req[0] || prefer_warp1);
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            prefer_warp1 <= 1'b0;
        else if (|issue_o)
            prefer_warp1 <= issue_o[0];
    end

    assign host_ready_o = reset_n && !(|busy_o) && !(|start_i);
    wire host_access = host_valid_i && host_ready_o;
    wire [31:0] addr = mem_valid[1] ? mem_addr[1] :
                       mem_valid[0] ? mem_addr[0] : host_addr_i;
    wire address_fault = (addr[31:7] != 0 || addr[1:0] != 0);
    wire [31:0] read_word = scratchpad[addr[6:2]];
    assign host_fault_o = host_access && address_fault;
    assign host_rdata_o = (host_access && !address_fault && !host_write_i) ?
                          read_word : 32'b0;

    always @(posedge clk) begin
        if (!address_fault && ((host_access && host_write_i) || (|mem_write)))
            scratchpad[addr[6:2]] <= mem_write[1] ? mem_wdata[1] :
                                     mem_write[0] ? mem_wdata[0] : host_wdata_i;
    end

    genvar warp;
    generate for (warp = 0; warp < 2; warp = warp + 1) begin : warps
        warp_core #(.ENTRY_PC(warp * 32'h100), .ENABLE_DIVERGENCE(1)) u_warp (
            .clk(clk), .reset_n(reset_n), .start_i(start_i[warp]),
            .busy_o(busy_o[warp]), .done_o(done_o[warp]), .fault_o(fault_o[warp]),
            .issue_req_o(issue_req[warp]), .issue_grant_i(issue_o[warp]),
            .instr_req_o(instr_req_o[warp]), .instr_addr_o(instr_addr_o[32*warp +: 32]),
            .instr_valid_i(instr_valid_i[warp]), .instr_data_i(instr_data_i[32*warp +: 32]),
            .mem_valid_o(mem_valid[warp]), .mem_write_o(mem_write[warp]),
            .mem_addr_o(mem_addr[warp]), .mem_wdata_o(mem_wdata[warp]),
            .mem_rdata_i(read_word), .mem_fault_i(mem_valid[warp] && address_fault),
            .vector_served_i(4'b0), .vector_rdata_i(128'b0), .vector_fault_i(1'b0)
        );
    end endgenerate
endmodule
