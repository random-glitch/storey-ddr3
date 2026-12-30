# Die temperature under a flat-out DDR3 load, from System Console:
#   system-console --cli --script=ddr3_heat.tcl [minutes]
# Idle for 1 minute, then alternates 4 GiB MemChecker write passes with ~1 s random-read runs
# (256 in flight) for the given minutes, then idle again. Prints the die temperature each 10 s.
set MINS [expr {[llength $argv] > 0 ? [lindex $argv 0] : 10}]
set MC 0x00000000 ; set RR 0x00002000 ; set SYSID 0x80000000 ; set PIO 0x80001000
if {[info commands exit] eq ""} {
    proc exit {{code 0}} { puts "exit status $code"; flush stdout; error "exit $code" }
}
set m ""
foreach p [get_service_paths master] {
    if {[catch {set c [claim_service master $p ddr3heat]}]} continue
    if {![catch {set v [master_read_32 $c $SYSID 1]}] && [expr {$v}] == 0x0dd30001} { set m $c ; break }
    close_service master $c
}
if {$m eq ""} { puts "ERROR: no JTAG master with sysid 0x0dd30001 (is the image loaded?)"; exit 1 }
proc rd {a}   { global m; return [expr {[master_read_32 $m $a 1]}] }
proc wr {a v} { global m; master_write_32 $m $a [format 0x%08x [expr {$v & 0xffffffff}]] }
if {([rd $PIO] & 3) != 3} { puts "ERROR: DDR3 not calibrated"; exit 2 }

# die temperature: code in PIO bits 10:3 (deg C = code - 128), sample count in 18:11
proc temp {} {
    global PIO
    set n0 [expr {([rd $PIO] >> 11) & 0xff}]
    set t0 [clock milliseconds]
    while {(([rd $PIO] >> 11) & 0xff) == $n0} {         # wait for a fresh sample
        if {[clock milliseconds] - $t0 > 2000} { return "stuck" }
        after 1
    }
    return [expr {(([rd $PIO] >> 3) & 0xff) - 128}]
}
proc fill {} {
    global MC
    wr [expr {$MC+0x60}] 1 ; wr [expr {$MC+0x10}] [expr {(6 << 8) | 1}]
    wr [expr {$MC+0x68}] 0 ; wr [expr {$MC+0x6c}] 0 ; wr [expr {$MC+0x70}] 4294967040 ; wr [expr {$MC+0x64}] 1
    while {([rd [expr {$MC+0x60}]] & 1) == 0} { after 2 }
}
proc rread {} {
    global RR
    wr [expr {$RR+12}] 25000000 ; wr [expr {$RR+16}] 3 ; wr [expr {$RR+20}] 0x03ffffff
    wr [expr {$RR+24}] [expr {int(rand() * 0x7fffffff) | 1}] ; wr [expr {$RR+28}] 0 ; wr [expr {$RR+4}] 1
    while {([rd [expr {$RR+8}]] & 2) == 0} { after 2 }
}
set T0 [clock seconds]
proc stamp {phase} {
    global T0
    puts [format "%5d s  %-5s  %s C" [expr {[clock seconds] - $T0}] $phase [temp]] ; flush stdout
}
puts "die temperature (Stratix V TSD, 1 C steps)"
for {set i 0} {$i < 6} {incr i} { stamp idle ; after 10000 }
set end [expr {[clock seconds] + 60 * $MINS}]
set last 0
while {[clock seconds] < $end} {
    fill ; rread
    if {[clock seconds] - $last >= 10} { stamp load ; set last [clock seconds] }
}
for {set i 0} {$i < 6} {incr i} { stamp idle ; after 10000 }
exit 0
