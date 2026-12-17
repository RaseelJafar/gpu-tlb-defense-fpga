create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
derive_pll_clocks
derive_clock_uncertainty
# buttons and switches are asynchronous (synchronised in RTL); LEDs/HEX are static
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX*}]
# SDRAM I/O: registers sit in the I/O cells and the SDRAM clock leads the logic
# clock by 3 ns. At 50 MHz this leaves about 17 ns command setup and about 13 ns
# read-data setup (see PHASE4B_SUMMARY.md); SW8 moves the read capture one cycle
# on the board if needed. The internal paths are fully timed.
set_false_path -to   [get_ports {DRAM_*}]
set_false_path -from [get_ports {DRAM_DQ[*]}]
