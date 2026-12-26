#!/bin/sh
# Phase 9 in simulation (Icarus Verilog 12). Run from this folder.
# Choose the settings with +cfgs=a,b,c (cfg = SW9..SW4), for example: sh run_sim.sh +cfgs=0,16
# Check the output with: python3 tools/check_sim_p9.py . sim.log
set -e
iverilog -g2012 -DSIM -o p9.vvp tb/tb_p9.v tb/sdram_model.v rtl/top_p9.v rtl/live_det.v rtl/pt_walker.v \
    rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n p9.vvp "$@" | tee sim.log
