#!/bin/sh
# T4 in simulation (Icarus). Run from this folder.
set -e
iverilog -g2012 -Wall -o t4.vvp tb/tb_p3.v rtl/top_p3.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n t4.vvp | tee t4_sim_result.log
