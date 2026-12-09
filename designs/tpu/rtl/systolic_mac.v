// One output-stationary processing element. Operands move one hop
// per enabled edge; their accumulated dot product stays in this cell.
module systolic_mac (
    input wire clk,
    input wire clear_i,
    input wire step_i,
    input wire signed [7:0] a_i,
    input wire signed [7:0] b_i,
    output reg signed [7:0] a_o,
    output reg signed [7:0] b_o,
    output reg signed [31:0] sum_o
);
    wire signed [15:0] product = a_i * b_i;

    always @(posedge clk) begin
        if (clear_i) begin
            a_o <= 0;
            b_o <= 0;
            sum_o <= 0;
        end else if (step_i) begin
            a_o <= a_i;
            b_o <= b_i;
            sum_o <= sum_o + {{16{product[15]}}, product};
        end
    end
endmodule
