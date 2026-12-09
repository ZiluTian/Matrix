// Synthesizable tile: one four-lane warp and a shared 128-byte scratchpad.
// A host can initialize or read scratchpad data only while the warp is idle.
module gpu_warp_tile (
    input wire clk,
    input wire reset_n,
    input wire start_i,
    output wire busy_o,
    output wire done_o,
    output wire fault_o,

    output wire instr_req_o,
    output wire [31:0] instr_addr_o,
    input wire instr_valid_i,
    input wire [31:0] instr_data_i,

    input wire host_valid_i,
    input wire host_write_i,
    input wire [31:0] host_addr_i,
    input wire [31:0] host_wdata_i,
    output wire host_ready_o,
    output wire [31:0] host_rdata_o,
    output wire host_fault_o
);
    wire mem_valid, mem_write;
    wire [31:0] mem_addr, mem_wdata;
    reg [31:0] scratchpad [0:31];

    assign host_ready_o = reset_n && !busy_o && !start_i;
    wire host_access = host_valid_i && host_ready_o;
    wire [31:0] addr = busy_o ? mem_addr : host_addr_i;
    wire address_fault = (addr[31:7] != 0 || addr[1:0] != 0);
    wire [31:0] read_word = scratchpad[addr[6:2]];
    assign host_fault_o = host_access && address_fault;
    assign host_rdata_o = (host_access && !address_fault && !host_write_i) ?
                          read_word : 32'b0;

    always @(posedge clk) begin
        if (!address_fault && ((host_access && host_write_i) || mem_write))
            scratchpad[addr[6:2]] <= busy_o ? mem_wdata : host_wdata_i;
    end

    warp_core u_warp (
        .clk(clk), .reset_n(reset_n), .start_i(start_i),
        .busy_o(busy_o), .done_o(done_o), .fault_o(fault_o),
        .issue_req_o(), .issue_grant_i(1'b1),
        .instr_req_o(instr_req_o), .instr_addr_o(instr_addr_o),
        .instr_valid_i(instr_valid_i), .instr_data_i(instr_data_i),
        .mem_valid_o(mem_valid), .mem_write_o(mem_write),
        .mem_addr_o(mem_addr), .mem_wdata_o(mem_wdata), .mem_rdata_i(read_word),
        .mem_fault_i(mem_valid && address_fault),
        .vector_served_i(4'b0), .vector_rdata_i(128'b0), .vector_fault_i(1'b0)
    );
endmodule
