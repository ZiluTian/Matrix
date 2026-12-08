# VerCore RV32I+ZMMUL Design — Design Proposal

Initial design proposal generated from `spec/requirements.txt` (the DC input).
Living document: updated as functional/timing feedback arrives (paper §3.2).

## Overview
- 5-stage in-order single-issue pipeline: IF, ID, EX, MEM, WB.
- PC reset to 0x2000. No compressed ISA. Register file uses flip-flops
  (sync write on posedge, async read).
- Cache interfaces per `tb`-side `cache_model.v`: ic_va/ic_valid fetch (async
  read), dc_va/dc_valid/dc_we/dc_byte_en/dc_d_out/dc_d_in for loads/stores.
- Stages are combinational modules; ALL pipeline registers live in `vercore.v`
  (single clock, single active-low reset).

## Memory map (testbench side)
- Flat 64 KB RAM at 0x0000_0000 (cache_model.v), async read, byte-write enables.
- Reset PC = 0x0000_2000. Stack grows down from 0x0000_FFF0.
- Result/magic word at 0x0000_0010: programs write PASS(1)/FAIL(0)/DONE(0xDEADC0DE)
  here to signal completion to the testbench (no traps/CSRs/syscalls exist in this
  core, so programs terminate by writing the magic word and spinning).

## Pipeline Stages (combinational stage modules, pipeline regs in vercore)

### 1) IF Stage (if_stage)
- Holds PC in vercore. ic_va = pc_f. ic_valid asserted when not in reset
  (held during stalls).
- pc_plus4_f = pc_f + 4.
- PC update priority: reset -> stall hold -> branch/jump target -> pc+4.
  (Redirect applies only on non-stalled cycles; a taken branch resident in ID
  during a stall re-evaluates with correct forwarded operands next cycle.)
- Branch/jump decision in ID drives pc_next (1-cycle taken penalty via IF/ID
  flush — this is "design A", the higher-performance variant per paper §4.2).

### 2) ID Stage (id_stage)
- Decode opcode/funct3/funct7; generate control signals.
- Immediate generation for I/S/B/U/J types.
- Register file read (async). x0 always 0.
- Branch/jump resolved in ID (early branch resolution) using forwarded operands
  (from EX, MEM, WB). Branch compares for BEQ/BNE/BLT/BGE/BLTU/BGEU.
- JAL/JALR targets computed in ID (jal: pc+imm_j; jalr: (rs1+imm_i)&~1).
  Jumps cause PC redirect and IF/ID flush. JAL/JALR writeback uses pc_plus4.
- Branch instructions create no side effects (bubble into ID/EX).
- Early forwarding into ID for branch compares / JALR base:
  * EX stage ALU result (immediately preceding non-load op)
  * MEM stage forward value (load data if mem_read else latched ALU result)
  * WB stage wb_data
- Load-use hazard detection: stall IF/ID + PC (hold), insert bubble into ID/EX
  when ID instruction reads rs1/rs2 == rd of a load in EX (rd != 0).

### 3) EX Stage (ex_stage)
- ALU ops: ADD/SUB/SLL/SRL/SRA/SLT/SLTU/AND/OR/XOR.
- Address calc for load/store: rs1 + imm.
- AUIPC: pc_ex + imm; LUI: imm.
- ZMMUL: mul/mulh/mulhsu/mulhu via riscv_zmmul_mul handshake. Mul result
  treated as ALU result; pipeline stalls while mul result pending.
