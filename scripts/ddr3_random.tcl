# Random-access DDR3 test (the LM's expert-fetch pattern), run from System Console:
#   system-console --cli --script=ddr3_random.tcl [afi_mhz]
# Drives rand_reader (CSR at 0x2000 on the jtag_master side). Fills DDR3 first with
# a MemChecker write pass so every read hits ECC-valid data.
set AFIMHZ [expr {[llength $argv] > 0 ? [lindex $argv 0] : 200.0}]
set MC 0x00000000 ; set RR 0x00002000 ; set SYSID 0x80000000 ; set PIO 0x80001000

if {[info commands exit] eq ""} {
    proc exit {{code 0}} { puts "exit status $code"; flush stdout; error "exit $code" }
}
set m ""
foreach p [get_service_paths master] {
    if {[catch {set c [claim_service master $p ddr3rand]}]} continue
    if {![catch {set v [master_read_32 $c $SYSID 1]}] && [expr {$v}] == 0x0dd30001} { set m $c ; break }
    close_service master $c
}
if {$m eq ""} { puts "ERROR: no JTAG master with sysid 0x0dd30001 (is the image loaded?)"; exit 1 }
proc rd {a}   { global m; return [expr {[master_read_32 $m $a 1]}] }
proc wr {a v} { global m; master_write_32 $m $a [format 0x%08x [expr {$v & 0xffffffff}]] }

if {([rd $PIO] & 3) != 3} { puts "ERROR: DDR3 not calibrated"; exit 2 }
if {[rd $RR] != 0x52414e44} { puts [format "ERROR: rand_reader not found (id 0x%08x)" [rd $RR]]; exit 2 }

# fill 4 GiB with the 32-bit counter pattern
wr [expr {$MC+0x60}] 1 ; wr [expr {$MC+0x10}] [expr {(6 << 8) | 1}]
wr [expr {$MC+0x68}] 0 ; wr [expr {$MC+0x6c}] 0 ; wr [expr {$MC+0x70}] 4294967040 ; wr [expr {$MC+0x64}] 1
set t0 [clock milliseconds]
while {([rd [expr {$MC+0x60}]] & 1) == 0} { if {[clock milliseconds]-$t0 > 60000} { puts "ERROR fill timeout"; exit 3 } ; after 5 }
puts "filled 4 GiB"

# run count burst mask maxout -> {cycles beats maxlat}
proc run {count burst mask maxout} {
    global RR
    wr [expr {$RR+12}] $count ; wr [expr {$RR+16}] $burst ; wr [expr {$RR+20}] $mask
    wr [expr {$RR+24}] 0x2545F491 ; wr [expr {$RR+28}] $maxout ; wr [expr {$RR+4}] 1
    set t0 [clock milliseconds]
    while {([rd [expr {$RR+8}]] & 2) == 0} {
        if {[clock milliseconds]-$t0 > 60000} { puts "ERROR: run timeout"; exit 3 }
        after 5
    }
    set cyc [expr {[rd [expr {$RR+32}]] + ([rd [expr {$RR+36}]] << 32)}]
    set beats [rd [expr {$RR+40}]]
    if {$beats != $count * $burst} { puts "ERROR: beats $beats != [expr {$count*$burst}]"; exit 4 }
    return [list $cyc $beats [rd [expr {$RR+48}]]]
}

set ns [expr {1000.0 / $AFIMHZ}]
puts "\n-- latency (one read in flight, random over 4 GiB)"
foreach burst {1 3} {
    lassign [run 200000 $burst 0x03ffffff 1] cyc beats maxlat
    puts [format "  %2d x 64 B: avg %6.1f ns per read, worst %6.1f ns" $burst [expr {$cyc*$ns/200000}] [expr {$maxlat*$ns}]]
}

puts "\n-- throughput, random over 4 GiB, 256 reads in flight"
puts [format "  %-22s %10s %10s %8s" "read size" "M reads/s" "MB/s" "% peak"]
set rows {}
foreach burst {1 2 3 4 8 16 64} { lappend rows [list "[expr {$burst*64}] B" $burst 0x03ffffff] }
lappend rows [list "192 B, 256 B-aligned" 3 0x03fffffc]
lappend rows [list "192 B in 64 KB (local)" 3 0x000003ff]
foreach r $rows {
    lassign $r label burst mask
    set count [expr {16777216 / $burst}]
    lassign [run $count $burst $mask 0] cyc beats maxlat
    set sec [expr {$cyc / ($AFIMHZ * 1e6)}]
    set mbs [expr {$beats * 64.0 / $sec / 1e6}]
    puts [format "  %-22s %10.1f %10.0f %7.0f%%" $label [expr {$count / $sec / 1e6}] $mbs [expr {100.0*$mbs/12800}]]
}
puts "\n-- design A expert fetch: one round = 112 x 192 B reads (4 heads x 28), random over 4 GiB"
set tot 0 ; set worst 0 ; set seed 0x2545F491
for {set i 0} {$i < 500} {incr i} {
    wr [expr {$RR+24}] [expr {$seed + $i * 7919}]
    wr [expr {$RR+12}] 112 ; wr [expr {$RR+16}] 3 ; wr [expr {$RR+20}] 0x03ffffff ; wr [expr {$RR+28}] 0
    wr [expr {$RR+4}] 1
    while {([rd [expr {$RR+8}]] & 2) == 0} {}
    set cyc [rd [expr {$RR+32}]]
    incr tot $cyc ; if {$cyc > $worst} { set worst $cyc }
}
set avg [expr {$tot * $ns / 500}]
puts [format "  avg %.2f us a round, worst %.2f us; 6 rounds = %.1f us a token" [expr {$avg/1000}] [expr {$worst*$ns/1000}] [expr {6*$avg/1000}]]
puts "\nsequential: see ddr3_speed.tcl (MemChecker)"
exit 0
