// wb_stage.v - VerCore WB stage (combinational)
//
// Regfile write control. Write occurs when wb_reg_write && rd != 0 (x0 never
// written - paper §3.2: "wb_reg_write itself is gated by rd!=0"), and is
// gated low during global stall to avoid repeat reg events.
module wb_stage (
    input  wire        valid_wb,
    input  wire [4:0]  wb_rd,
    input  wire        wb_reg_write,
    input  wire        global_stall,
    output wire        reg_write_en
);
    assign reg_write_en = valid_wb && wb_reg_write && (wb_rd != 5'd0) && !global_stall;
endmodule
