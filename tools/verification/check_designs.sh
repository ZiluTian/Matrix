#!/usr/bin/env bash
# check_designs.sh - verify every design profile is end-to-end complete:
#   * a simulation path   (rtl.f + sim.f + sim.top)
#   * a physical path     (config.mk + an SDC that constrains a clock)
#   * a real worked example (example/README.md, not the scaffold stub,
#                           linked from the design README)
# Intended as a CI guard. Exits nonzero if any design has a gap.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

fail=0
bad() { printf 'GAP: %s\n' "$*"; fail=1; }

shopt -s nullglob
checked=0
for dir in designs/*/; do
    name="$(basename "$dir")"
    # A design is any folder that declares hardware in rtl.f.
    [ -f "$dir/rtl.f" ] || continue
    checked=$((checked + 1))
    echo "== $name =="

    # 1. Hardware list: present, nonempty, every path resolves.
    if [ ! -s "$dir/rtl.f" ]; then
        bad "$name: rtl.f missing or empty"
    else
        while IFS= read -r line; do
            line="${line%%$'\r'}"
            [ -z "$line" ] && continue
            case "$line" in \#*) continue ;; esac
            [ -f "$line" ] || bad "$name: rtl.f lists missing file '$line'"
        done < "$dir/rtl.f"
    fi

    # 2. Simulation path.
    [ -s "$dir/sim.f" ] || bad "$name: sim.f missing or empty (no simulation path)"
    [ -s "$dir/sim.top" ] || bad "$name: sim.top missing or empty (no simulation path)"

    # 2b. Optional floorplan grouping rules must be valid JSON with a
    #     nonempty 'groups' list, because the shared renderer reads them.
    if [ -f "$dir/placement_groups.json" ]; then
        python3 - "$dir/placement_groups.json" <<'PY' || bad "$name: placement_groups.json is invalid"
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
groups = data["groups"]
assert groups and all({"label", "name", "master"} <= set(g) for g in groups)
PY
    fi

    # 3. Physical-design path: config.mk present, and the ORFS essentials
    #    are set in the design's make config. VerCore keeps them in
    #    pnr/config/vercore_config.mk via an include, so search every
    #    non-run .mk under the design together. DESIGN_NICKNAME is not
    #    required: ORFS defaults it to DESIGN_NAME (variables.mk).
    if [ ! -f "$dir/config.mk" ]; then
        bad "$name: config.mk missing (no physical-design path)"
    else
        mk_configs=$(find "$dir" -name '*.mk' -not -path '*/runs/*')
        for v in DESIGN_NAME PLATFORM SDC_FILE; do
            if ! printf '%s\n' "$mk_configs" | xargs -r grep -q "$v" 2>/dev/null; then
                bad "$name: ORFS config does not set $v"
            fi
        done
    fi

    # 4. Constraints: at least one SDC under the design that creates a clock.
    sdc_hits=0
    while IFS= read -r sdc; do
        [ -n "$sdc" ] || continue
        sdc_hits=$((sdc_hits + 1))
        grep -q 'create_clock' "$sdc" && sdc_clock=1
    done < <(find "$dir" -name '*.sdc' -not -path '*/runs/*')
    if [ "$sdc_hits" -eq 0 ]; then
        bad "$name: no .sdc constraint file found"
    elif [ -z "${sdc_clock:-}" ]; then
        bad "$name: SDC file(s) contain no create_clock"
    fi
    unset sdc_clock

    # 5. Worked example: present and not the new_design.sh stub.
    if [ ! -f "$dir/example/README.md" ]; then
        bad "$name: example/README.md missing (no worked example)"
    elif grep -q 'Required before this design is shared' "$dir/example/README.md"; then
        bad "$name: example/README.md is still the scaffold stub"
    fi

    # 6. Design README links the worked example.
    if [ ! -f "$dir/README.md" ]; then
        bad "$name: README.md missing"
    elif ! grep -Eq 'example/README\.md|\]\(example/' "$dir/README.md"; then
        bad "$name: README.md does not link example/README.md"
    fi
    if [ -f "$dir/README.md" ]; then
        grep -Eq '^!\[.*\]\(images/physical_floorplan\.png\)' "$dir/README.md" ||
            bad "$name: README.md does not embed the measured floorplan"
        grep -E '^!\[.*\]\(images/' "$dir/README.md" | grep -qv 'physical_floorplan\.png' ||
            bad "$name: README.md does not embed a logical diagram"
    fi
done

echo
if [ "$checked" -eq 0 ]; then
    echo "FAIL: no design profiles found under designs/."
    exit 1
fi
if [ "$fail" -ne 0 ]; then
    echo "FAIL: $checked design(s) checked; one or more are not end-to-end complete."
    exit 1
fi
echo "OK: all $checked design profiles are end-to-end complete."
