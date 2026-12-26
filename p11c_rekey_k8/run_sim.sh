#!/bin/sh
# Phase 11 in simulation (Icarus Verilog 12). Run from a build folder.
# Choose the settings with +cfgs=a,b,c (cfg = SW9..SW4; this build's settings are in rom/cfgs.txt),
# for example: sh run_sim.sh +cfgs=11,10
# Check the output with: python3 tools/check_sim_p11.py . sim.log
set -e
NEV=$(sed -n 's/^set_parameter -name NEV //p' p11_response.qsf | tr -d '\r')
iverilog -g2012 -DSIM -Ptb_p11.NEV=$NEV -o p11.vvp tb/tb_p11.v tb/sdram_model.v rtl/top_p11.v rtl/live_det2.v \
    rtl/pt_walker.v rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n p11.vvp "$@" | tee sim.log
