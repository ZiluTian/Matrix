// mem_stage.v - VerCore MEM stage (combinational)
//
// Drives the data-cache interface for loads/stores and selects the writeback
// value. The cache model uses byte-serial semantics anchored at dc_va (same
// memory semantics as Spike), so byte-lane steering is implicit in the
// address; dc_byte_en simply marks how many bytes the access touches:
//   SB -> 4'b0001, SH -> 4'b0011, SW -> 4'b1111, loads -> 4'b0000
// (paper's word-oriented byte_en/shift formulation is architecturally
// equivalent; see spec/reviews.)
//
// Load data is available combinationally (async cache read) and is used for:
//   - forwarding to ID (mem_fwd_value, distance-2 dependencies)
//   - writeback selection (wb_data)
// dc_valid is gated low during global stall to avoid repeat mem events.

module mem_stage (
    input  wire [31:0] alu_result,   // effective address (loads/stores) or result
    input  wire [31:0] store_data,   // rs2 value (forwarded, latched in ID/EX)
    input  wire [2:0]  funct3,
    input  wire        mem_read,
    input  wire        mem_write,
    input  wire [1:0]  wb_sel,
    input  wire        valid_mem,
    input  wire        global_stall,
    // data cache interface
    output wire [31:0] dc_va,
    output wire        dc_valid,
    output wire        dc_we,
    output wire [3:0]  dc_byte_en,
    output wire [31:0] dc_d_out,
    input  wire [31:0] dc_d_in,
    // forwarding value for ID (distance-2 producer in MEM)
    output wire [31:0] mem_fwd_value,
    // writeback value (latched into MEM/WB as wb_data)
    output wire [31:0] wb_data
);
`include "vercore_defs.vh"

    assign dc_valid = valid_mem && (mem_read || mem_write) && !global_stall;
    assign dc_va    = alu_result;
    assign dc_we    = mem_write && valid_mem && !global_stall;
    assign dc_d_out = store_data;

    // Byte enables (byte-serial model: en marks touched bytes from dc_va)
    reg [3:0] byte_en_c;
    always @* begin
        if (!mem_write) begin
            byte_en_c = 4'b0000;
        end else begin
            case (funct3)
                3'b000:  byte_en_c = 4'b0001;  // SB
                3'b001:  byte_en_c = 4'b0011;  // SH
                default: byte_en_c = 4'b1111;  // SW
            endcase
        end
    end
    assign dc_byte_en = byte_en_c;

    // Load data extraction (window anchored at dc_va; Little-endian)
    reg [31:0] load_data_c;
    always @* begin
        case (funct3)
            3'b000:  load_data_c = {{24{dc_d_in[7]}},  dc_d_in[7:0]};   // LB
            3'b001:  load_data_c = {{16{dc_d_in[15]}}, dc_d_in[15:0]};  // LH
            3'b010:  load_data_c = dc_d_in;                             // LW
            3'b100:  load_data_c = {24'b0, dc_d_in[7:0]};               // LBU
            3'b101:  load_data_c = {16'b0, dc_d_in[15:0]};              // LHU
            default: load_data_c = dc_d_in;
        endcase
    end

    // Distance-2 forwarding value: load data for loads, else latched result
    assign mem_fwd_value = mem_read ? load_data_c : alu_result;

    // Writeback selection
    assign wb_data = (wb_sel == WB_SEL_MEM) ? load_data_c : alu_result;

endmodule
