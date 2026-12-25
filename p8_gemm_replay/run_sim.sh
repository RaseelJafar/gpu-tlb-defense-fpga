#!/bin/sh
# Phase 8 in simulation (Icarus), build A streams. Run from this folder.
# Choose the settings with +cfgs=a,b,c (cfg = SW9..SW4), for example: sh run_sim.sh +cfgs=1,11
set -e
iverilog -g2012 -DSIM -o p8.vvp tb/tb_p8.v tb/sdram_model.v rtl/top_p8.v rtl/live_det.v rtl/pt_walker.v \
    rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n p8.vvp "$@"
