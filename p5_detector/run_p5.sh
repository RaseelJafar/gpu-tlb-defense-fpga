#!/bin/sh
# Phase 5 detector in simulation (Icarus). Run from this folder. Takes about 20 s.
# Add "+faults" to also run the 7 fault-switch combinations: sh run_p5.sh +faults
# Writes the 168 per-run records to logs/tb_runs.csv (compare with rom/expected_runs.csv).
set -e
iverilog -g2012 -o p5.vvp tb/tb_p5.v rtl/p5_core.v
vvp -n p5.vvp "$@"
