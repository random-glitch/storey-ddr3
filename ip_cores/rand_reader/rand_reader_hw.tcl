# Platform Designer component: random-address DDR3 read engine (see rand_reader.sv)
package require -exact qsys 16.1
set_module_property NAME rand_reader
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "Random read engine"
set_module_property GROUP "Memory test"
set_module_property EDITABLE false
add_fileset QUARTUS_SYNTH QUARTUS_SYNTH "" ""
set_fileset_property QUARTUS_SYNTH TOP_LEVEL rand_reader
add_fileset_file rand_reader.sv SYSTEM_VERILOG PATH rand_reader.sv TOP_LEVEL_FILE

add_interface clock clock end
add_interface_port clock clk clk Input 1
add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges DEASSERT
add_interface_port reset reset reset Input 1

add_interface csr avalon end
set_interface_property csr addressUnits WORDS
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr readLatency 1
set_interface_property csr readWaitTime 0
set_interface_property csr writeWaitTime 0
add_interface_port csr csr_address address Input 4
add_interface_port csr csr_read read Input 1
add_interface_port csr csr_write write Input 1
add_interface_port csr csr_writedata writedata Input 32
add_interface_port csr csr_readdata readdata Output 32

add_interface mem avalon start
set_interface_property mem addressUnits SYMBOLS
set_interface_property mem associatedClock clock
set_interface_property mem associatedReset reset
set_interface_property mem burstcountUnits WORDS
set_interface_property mem bitsPerSymbol 8
set_interface_property mem burstOnBurstBoundariesOnly false
set_interface_property mem linewrapBursts false
set_interface_property mem readLatency 0
add_interface_port mem m_address address Output 32
add_interface_port mem m_burstcount burstcount Output 7
add_interface_port mem m_read read Output 1
add_interface_port mem m_waitrequest waitrequest Input 1
add_interface_port mem m_readdata readdata Input 512
add_interface_port mem m_readdatavalid readdatavalid Input 1
