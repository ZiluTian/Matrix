# Verification status by design

This table is the single place to answer "how far has each profile actually
been taken?" It records the CI simulation paths and archived physical evidence.

Legend: **yes** = archived result in the repository; **pre-route** =
placement-stage result only; **—** = no result recorded here.

| Design | Simulation | Synthesis | Place | CTS | Route | GDS | DRC | Extracted STA | LVS | Power / IR |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [Counter](counter/README.md) | yes | yes | yes | yes | yes | yes | 553 flat KLayout markers | 0 setup/hold @ 1,000 ps | — | — |
| [VerCore](vercore/README.md) | fixture smoke in CI; full suite needs GCC + Spike | yes | yes | yes | yes | yes | 24,363 flat KLayout markers | **−180.20 ps WNS**, 152 setup violations @ 676 ps; 1,167.9 MHz estimate | — | 16.2 mW estimate; 0.51–0.59% static IR |
| [Warp4](warp4/README.md) | yes | yes | yes | yes | yes | yes | router 0; no flat KLayout archive | 0 setup/hold @ 2,000 ps; 554.1 MHz estimate; 90 slew violations | — | — |
| [Warp2x4](warp2x4/README.md) | yes | yes | pre-route | — | — | — | — | — | — | — |
| [BankedWarp](bankedwarp/README.md) | yes | yes | pre-route | — | — | — | — | — | — | — |
| [TPU](tpu/README.md) | yes | yes | yes | yes | yes | yes | router 0; no final-GDS DRC archive | 0 setup/hold @ 2,000 ps; 933.6 MHz estimate | — | — |

## What the missing columns mean

- **LVS** has not been run for any profile. The layouts are DRC-checked to
  different degrees, but none is LVS-clean or sign-off ready.
- **Power / IR** exists only for VerCore, where OpenROAD's vectorless
  estimate and static rail analysis are archived. It is not
  activity-based dynamic power.
- **Antenna**: VerCore's archive records zero router antenna violations.
  That result does not establish foundry antenna, EM, or IR sign-off.
- **Warp2x4** and **BankedWarp** are placement examples. Their READMEs
  label the `3_place.odb` figures as pre-route; they do not claim routed
  timing or a final GDS.
- **VerCore** is the only profile whose software stack (GCC, Spike, ELF
  images) is required for a full regression. CI runs a small hand-encoded
  program and checks the MD5 K-table; the full regression is
  `bash designs/vercore/tools/run_all_tests.sh`.
- The **RNG** profile is outside this review's scope and is not listed.

## Reproduce a row

| Goal | Command |
| --- | --- |
| Simulate a standalone profile | `make sim DESIGN=counter` |
| Simulate every standalone profile | `make sim-all` |
| Compile every profile, including VerCore | `make compile-all` |
| Run a full physical flow | `make synth DESIGN=counter` |
| Stop after placement | `make synth DESIGN=counter STAGE=place` |
| Rebuild a grouped floorplan figure | `make floorplan DESIGN=counter` |
| Check links, profiles, and script syntax | `make check` |

The per-design `pnr/runs/<name>/README.md` remains the detailed evidence
log; this table only points at it.
