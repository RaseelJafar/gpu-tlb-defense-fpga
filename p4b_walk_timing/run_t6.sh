#!/bin/sh
# T6 in simulation (Icarus). Run from this folder. Takes several minutes.
set -e
iverilog -g2012 -DSIM -o t6.vvp tb/tb_p4b.v tb/sdram_model.v rtl/top_p4b.v rtl/pt_walker.v rtl/sdram_ctrl.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n t6.vvp | tee t6_sim_result.log
