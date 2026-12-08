// if_stage.v - VerCore IF stage (combinational)
//
// PC is held in vercore.v. ic_va = pc_f; instruction fetch is an async read
// from the cache model (ic_din). ic_valid asserted when not in reset, held
// during stalls (paper §3.2 proposal excerpt).
module if_stage (
    input  wire [31:0] pc_f,
    input  wire        reset_n,
    output wire [31:0] pc_plus4_f,
    output wire [31:0] ic_va,
    output wire        ic_valid
);
    assign pc_plus4_f = pc_f + 32'd4;
    assign ic_va      = pc_f;
    assign ic_valid   = reset_n;
endmodule
