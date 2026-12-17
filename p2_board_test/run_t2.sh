#!/bin/sh
# T2 in simulation (Icarus). Run from this folder.
set -e
iverilog -g2012 -Wall -o t2.vvp tb/tb_top.v rtl/top_de1soc.v rtl/keyed_index.v
vvp -n t2.vvp | tee t2_sim_result.log
