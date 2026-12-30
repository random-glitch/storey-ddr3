# CLK_125M is created by the DDR3 EMIF's own SDC (pll_ref_clk), as in the reference design;
# altera_reserved_tck by the JTAG master's SDC.
derive_pll_clocks
derive_clock_uncertainty
set_false_path -to [get_ports {LEDS[*]}]
# DDR3 init/cal status: static flags from the AFI domain into the 125 MHz status PIO.
set_false_path -to [get_registers {*pio_cal|readdata[*]}]
# Die temperature sensor: its 0.98 MHz clock is a counter bit; the code is read as a static flag.
create_generated_clock -name tsd_clk -source [get_ports CLK_125M] -divide_by 128 [get_registers {cntr[6]}]
set_clock_groups -asynchronous -group [get_clocks tsd_clk]
