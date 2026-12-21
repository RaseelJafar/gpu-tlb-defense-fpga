# board_tests_p6.tcl - Phase 6 tests over JTAG (quartus_stp -t board_tests_p6.tcl)
# It does NOT program the board: it only drives the In-System Sources of the design that is
# already on the FPGA (instances P2, P4B, P5) and logs every probe word it reads back.
# Every number in logs/board_results_p6.txt was counted by the FPGA.
set out [open "logs/board_results_p6.txt" w]
puts $out "# unit label sources_hex probe_hex  (probe layouts in PHASE6_SUMMARY.md)"
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""; set info ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} i] == 0} {
        puts $out "#   instances: $i"
        if {[string match "*P5*" $i]} { set dev $d; set info $i }
    }
}
if {$dev eq ""} { puts $out "ERROR no Phase 6 instances found"; close $out; exit 1 }
# instance index by name: info = {{index src_w probe_w name} ...}
foreach it $info { set idx([lindex $it 3]) [lindex $it 0] }
foreach n {P2 P4B P5} { if {![info exists idx($n)]} { puts $out "ERROR instance $n missing"; close $out; exit 1 } }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {n} { global idx; return [read_probe_data -instance_index $idx($n) -value_in_hex] }
proc wr {n w v} { global idx; write_source_data -instance_index $idx($n) -value_in_hex -value [format %0${w}X $v] }

# generic run: set sources, pulse start (bit 1), wait for run count to change and done = 1
proc run {unit w label base rcbit donebit tmo} {
    global out
    wr $unit $w $base; after 100
    set v0 [expr "0x[rd $unit]"]; set rc0 [expr {($v0 >> $rcbit) & 0xFF}]
    wr $unit $w [expr {$base | 2}]; after 50; wr $unit $w $base
    set h ""
    for {set t 0} {$t < $tmo} {incr t} {
        after 100
        set h [rd $unit]; set v [expr "0x$h"]
        if {((($v >> $rcbit) & 0xFF) != $rc0) && ((($v >> $donebit) & 1) == 1)} break
    }
    puts $out "$unit $label [format %0${w}X $base] $h"; flush $out
}
# ---- test 2: sources [0] remote [1] start [2] fault [3] clear; probe run count [95:88], done 96
run P2 1 normal 1 88 96 50
run P2 1 fault  5 88 96 50
run P2 1 normal_again 1 88 96 50
# ---- test 4b: sources [0] remote [1] start [2] clear [5:3] k code [6] no flush [7] bad leaf [8] late
run P4B 3 off          [expr {1 | (0 << 3)}] 384 392 300
run P4B 3 k16          [expr {1 | (5 << 3)}] 384 392 300
run P4B 3 k8           [expr {1 | (4 << 3)}] 384 392 300
run P4B 3 k4           [expr {1 | (3 << 3)}] 384 392 300
run P4B 3 k2           [expr {1 | (2 << 3)}] 384 392 300
run P4B 3 k1           [expr {1 | (1 << 3)}] 384 392 300
run P4B 3 k16_noflush  [expr {1 | (5 << 3) | (1 << 6)}] 384 392 300
run P4B 3 badleaf      [expr {1 | (1 << 7)}] 384 392 300
run P4B 3 off_again    [expr {1 | (0 << 3)}] 384 392 300
# ---- test 5: sources [0] remote [1] start [10:3] run index [13:11] faults [14] warm-up rule
foreach {label flt warm} {normal 0 0 nomean 1 0 hpoff 2 0 hpoff+nomean 3 0 period19 4 0 period19+nomean 5 0
                          period19+hpoff 6 0 all3 7 0 warm+normal 0 1 warm+nomean 1 1 warm+hpoff 2 1
                          warm+hpoff+nomean 3 1 warm+period19 4 1 warm+period19+nomean 5 1
                          warm+period19+hpoff 6 1 warm+all3 7 1 normal_again 0 0} {
    run P5 4 $label [expr {1 | ($flt << 11) | ($warm << 14)}] 461 453 100
}
for {set i 0} {$i < 52} {incr i} {
    set s [expr {1 | ($i << 3)}]
    wr P5 4 $s; after 20
    puts $out "P5 run$i [format %04X $s] [rd P5]"
}
flush $out
wr P2 1 0; wr P4B 3 0; wr P5 4 0
end_insystem_source_probe
close $out
