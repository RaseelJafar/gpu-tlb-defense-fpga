# tight 400 MHz target so the fitter optimises for speed; Fmax is read from the report
create_clock -name clk -period 2.500 [get_ports clk]
derive_clock_uncertainty
