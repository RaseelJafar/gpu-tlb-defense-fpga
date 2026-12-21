#!/bin/sh
# Phase 6 in simulation (Icarus). Run from this folder.
# Choose the tests with +t2 +t4b +t5 (no option = all three), for example: sh run_sim.sh +t2
set -e
iverilog -g2012 -DSIM -I . -o p6.vvp tb/tb_p6.v tb/sdram_model.v rtl/top_p6.v rtl/p2_unit.v rtl/p4b_unit.v rtl/p5_unit.v \
    rtl/p5_core.v rtl/pt_walker.v rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n p6.vvp "$@"
