#!/bin/sh
# Phase 10 in simulation (Icarus Verilog 12). Run from this folder.
# Choose the settings with +cfgs=a,b,c (cfg = SW7:4), for example: sh run_sim.sh +cfgs=0,4
# Check the output with: python3 tools/check_sim_p10.py sim.log
set -e
iverilog -g2012 -DSIM -o p10.vvp tb/tb_p10.v rtl/top_p10.v rtl/tlb_region.v
vvp -n p10.vvp "$@" | tee sim.log
