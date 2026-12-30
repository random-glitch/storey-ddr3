# Derive a DDR3-only Platform Designer system from the pp-sp reference design:
# keep clock, DDR3 EMIF (board-tuned params), mem_checker, span extender; drop Nios,
# PCIe, I2C etc.; add a JTAG-to-Avalon master so System Console drives the test.
package require -exact qsys 16.1
load_system qsys/system_ref.qsys
set_project_property DEVICE_FAMILY "Stratix V"
set_project_property DEVICE 5SGSMD5K2F40I3L
foreach i {alt_xcvr_reconfig_0 alt_xcvr_reconfig_1 clk_125_out clock_counter_0
           i2c_idt_osc i2c_mon i2c_qsfp_0 i2c_qsfp_1 jtag_uart_0 nios2_gen2_0
           pcie1 pcie1_status_amm pcie2 pcie2_status_amm pio_led pio_pcie pio_pcie2
           pio_pcie_npor prog_mem sysid_qsys_1 sysid_qsys_2 timer_0} {
    remove_instance $i
}
foreach e {clk_125 clk_cntr cpu_pcie_npor i2c_idt_osc i2c_mon i2c_qsfp_0 i2c_qsfp_1
           led_dbg pcie1_hip_ctrl pcie1_hip_serial pcie1_led_dbg pcie1_npor pcie1_refclk
           pcie2_hip_ctrl pcie2_hip_serial pcie2_led_dbg pcie2_npor pcie2_refclk} {
    catch {remove_interface $e}
}
add_instance jtag_master altera_jtag_avalon_master
add_connection clk_125.clk jtag_master.clk
add_connection clk_125.clk_reset jtag_master.clk_reset
add_connection jtag_master.master mm_clock_crossing_bridge_0.s0
set_connection_parameter_value jtag_master.master/mm_clock_crossing_bridge_0.s0 baseAddress 0x00000000
add_connection jtag_master.master sysid_qsys_0.control_slave
set_connection_parameter_value jtag_master.master/sysid_qsys_0.control_slave baseAddress 0x80000000
set_instance_parameter_value sysid_qsys_0 id 0x0DD30001
add_instance pio_cal altera_avalon_pio
set_instance_parameter_value pio_cal direction Input
set_instance_parameter_value pio_cal width 19
add_connection clk_125.clk pio_cal.clk
add_connection clk_125.clk_reset pio_cal.reset
add_connection jtag_master.master pio_cal.s1
set_connection_parameter_value jtag_master.master/pio_cal.s1 baseAddress 0x80001000
add_interface cal_status conduit end
set_interface_property cal_status EXPORT_OF pio_cal.external_connection
# Two masters share the 512-bit EMIF port: pipeline the interconnect so its arbiter and burst
# adapter close at 200 MHz (without this: -0.97 ns setup on afi_clk).
set_interconnect_requirement {$system} {qsys_mm.maxAdditionalLatency} {4}
set_interconnect_requirement {$system} {qsys_mm.burstAdapterImplementation} {PER_BURST_TYPE_CONVERTER}
# Random-address read engine: second master on the EMIF port, CSR at 0x2000.
add_instance rand_reader_0 rand_reader
add_connection ddr3_mem.afi_clk rand_reader_0.clock
add_connection ddr3_mem.afi_reset rand_reader_0.reset
add_connection mm_clock_crossing_bridge_0.m0 rand_reader_0.csr
set_connection_parameter_value mm_clock_crossing_bridge_0.m0/rand_reader_0.csr baseAddress 0x00002000
add_connection rand_reader_0.mem ddr3_mem.avl
set_connection_parameter_value rand_reader_0.mem/ddr3_mem.avl baseAddress 0x00000000
save_system system.qsys ;# saved next to the loaded file
