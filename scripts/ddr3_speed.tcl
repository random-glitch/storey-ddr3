# DDR3 speed + integrity test for the Storey Peak card, run from System Console:
#   system-console --cli --script=ddr3_speed.tcl [size_bytes] [afi_mhz]
# Drives Jan Marjanovic's MemChecker (hardware traffic generator/checker on the
# 512-bit EMIF Avalon port) through the jtag_master. Address map (jtag_master view):
#   0x00000000 mem_checker ctrl     0x00001000 span extender ctrl (DDR page)
#   0x10000000 256 MB DDR window    0x80000000 sysid    0x80001000 cal status PIO
set SIZE   [expr {[llength $argv] > 0 ? [lindex $argv 0] : 4294967040}]
set AFIMHZ [expr {[llength $argv] > 1 ? [lindex $argv 1] : 200.0}]
set MC 0x00000000 ; set SPAN 0x00001000 ; set WIN 0x10000000
set SYSID 0x80000000 ; set PIO 0x80001000
set MODES {"all 0s" "all 1s" "walking 1" "walking 0" "alternate" "8-bit counter" "32-bit counter" "128-bit counter"}

# System Console's Tcl has no exit command: a stand-in that prints the status and stops.
if {[info commands exit] eq ""} {
    proc exit {{code 0}} { puts "exit status $code"; flush stdout; error "exit $code" }
}

# Several JTAG masters exist (the EMIF sequencer and debug add their own): pick
# the one whose sysid reads back as ours.
set m ""
foreach p [get_service_paths master] {
    if {[catch {set c [claim_service master $p ddr3test]}]} continue
    if {![catch {set v [master_read_32 $c $SYSID 1]}] && [expr {$v}] == 0x0dd30001} { set m $c ; break }
    close_service master $c
}
if {$m eq ""} { puts "ERROR: no JTAG master with sysid 0x0dd30001 (is the image loaded?)"; exit 1 }
proc rd {a}   { global m; return [expr {[master_read_32 $m $a 1]}] }
proc wr {a v} { global m; master_write_32 $m $a [format 0x%08x $v] }

puts [format "sysid      = 0x%08x (expect 0x0dd30001)" [rd $SYSID]]
set cal [rd $PIO]
puts [format "DDR3 cal   = init_done=%d cal_success=%d cal_fail=%d" [expr {$cal&1}] [expr {($cal>>1)&1}] [expr {($cal>>2)&1}]]
if {($cal & 3) != 3} { puts "ERROR: DDR3 not calibrated - stopping"; exit 2 }

set conf [rd [expr {$MC+0x08}]]
puts [format "MemChecker id=0x%08x ver=0x%08x  avalon width=%d B  burst=%d" \
        [rd [expr {$MC+0x00}]] [rd [expr {$MC+0x04}]] [expr {$conf & 0xff}] [expr {($conf>>8) & 0xff}]]

# --- quick CPU-style sanity through the span window: bottom and top 256 MB page
foreach page {0 15} {
    wr [expr {$SPAN+0}] [expr {$page << 28}] ; wr [expr {$SPAN+4}] 0
    set bad 0
    for {set i 0} {$i < 64} {incr i} { wr [expr {$WIN + 4*$i}] [expr {(0xA5000000 | ($page<<16) | $i) ^ ($i*0x01010101)}] }
    for {set i 0} {$i < 64} {incr i} {
        set exp [expr {((0xA5000000 | ($page<<16) | $i) ^ ($i*0x01010101)) & 0xffffffff}]
        if {[rd [expr {$WIN + 4*$i}]] != $exp} { incr bad }
    }
    puts [format "window page %2d (DDR 0x%09x): %s" $page [expr {$page << 28}] [expr {$bad ? "FAIL ($bad/64 words)" : "ok"}]]
}

proc wait_done {reg what} {
    global MC
    set t0 [clock milliseconds]
    while {([rd [expr {$MC+$reg}]] & 1) == 0} {
        if {[clock milliseconds] - $t0 > 60000} { puts "ERROR: $what timeout"; exit 3 }
        after 5
    }
    return [expr {[clock milliseconds] - $t0}]
}

puts [format "\nTest size %.2f GiB, MemChecker clock %.1f MHz, peak 64-bit DDR3-1600 = 12800 MB/s\n" [expr {$SIZE/1073741824.0}] $AFIMHZ]
puts [format "%-16s %10s %10s %8s %8s  %s" mode "write MB/s" "read MB/s" "wr ms" "rd ms" result]
set allpass 1 ; set bestw 0 ; set bestr 0
for {set mode 0} {$mode < 8} {incr mode} {
    wr [expr {$MC+0x60}] 1 ; wr [expr {$MC+0x20}] 1           ;# clear done flags
    wr [expr {$MC+0x10}] [expr {($mode << 8) | 1}]             ;# write pass
    wr [expr {$MC+0x68}] 0 ; wr [expr {$MC+0x6c}] 0 ; wr [expr {$MC+0x70}] $SIZE ; wr [expr {$MC+0x64}] 1
    set wms [wait_done 0x60 write] ; wr [expr {$MC+0x60}] 1
    wr [expr {$MC+0x10}] [expr {($mode << 8) | 0}]             ;# read + check pass
    wr [expr {$MC+0x28}] 0 ; wr [expr {$MC+0x2c}] 0 ; wr [expr {$MC+0x30}] $SIZE ; wr [expr {$MC+0x24}] 1
    set rms [wait_done 0x20 read]
    set rdur [rd [expr {$MC+0x38}]] ; set wdur [rd [expr {$MC+0x78}]]
    set tot [rd [expr {$MC+0xa0}]] ; set ok [rd [expr {$MC+0xa4}]]
    wr [expr {$MC+0x20}] 1
    set wbw [expr {$SIZE * $AFIMHZ / double($wdur)}] ; set rbw [expr {$SIZE * $AFIMHZ / double($rdur)}]
    set pass [expr {$tot == $SIZE/64 && $ok == $tot}]
    if {!$pass} { set allpass 0 }
    if {$wbw > $bestw} { set bestw $wbw } ; if {$rbw > $bestr} { set bestr $rbw }
    puts [format "%-16s %10.0f %10.0f %8d %8d  %s (%d/%d)" [lindex $MODES $mode] $wbw $rbw \
            [expr {round($wdur/($AFIMHZ*1000.0))}] [expr {round($rdur/($AFIMHZ*1000.0))}] \
            [expr {$pass ? "PASS" : "FAIL"}] $ok $tot]
    puts [format "%-16s %10s %10s %8d %8d  (wall clock incl. JTAG polling)" "" "" "" $wms $rms]
}
puts [format "\nBest write %.0f MB/s (%.0f%% of peak), best read %.0f MB/s (%.0f%%). Integrity: %s" \
        $bestw [expr {100*$bestw/12800}] $bestr [expr {100*$bestr/12800}] [expr {$allpass ? "ALL PASS" : "FAILURES"}]]
catch {close_service master $m}
exit [expr {$allpass ? 0 : 4}]
