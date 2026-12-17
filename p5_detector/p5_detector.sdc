create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
derive_clock_uncertainty
# buttons and switches are asynchronous (synchronised in RTL); LEDs/HEX are static
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX*}]
# JTAG In-System Sources are synchronised in RTL (2 flops)
set_false_path -from [get_registers {*altsource_probe*}] -to [get_registers {*src_s1*}]
