# Design specification

[`requirements.txt`](requirements.txt) is the paper's assignment.
[`design_proposal.md`](design_proposal.md) translates it into a memory map,
pipeline, forwarding, and stall strategy. Use the requirements to identify
the acceptance criteria, the proposal to understand the design, and
[`rtl/`](../rtl/) to inspect what was implemented.

## Verify

From the VerCore design directory in WSL, run `make -C sw check-div` (expected:
`check-div: OK (no div/rem emitted)`) and `bash tools/run_all_tests.sh`
(expected: `SUMMARY: 5 passed, 0 failed`). Check the frequency and
area claims against the [physical-design reports](../pnr/runs/README.md);
the reproduction did not meet the 676 ps setup constraint.
