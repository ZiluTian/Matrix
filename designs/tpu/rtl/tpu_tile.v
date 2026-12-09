// Multiply a 4-by-K tile A by a K-by-4 tile B. Each accepted beat
// supplies A[:,k] and B[k,:]. Internal delays skew those beats so
// A[row,k] and B[k,col] meet at processing element (row,col).
module tpu_tile (
    input wire clk,
    input wire reset,
    input wire start_i,
    input wire [7:0] k_i,
    input wire input_valid_i,
    output wire input_ready_o,
    input wire [31:0] a_column_i,
    input wire [31:0] b_row_i,
    output reg busy_o,
    output reg done_o,
    output reg error_o,
    input wire [3:0] result_index_i,
    output wire [31:0] result_o
);
    localparam [2:0] LAST_DRAIN = 3'd5;
    reg [7:0] beats_left;
    reg [2:0] drain_count;
    wire launch = start_i && !busy_o;
    wire clear = reset || launch;
    assign input_ready_o = busy_o && beats_left != 0 && !reset;
    wire step = busy_o && (beats_left == 0 || input_valid_i);

    wire [7:0] a_edge [0:3];
    wire [7:0] b_edge [0:3];
    wire [7:0] a_hop [0:3][0:4];
    wire [7:0] b_hop [0:4][0:3];
    wire [31:0] sums [0:15];
    assign result_o = sums[result_index_i];

    genvar lane, row, col;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : skew
            wire [7:0] a_byte = input_ready_o ? a_column_i[8*lane +: 8] : 8'b0;
            wire [7:0] b_byte = input_ready_o ? b_row_i[8*lane +: 8] : 8'b0;
            if (lane == 0) begin : direct
                assign a_edge[lane] = a_byte;
                assign b_edge[lane] = b_byte;
            end else begin : delayed
                reg [7:0] a_delay [0:lane-1], b_delay [0:lane-1];
                integer hop;
                always @(posedge clk) begin
                    if (clear) begin
                        for (hop = 0; hop < lane; hop = hop + 1) begin
                            a_delay[hop] <= 0;
                            b_delay[hop] <= 0;
                        end
                    end else if (step) begin
                        a_delay[0] <= a_byte;
                        b_delay[0] <= b_byte;
                        for (hop = 1; hop < lane; hop = hop + 1) begin
                            a_delay[hop] <= a_delay[hop-1];
                            b_delay[hop] <= b_delay[hop-1];
                        end
                    end
                end
                assign a_edge[lane] = a_delay[lane-1];
                assign b_edge[lane] = b_delay[lane-1];
            end
        end
        for (row = 0; row < 4; row = row + 1) begin : rows
            assign a_hop[row][0] = a_edge[row];
            assign b_hop[0][row] = b_edge[row];
            for (col = 0; col < 4; col = col + 1) begin : columns
                systolic_mac u_mac (
                    .clk(clk), .clear_i(clear), .step_i(step),
                    .a_i(a_hop[row][col]), .b_i(b_hop[row][col]),
                    .a_o(a_hop[row][col+1]), .b_o(b_hop[row+1][col]),
                    .sum_o(sums[4*row+col])
                );
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            beats_left <= 0;
            drain_count <= 0;
            busy_o <= 0;
            done_o <= 0;
            error_o <= 0;
        end else begin
            done_o <= 0;
            error_o <= 0;
            if (launch) begin
                beats_left <= k_i;
                drain_count <= 0;
                busy_o <= k_i != 0;
                done_o <= k_i == 0;
                error_o <= k_i == 0;
            end else if (step) begin
                if (beats_left != 0)
                    beats_left <= beats_left - 1'b1;
                else if (drain_count == LAST_DRAIN) begin
                    busy_o <= 0;
                    done_o <= 1;
                end else
                    drain_count <= drain_count + 1'b1;
            end
        end
    end
endmodule
