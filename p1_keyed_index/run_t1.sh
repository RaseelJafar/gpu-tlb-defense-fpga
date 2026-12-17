#!/usr/bin/env bash
# Phase 1 / Test T1 - run in WSL from this folder:  bash run_t1.sh
set -e
python3 tools/to_hex.py vectors
iverilog -g2012 -Wall -o t1.vvp tb/tb_keyed_index.v rtl/keyed_index.v
vvp -n t1.vvp | tee t1_result.log
