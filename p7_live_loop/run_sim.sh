#!/bin/sh
# Phase 7 in simulation (Icarus). Run from this folder.
# Choose the switch settings with +cfgs=a,b,c (cfg = SW9..SW4), for example: sh run_sim.sh +cfgs=37,61
set -e
iverilog -g2012 -DSIM -o p7.vvp tb/tb_p7.v tb/sdram_model.v rtl/top_p7.v rtl/live_det.v rtl/pt_walker.v \
    rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n p7.vvp "$@"