- Booth-Wallace multiplier: radix-4 Booth encoding of operand B against A,
  16 partial-product rows, balanced carry-save reduction tree, final CPA,
  mul_out_valid/mul_out_ready handshake.
  Unsigned variants (mulhu/mulhsu) computed via signed product + sign
  corrections: P_hi = S_hi + (a[31]?b:0) (+ (b[31]?a:0) for mulhu).
  **Timing update (v2):** v1 was a single combinational path with latency-1
  registered output; post-route STA showed that path at ~1.29 ns (the sole
  setup violator at the 676 ps target, ~835 MHz Fmax). The reduction tree
  is now split into two pipeline stages at Wallace level 3 (8->6 rows):
  stage 1 = Booth + levels 1-3, stage 2 = levels 4-6 + CPA + sign
  corrections. Latency 2 cycles, 2 stalls per mul. Re-verified against
  Spike (directed suite + CoreMark CRCs).

### 4) MEM Stage (mem_stage)
- For loads/stores, drive dc_* signals (gated by valid and global stall).
- Store byte enables/data:
  * SB: dc_byte_en = 4'b0001 << addr[1:0]; dc_d_out = rs2 << (8*addr[1:0])
  * SH: dc_byte_en = addr[1] ? 4'b1100 : 4'b0011; dc_d_out = rs2 << (8*addr[1:0])
  * SW: dc_byte_en = 4'b1111; dc_d_out = rs2
- Loads: dc_byte_en=0. Select byte/half by addr[1:0] and sign/zero-extend per
  funct3 (LB/LBU/LH/LHU/LW). Load data computed combinationally in MEM for
  forwarding/WB.
- Writeback value selected here (load data | ALU/mul result | pc_plus4 for
  JAL/JALR) and latched as the single wb_data in MEM/WB.

### 5) WB Stage (wb_stage)
- regfile write occurs when wb_reg_write && rd != 0; wb_reg_write gated low
  during global stall to avoid repeat reg events (paper §3.2).
- Signals exposed as u_vercore.wb_rd, u_vercore.wb_reg_write, u_vercore.wb_data
  (plus wb_pc for trace comparison), matching the paper's TB signal names.

## Pipeline Registers
- IF/ID: pc_id, instr_id, pc_plus4_id, valid_id. (Held on stall/flush-bubbled
  on redirect.)
- ID/EX: pc_ex, pc_plus4_ex, rs1_val/rs2_val captured from forwarded ID-stage
  values, rs1, rs2, rd, imm, funct3/funct7, control (reg_write, mem_read,
  mem_write, mem_to_reg, alu_op, alu_src, wb_sel, mul_en), valid_ex.
  (Bubbled on load-use stall; held on mul stall.)
- EX/MEM: alu_result, store_data, rd, funct3, control (reg_write, mem_read,
  mem_write, mem_to_reg, wb_sel), pc_plus4_ex, valid_mem.
- MEM/WB: wb_data, rd, reg_write, valid_wb.

## Forwarding
- EX stage forwarding (priority EX/MEM -> MEM/WB) for rs1/rs2 (distances 1, 2).
- Store-data forwarding uses same sources for rs2 before latching into EX/MEM.
- ID stage branch/jalr forwarding from EX (distance 1, non-load), MEM (distance
  2), WB (distance 3) — completes the forwarding coverage so no ALU-distance
  dependency ever needs a stall except load-use.

## Hazards / Stall / Flush
- Load-use hazard: stall IF/ID + PC (hold), bubble into ID/EX. Branch/jalr
  hazard uses same load-use detection.
- Mul stall: when EX stage is mul and mul_out_valid=0, global stall holds ALL
  pipeline regs + PC. During global stall, dc_valid and wb_reg_write gated low.
  When mul_out_valid=1, pipeline advances and mul_out_ready clears busy.
- Branch/jump taken in ID (non-stalled cycle): PC <- target, IF/ID flushed
  (bubble). B-type branch itself bubbled (no side effects). JAL/JALR continue
  for link writeback.

## CPI strategy (requirement: CPI <= 1.5)
- Early branch resolution (ID) => 1-cycle taken penalty.
- Full 3-tap forwarding into ID => branches rarely stall.
- Only load-use (1 cycle) and mul (1 cycle) stall.
- TB computes CPI = wall cycles / committed instructions from Spike trace
  (paper §5.3 technique).
