#!/bin/sh
# T3 functional check of the three cost variants (Icarus). Run from this folder.
# Expected: "T3-func: PASS" (fixed 606, linear 9496, affine 9496 vectors, 0 errors each).
set -e
iverilog -g2012 -o t3.vvp tb/tb_cost.v cost/cost_top.v rtl/keyed_index.v
vvp -n t3.vvp | tee t3_func_result.log
