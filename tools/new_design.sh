#!/usr/bin/env bash
# new_design.sh NAME - scaffold a new design profile in designs/NAME from
# the counter template, so the shared runners can build and test it at once.
# Replace the placeholder RTL, testbench, and constraints with your design.
set -euo pipefail

NAME="${1:?usage: new_design.sh NAME}"
if [[ ! "$NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "ERROR: NAME must contain only letters, digits, '_' and '-'" >&2
    exit 2
fi
# Verilog module names cannot contain '-', so keep a sanitized module stem.
MODULE="${NAME//-/_}"
if [[ "$MODULE" =~ ^[0-9] ]]; then
    MODULE="design_$MODULE"
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="$ROOT/designs/$NAME"
if [[ -e "$TARGET" ]]; then
    echo "ERROR: designs/$NAME already exists" >&2
    exit 1
fi

mkdir -p "$TARGET/rtl" "$TARGET/tb" "$TARGET/example"

# Floorplan grouping rules. The shared renderer reads this instead of
# hardcoding every design's logic groups.
cat > "$TARGET/placement_groups.json" <<'EOF'
{
  "groups": [
    {"label": "Your logic", "name": ".*", "master": ".*"}
  ]
}
EOF

# Hardware and testbench: copy the counter and rename the modules.
sed "s/demo_counter/$MODULE/g" \
    "$ROOT/designs/counter/rtl/demo_counter.v" > "$TARGET/rtl/$MODULE.v"
sed -e "s/counter_tb/${MODULE}_tb/g" \
    -e "s/demo_counter/$MODULE/g" \
    -e "s/counter: PASS/$NAME: PASS/" \
    "$ROOT/designs/counter/tb/counter_tb.v" > "$TARGET/tb/${MODULE}_tb.v"

# Profile entry files the shared runners read.
echo "designs/$NAME/rtl/$MODULE.v" > "$TARGET/rtl.f"
echo "designs/$NAME/tb/${MODULE}_tb.v" > "$TARGET/sim.f"
echo "${MODULE}_tb" > "$TARGET/sim.top"

cat > "$TARGET/config.mk" <<'EOF'
PROFILE_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
REPO_ROOT := $(abspath $(PROFILE_DIR)/../..)

export DESIGN_NAME := @MODULE@
export DESIGN_NICKNAME := @NAME@
export PLATFORM := asap7
export VERILOG_FILES := $(addprefix $(REPO_ROOT)/,$(file <$(PROFILE_DIR)/rtl.f))
export SDC_FILE := $(PROFILE_DIR)/constraint.sdc

# A small but explicit floorplan with room for the ASAP7 power straps.
# Replace these dimensions when your design needs more area.
export DIE_AREA := 0 0 20 20
export CORE_AREA := 2 2 18 18
export PLACE_DENSITY := 0.30
EOF
sed -i "s/@NAME@/$NAME/g; s/@MODULE@/$MODULE/g" "$TARGET/config.mk"

# The timing file matches the placeholder ports; rewrite it for your design.
cat > "$TARGET/constraint.sdc" <<'EOF'
# Example target only: set the clock period and I/O delays your design needs.
create_clock -name core_clock -period 1000 [get_ports clk]
set_input_delay 100 -clock core_clock [get_ports {reset enable}]
set_output_delay 100 -clock core_clock [all_outputs]
EOF

cat > "$TARGET/README.md" <<'EOF'
# @NAME@: a design profile

One paragraph describing what the hardware does, what a reader should
understand first, and links to the worked example and results.

The placeholder RTL currently reproduces the [counter](../counter/README.md).
Replace `rtl/@MODULE@.v`, point `rtl.f` at your sources, and keep this
folder self-contained: hardware in `rtl/`, verification in `tb/`,
documentation and artifacts beside them.

## Files the runners read

| File | What it contains and who uses it |
| --- | --- |
| [`rtl.f`](rtl.f) | Hardware sources in compilation order. Icarus and ORFS both build from this list. Currently `designs/@NAME@/rtl/@MODULE@.v`. |
| [`sim.f`](sim.f) | Testbench sources the Icarus runner adds to the hardware list. Currently `designs/@NAME@/tb/@MODULE@_tb.v`. |
| [`sim.top`](sim.top) | `@MODULE@_tb`, the testbench module Icarus starts from. |
| [`config.mk`](config.mk) | ORFS configuration for `run_synth.sh --design @NAME@`: top module `@MODULE@`, ASAP7, `@NAME@` output nickname, RTL list, timing file, and floorplan. |
| [`constraint.sdc`](constraint.sdc) | Timing file selected by `config.mk`; the 1,000 ps period is an example, not a target. |
| [`placement_groups.json`](placement_groups.json) | Floorplan grouping rules for `plot_placement_blocks.py`. Replace the placeholder with named instance patterns and optional cell-type filters. |

## Run and verify

From the repository root with Icarus Verilog:

```bash
bash tools/run_sim.sh @NAME@ build/@NAME@.vvp
```

The placeholder prints `@NAME@: PASS (reset, hold, increment, wrap)`.
Replace the testbench with self-checking stimulus for your design; a
mismatch must exit nonzero.

To reuse an existing design with a testbench kept outside its profile:

```bash
bash tools/run_sim.sh @NAME@ build/@NAME@-mine.vvp \
  --sim-f tests/my_testbench.f --top my_testbench --seed 7
```

The DUT sources still come from `rtl.f`; `--sim-f` and `--top` replace only
the testbench side. See the [profile guide](../README.md#reuse-a-design-with-your-own-testbench).

For physical design with the [ORFS toolchain](../../tools/README.md):

```bash
bash tools/run_synth.sh --design @NAME@ synth
```

## Write the worked example

Before sharing this design, replace [`example/README.md`](example/README.md)
with a runnable walkthrough: where the stimulus lives, how values move
through the hardware, the exact command, and the observable result.
The [counter example](../counter/example/README.md) shows the standard.
EOF
sed -i "s/@NAME@/$NAME/g; s/@MODULE@/$MODULE/g" "$TARGET/README.md"

cat > "$TARGET/example/README.md" <<'EOF'
# Worked example: @NAME@

Required before this design is shared: follow one runnable case from its
stimulus or program, through the hardware, to an observable result.
Identify where the stimulus lives, trace concrete values through
registers or addresses, give the exact command, and show the expected
output and where to observe it. Remove this notice when the walkthrough
is complete; the [counter example](../../counter/example/README.md) and
the [Warp4 example](../../warp4/example/README.md) show the standard.
EOF
sed -i "s/@NAME@/$NAME/g" "$TARGET/example/README.md"

echo "Created designs/$NAME with placeholder RTL, testbench, and profile."
if command -v iverilog > /dev/null; then
    echo "Self-check with the shared runner:"
    bash "$ROOT/tools/run_sim.sh" "$NAME" "$ROOT/build/$NAME.vvp"
else
    echo "Icarus Verilog not found; verify later with:"
    echo "  bash tools/run_sim.sh $NAME build/$NAME.vvp"
fi
echo "Next: replace rtl/$MODULE.v and tb/${MODULE}_tb.v with your design,"
echo "then complete README.md and example/README.md."
