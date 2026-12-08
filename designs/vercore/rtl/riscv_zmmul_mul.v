// riscv_zmmul_mul.v - VerCore ZMMUL multiplier unit (2-stage pipeline)
//
// Fast Booth-Wallace 32x32 multiplier with mul_out_valid/mul_out_ready
// handshake. The pipeline global-stalls while the mul result is pending;
// when mul_out_valid=1 the stalled EX consumes the result and asserts
// mul_out_ready to release the unit.
//
// Micro-architecture (v2, pipelined for timing closure):
//   - Radix-4 Booth encoding of operand B against A: digit
//     d_i = b[2i-1] + b[2i] - 2*b[2i+1] in {-2,-1,0,+1,+2}, 16 groups.
//   - Balanced carry-save (Wallace-style) reduction tree, SPLIT INTO TWO
//     PIPELINE STAGES at level 3 (8 -> 6 rows) so no single cycle carries
//     the whole Booth+Wallace+CPA path:
//       stage 1 (cycle 1): Booth partial products + Wallace levels 1-3
//       stage 2 (cycle 2): Wallace levels 4-6 + final carry-propagate add
//                          + unsigned-variant sign corrections
//     (v1 was a single combinational path, latency 1; STA showed the
//     combined path at ~1.29 ns - the sole setup violator at the 676 ps
//     target. The level-3 cut splits it into roughly balanced stages.)
//   - Registered output: latency 2 cycles. Core stalls 2 cycles per mul.
//   - Signed product S = A_s * B_s. Unsigned variants via sign corrections:
//       mulhu  = S[63:32] + (A[31]?B:0) + (B[31]?A:0)
//       mulhsu = S[63:32] + (B[31]?A:0)
//     (carry into bit 32 is zero because corrections only touch the high half)
//
// All partial-product arithmetic is mod 2^64; the true signed product fits in
// 64 bits (|A*B| <= 2^62), so truncation is exact.
module riscv_zmmul_mul (
    input  wire        clk,
    input  wire        reset_n,
    // request: pulse mul_start for one cycle with stable operands
    input  wire        mul_start,
    input  wire [31:0] mul_opa,   // rs1 (signed for mul/mulh/mulhsu)
    input  wire [31:0] mul_opb,   // rs2 (signed for mul/mulh; unsigned for mulhu/mulhsu)
    input  wire [1:0]  mul_op,    // 00=mul 01=mulh 10=mulhsu 11=mulhu
    // result handshake
    output wire        mul_out_valid,
    input  wire        mul_out_ready,  // core consumed the result
    output wire [31:0] mul_result
);

    wire a_sign = mul_opa[31];
    wire b_sign = mul_opb[31];

    // ------------------------------------------------------------------
    // Radix-4 Booth partial products (each truncated to 64 bits)
    // A must be SIGN-extended: the Booth digit decomposition gives
    // B_s = sum d_i 4^i exactly, so the partial products d_i * A64 sum
    // to A_s * B_s only when A64 is the true signed value of A.
    // ------------------------------------------------------------------
    wire [63:0] A64 = {{32{mul_opa[31]}}, mul_opa};
    wire [63:0] A2  = A64 + A64;          // 2A
    wire [63:0] nA  = ~A64 + 64'd1;       // -A
    wire [63:0] n2A = ~A2 + 64'd1;        // -2A

    wire [63:0] pp [0:15];

    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_booth
            wire b_msb = mul_opb[2*gi + 1];
            wire b_mid = mul_opb[2*gi];
            wire b_lsb = (gi == 0) ? 1'b0 : mul_opb[2*gi - 1];
            wire [2:0] grp = {b_msb, b_mid, b_lsb};
            // digit: 000/111 -> 0, 001/010 -> +A, 011 -> +2A,
            //        100 -> -2A, 101/110 -> -A
            wire [63:0] sel_val =
                (grp == 3'b000 || grp == 3'b111) ? 64'd0  :
                (grp == 3'b001 || grp == 3'b010) ? A64    :
                (grp == 3'b011)                  ? A2     :
                (grp == 3'b100)                  ? n2A    :
                                                   nA;
            assign pp[gi] = sel_val << (2*gi);
        end
    endgenerate

    // ------------------------------------------------------------------
    // Declarations: Wallace tree nets, pipeline registers, stage-2 nets
    // ------------------------------------------------------------------
    wire [63:0] lv1 [0:15];
    wire [63:0] lv2 [0:15];
    wire [63:0] lv3_c [0:5];   // stage-1 output (6 rows after level 3)

    reg  [63:0] lv3_q [0:5];   // pipeline register at the level-3 cut
    reg         v1_q;          // stage-1 valid (tracks mul_start, 1 cycle)

    wire [63:0] lv4 [0:3];
    wire [63:0] lv5 [0:2];
    wire [63:0] lv6 [0:1];

    // ==================================================================
    // Pipeline stage 1: Booth partial products + Wallace levels 1-3
    // 16 rows -> 11 -> 8 -> 6 rows, registered into lv3_q.
    // ==================================================================

    // Level 1: 16 -> 11 (5 triples + 1 leftover)
    for (gi = 0; gi < 5; gi = gi + 1) begin : g_lv1
        wire [63:0] maj = (pp[3*gi] & pp[3*gi+1]) | (pp[3*gi] & pp[3*gi+2]) |
                          (pp[3*gi+1] & pp[3*gi+2]);
        assign lv1[2*gi]   = pp[3*gi] ^ pp[3*gi+1] ^ pp[3*gi+2];
        assign lv1[2*gi+1] = {maj[62:0], 1'b0};
    end
    assign lv1[10] = pp[15];
    for (gi = 11; gi < 16; gi = gi + 1) begin : g_lv1z
        assign lv1[gi] = 64'b0;
    end

    // Level 2: 11 -> 8 (3 triples + 2 leftover)
    for (gi = 0; gi < 3; gi = gi + 1) begin : g_lv2
        wire [63:0] maj = (lv1[3*gi] & lv1[3*gi+1]) | (lv1[3*gi] & lv1[3*gi+2]) |
                          (lv1[3*gi+1] & lv1[3*gi+2]);
        assign lv2[2*gi]   = lv1[3*gi] ^ lv1[3*gi+1] ^ lv1[3*gi+2];
        assign lv2[2*gi+1] = {maj[62:0], 1'b0};
    end
    assign lv2[6] = lv1[9];
    assign lv2[7] = lv1[10];
    for (gi = 8; gi < 16; gi = gi + 1) begin : g_lv2z
        assign lv2[gi] = 64'b0;
    end

    // Level 3: 8 -> 6 (2 triples + 2 leftover)  [pipeline cut here]
    for (gi = 0; gi < 2; gi = gi + 1) begin : g_lv3
        wire [63:0] maj = (lv2[3*gi] & lv2[3*gi+1]) | (lv2[3*gi] & lv2[3*gi+2]) |
                          (lv2[3*gi+1] & lv2[3*gi+2]);
        assign lv3_c[2*gi]   = lv2[3*gi] ^ lv2[3*gi+1] ^ lv2[3*gi+2];
        assign lv3_c[2*gi+1] = {maj[62:0], 1'b0};
    end
    assign lv3_c[4] = lv2[6];
    assign lv3_c[5] = lv2[7];

    // Pipeline register: capture stage-1 result when a mul starts.
    // Data registers are deliberately NOT reset (control-only reset for
    // v1_q); consumption is gated by v1_q, so stale values are never used.
    always @(posedge clk) begin
        if (mul_start) begin
            lv3_q[0] <= lv3_c[0];
            lv3_q[1] <= lv3_c[1];
            lv3_q[2] <= lv3_c[2];
            lv3_q[3] <= lv3_c[3];
            lv3_q[4] <= lv3_c[4];
            lv3_q[5] <= lv3_c[5];
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            v1_q <= 1'b0;
        else
            // one-shot: mul_start is held high for the whole (2-cycle) mul
            // stall, so gate it with !v1_q to avoid re-arming stage 2 and
            // blocking the valid_q clear (stale-result bug otherwise).
            v1_q <= mul_start && !v1_q;
    end

    // ==================================================================
    // Pipeline stage 2: Wallace levels 4-6 + final CPA + sign corrections
    // ==================================================================

    // Level 4: 6 -> 4 (2 triples)
    for (gi = 0; gi < 2; gi = gi + 1) begin : g_lv4
        wire [63:0] maj = (lv3_q[3*gi] & lv3_q[3*gi+1]) | (lv3_q[3*gi] & lv3_q[3*gi+2]) |
                          (lv3_q[3*gi+1] & lv3_q[3*gi+2]);
        assign lv4[2*gi]   = lv3_q[3*gi] ^ lv3_q[3*gi+1] ^ lv3_q[3*gi+2];
        assign lv4[2*gi+1] = {maj[62:0], 1'b0};
    end

    // Level 5: 4 -> 3 (1 triple + 1 leftover)
    wire [63:0] maj5 = (lv4[0] & lv4[1]) | (lv4[0] & lv4[2]) | (lv4[1] & lv4[2]);
    assign lv5[0] = lv4[0] ^ lv4[1] ^ lv4[2];
    assign lv5[1] = {maj5[62:0], 1'b0};
    assign lv5[2] = lv4[3];

    // Level 6: 3 -> 2 (1 triple)
    wire [63:0] maj6 = (lv5[0] & lv5[1]) | (lv5[0] & lv5[2]) | (lv5[1] & lv5[2]);
    assign lv6[0] = lv5[0] ^ lv5[1] ^ lv5[2];
    assign lv6[1] = {maj6[62:0], 1'b0};

    // Final carry-propagate add (mod 2^64)
    wire [63:0] prod_signed = lv6[0] + lv6[1];

    // Result selection with unsigned-variant sign corrections
    wire [31:0] s_hi    = prod_signed[63:32];
    wire [31:0] add_hsu = b_sign ? mul_opa : 32'b0;                // bs ? A : 0
    wire [31:0] add_hu  = add_hsu + (a_sign ? mul_opb : 32'b0);    // + as ? B : 0

    reg [31:0] res_c;
    always @* begin
        case (mul_op)
            2'b00:   res_c = prod_signed[31:0];  // mul
            2'b01:   res_c = s_hi;               // mulh
            2'b10:   res_c = s_hi + add_hsu;     // mulhsu
            default: res_c = s_hi + add_hu;      // mulhu
        endcase
    end

    // ------------------------------------------------------------------
    // Registered output + handshake (latency 2 cycles)
    // ------------------------------------------------------------------
    reg [31:0] result_q;
    reg        valid_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            result_q <= 32'b0;
            valid_q  <= 1'b0;
        end else begin
            if (v1_q) begin
                result_q <= res_c;
                valid_q  <= 1'b1;
            end else if (mul_out_ready) begin
                valid_q <= 1'b0;
            end
        end
    end

    assign mul_out_valid = valid_q;
    assign mul_result    = result_q;

endmodule