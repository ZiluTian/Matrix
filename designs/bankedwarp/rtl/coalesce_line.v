// Select one 16-byte line from a warp's pending addresses. Within a line,
// each word maps to a different bank. Lanes that ask for the same word
// share a read; for stores the highest-numbered lane supplies the data.
module coalesce_line (
    input wire [3:0] pending_i,
    input wire [127:0] addr_i, data_i,
    output reg [2:0] row_o,
    output reg [3:0] served_o, bank_mask_o,
    output reg [127:0] bank_wdata_o,
    output wire fault_o
);
    wire [3:0] bad_addr;
    genvar lane;
    generate for (lane = 0; lane < 4; lane = lane + 1) begin : check_addr
        wire [31:0] addr = addr_i[32*lane +: 32];
        assign bad_addr[lane] = pending_i[lane] && (addr[31:7] != 0 || addr[1:0] != 0);
    end endgenerate
    assign fault_o = |bad_addr;

    integer slot;
    always @* begin
        // Descending priority makes the lowest pending lane choose the line.
        row_o = 0;
        for (slot = 3; slot >= 0; slot = slot - 1)
            if (pending_i[slot])
                row_o = addr_i[32*slot + 4 +: 3];

        served_o = 0;
        bank_mask_o = 0;
        bank_wdata_o = 0;
        for (slot = 0; slot < 4; slot = slot + 1) begin
            if (!fault_o && pending_i[slot] && addr_i[32*slot + 4 +: 3] == row_o) begin
                served_o[slot] = 1;
                bank_mask_o[addr_i[32*slot + 2 +: 2]] = 1;
                bank_wdata_o[32*addr_i[32*slot + 2 +: 2] +: 32] = data_i[32*slot +: 32];
            end
        end
    end
endmodule
