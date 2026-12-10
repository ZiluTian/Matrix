# Small convenience layer over tools/run_sim.sh and tools/run_synth.sh.
# Every target is a thin wrapper: the scripts remain the source of truth.
.RECIPEPREFIX := >

DESIGN ?= counter
STAGE ?=
PLACE_STAGE ?= 3_place
STAGE_LABEL ?= $(if $(filter 6_final,$(PLACE_STAGE)),post-route,pre-route)
ORFS_NICKNAME ?= $(DESIGN)
PLATFORM ?= asap7
FLOW_VARIANT ?= base
VVP ?= build/$(DESIGN).vvp
PROFILES := $(patsubst designs/%/rtl.f,%,$(wildcard designs/*/rtl.f))
FLOW ?= $(or $(ORFS_ROOT),$(HOME)/ORFS-may)

.PHONY: help list sim compile synth place floorplan check compile-all sim-all equiv lint asm-selftest profile book

help:
> @printf '%s\n' \
>   'make sim DESIGN=counter        compile and run one self-checking testbench' \
>   'make compile DESIGN=counter    compile only' \
>   'make synth DESIGN=counter      synthesis through GDS (STAGE=place to stop earlier)' \
>   'make floorplan DESIGN=counter  place, export geometry, and plot named groups' \
>   'make sim-all                   run every profile that ships a testbench' \
>   'make compile-all               compile every profile without running it' \
>   'make check                     profiles, links, shell syntax, and Python syntax' \
>   'make lint DESIGN=counter       optional Verilator lint with width diagnostics' \
>   'make equiv DESIGN=counter      RTL vs generic-gate equivalence (Yosys)' \
>   'make asm-selftest              verify warp ISA encodings against the testbenches' \
>   'make profile DESIGN=warp2x4    simulate with a trace, then profile cycles and lanes' \
>   'make book                      build the Matrix Book Pages site (build/site)' \
>   'make list                      list design profiles'

list:
> @printf '%s\n' $(PROFILES)

sim:
> bash tools/run_sim.sh $(DESIGN) $(VVP)

compile:
> bash tools/run_sim.sh $(DESIGN) $(VVP) --compile-only

synth:
> bash tools/run_synth.sh --design $(DESIGN) $(STAGE)

place:
> bash tools/run_synth.sh --design $(DESIGN) place

floorplan:
> ORFS_ROOT="$(FLOW)" bash tools/run_synth.sh --design "$(DESIGN)" $(if $(filter 6_final,$(PLACE_STAGE)),finish,place) "FLOW_VARIANT=$(FLOW_VARIANT)"
> mkdir -p build
> PLACEMENT_ODB="$(FLOW)/flow/results/$(PLATFORM)/$(ORFS_NICKNAME)/$(FLOW_VARIANT)/$(PLACE_STAGE).odb" \
>   PLACEMENT_TSV="build/$(DESIGN)-placed-boxes.tsv" \
>   $${OPENROAD_EXE:-openroad} -no_init -exit tools/visualization/placement_geometry.tcl
> python3 tools/visualization/plot_placement_blocks.py $(DESIGN) $(STAGE_LABEL) \
>   "build/$(DESIGN)-placed-boxes.tsv" "build/$(DESIGN)-physical-floorplan.png" \
>   --platform "$(PLATFORM)" --csv "build/$(DESIGN)-placement-areas.csv"

sim-all:
> @status=0; for p in $$(bash tools/verification/list_sim_designs.sh); do \
>   echo "== $$p =="; bash tools/run_sim.sh "$$p" "build/$$p.vvp" || status=1; \
> done; exit $$status

compile-all:
> @status=0; for p in $(PROFILES); do \
>   if [ -s "designs/$$p/sim.f" ] && [ -s "designs/$$p/sim.top" ]; then \
>     echo "== $$p =="; bash tools/run_sim.sh "$$p" "build/$$p.vvp" --compile-only || status=1; \
>   fi; \
> done; exit $$status

check:
> bash tools/verification/check_designs.sh
> python3 tools/verification/check_links.py
> @find tools -type f -name '*.sh' -exec bash -c 'for script; do bash -n "$$script" || exit; done' bash {} +
> @find . -name '*.py' -not -path './.git/*' -not -path './build/*' -print0 \
>   | xargs -0 python3 -m py_compile

equiv:
> bash tools/verification/check_equiv.sh $(DESIGN)

asm-selftest:
> python3 tools/benchmarks/warp_asm.py --self-test

profile:
> bash tools/benchmarks/run_profile.sh $(DESIGN)

book:
> python3 tools/publish/build_book.py --out build/site

lint:
> verilator --lint-only --timing --top-module "$$(tr -d '\r\n' < designs/$(DESIGN)/sim.top)" \
>   -f designs/$(DESIGN)/rtl.f -f designs/$(DESIGN)/sim.f
