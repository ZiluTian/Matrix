// A deterministic 32-bit xorshift generator. Zero is a fixed point,
// so reset and a zero seed both select the nonzero state 1.
module xorshift32_rng (
    input wire clk,
    input wire reset,
    input wire enable,
    input wire seed_load,
    input wire [31:0] seed,
    output reg [31:0] random_word
);
    localparam [31:0] DEFAULT_SEED = 32'h0000_0001;

    wire [31:0] first_shift = random_word ^ (random_word << 13);
    wire [31:0] second_shift = first_shift ^ (first_shift >> 17);
    wire [31:0] next_word = second_shift ^ (second_shift << 5);

    always @(posedge clk) begin
        if (reset)
            random_word <= DEFAULT_SEED;
        else if (seed_load)
            random_word <= (seed == 32'b0) ? DEFAULT_SEED : seed;
        else if (enable)
            random_word <= next_word;
    end
endmodule
