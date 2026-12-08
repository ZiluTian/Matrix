// regfile.v - VerCore register file
// 32 x 32-bit, flip-flop based (per requirements: "Implement the register file
// as flip flops. This allows register reads to happen any time during the cycle,
// but writes happen at the next rising clock edge.")
//   - Two asynchronous read ports (ra1/ra2 -> rd1/rd2)
//   - One synchronous write port (we3/wa3/wd3), write on rising clock edge
//   - x0 hardwired to zero (never written, always reads 0)
module regfile (
    input  wire        clk,
    input  wire        reset_n,
    // write port
    input  wire        we3,
    input  wire [4:0]  wa3,
    input  wire [31:0] wd3,
    // read port 1 (async)
    input  wire [4:0]  ra1,
    output wire [31:0] rd1,
    // read port 2 (async)
    input  wire [4:0]  ra2,
    output wire [31:0] rd2
);

    reg [31:0] mem [0:31];

    integer i;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            for (i = 0; i < 32; i = i + 1)
                mem[i] <= 32'b0;
        end else if (we3 && (wa3 != 5'd0)) begin
            mem[wa3] <= wd3;
        end
    end

    assign rd1 = (ra1 == 5'd0) ? 32'b0 : mem[ra1];
    assign rd2 = (ra2 == 5'd0) ? 32'b0 : mem[ra2];

endmodule
