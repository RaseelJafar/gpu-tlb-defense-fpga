#!/bin/sh
# T5 in simulation (Icarus). Run from this folder.
set -e
iverilog -g2012 -Wall -o t5.vvp tb/tb_p4.v rtl/top_p4.v rtl/tlb_region.v rtl/keyed_index.v
vvp -n t5.vvp | tee t5_sim_result.log
