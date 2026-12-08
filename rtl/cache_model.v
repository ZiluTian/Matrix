// cache_model.v - VerCore memory subsystem model (testbench side)
//
// The requirements doc specifies VerCore has an instruction cache interface and
// a data cache interface (32-bit datapaths each). The cache/memory model lives
// outside the core (paper reports area "ex-cache"). This model provides:
//
//   IC interface:  ic_va (fetch addr), ic_valid (core fetch active),
//                  ic_din (async instruction read)
//   DC interface:  dc_va, dc_valid, dc_we, dc_byte_en[3:0],
//                  dc_d_out (store data from core), dc_d_in (load data, async)
//
// Implementation: flat 64 KB byte-addressed RAM, combinational (async) reads,
// byte-granular writes via dc_byte_en. Little-endian byte order.
// A true cache (tags/lines/miss handling) can be substituted behind the same
// ports; the core is unaffected because responses are always available
// combinationally (paper: "ic_va/ic_valid fetch (async read)").
//
// The TB loads the program image with $readmemh into `ram` (hierarchical ref)
// and watches ram[RESULT_BYTE_ADDR] for program completion.
module cache_model #(
    parameter integer RAM_BYTES = 65536,      // 64 KB
    parameter integer RESULT_ADDR = 32'h0000_0010  // program result/magic word
) (
    input  wire        clk,
    input  wire        reset_n,
    // IC interface
    input  wire [31:0] ic_va,
    input  wire        ic_valid,
    output wire [31:0] ic_din,
    // DC interface
    input  wire [31:0] dc_va,
    input  wire        dc_valid,
    input  wire        dc_we,
    input  wire [3:0]  dc_byte_en,
    input  wire [31:0] dc_d_out,
    output wire [31:0] dc_d_in
);

    reg [7:0] ram [0:RAM_BYTES-1];

    integer b;

    // --- async read windows (byte-addressed, little endian) ---
    // Instruction fetch: word at ic_va (ic_va[1:0] ignored for aligned fetch;
    // PC is always 4-aligned in this core).
    assign ic_din = {ram[ic_va + 3], ram[ic_va + 2], ram[ic_va + 1], ram[ic_va]};

    // Data read: 4-byte window starting at dc_va (handles unaligned accesses
    // with the same byte-serial semantics Spike uses; core selects/extends
    // per funct3 and dc_va[1:0]).
    assign dc_d_in = {ram[dc_va + 3], ram[dc_va + 2], ram[dc_va + 1], ram[dc_va]};

    // --- writes ---
    always @(posedge clk) begin
        if (dc_valid && dc_we) begin
            for (b = 0; b < 4; b = b + 1) begin
                if (dc_byte_en[b])
                    ram[dc_va + b] <= dc_d_out[8*b +: 8];
            end
        end
    end

endmodule
