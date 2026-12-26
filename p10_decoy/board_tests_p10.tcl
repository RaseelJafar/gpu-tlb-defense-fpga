# board_tests_p10.tcl - Phase 10 decoy tests over JTAG (quartus_stp -t board_tests_p10.tcl)
# Does NOT program the board: it drives instance P10 of the design already on the FPGA.
# Runs cfg 0-8 (clean; decoy strength 0.25/0.5/1/2 with PoC draws A and B) and reads back every
# fingerprint's probe row (16 words x 16 sets x 4 bits).
# Compare: python tools/check_board_p10.py logs/board_results_p10.txt; score: tools/metrics_p10.py
set out [open "logs/board_results_p10.txt" w]
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} i] == 0} {
        puts $out "#   instances: $i"; if {[string match "*P10*" $i]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P10 instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %05X $v] }
proc probe_int {} { return [expr "0x[rd]"] }
proc rdw {base a} { wr [expr {$base | ($a << 6)}]; after 2; return [expr {([probe_int] >> 303) & ((1 << 64) - 1)}] }
for {set cfg 0} {$cfg < 9} {incr cfg} {
    set base [expr {1 | ($cfg << 2)}]
    wr $base; after 100
    set v0 [probe_int]; set rc0 [expr {($v0 >> 288) & 0xFF}]
    wr [expr {$base | 2}]; after 50; wr $base
    set h ""
    for {set t 0} {$t < 300} {incr t} {
        after 100
        set h [rd]; set v [expr "0x$h"]
        if {((($v >> 288) & 0xFF) != $rc0) && ((($v >> 296) & 1) == 1)} break
    }
    puts $out "cfg$cfg [format %05X $base] $h"; flush $out
    set v [expr "0x$h"]; set nr [expr {($v >> 24) & 0xFFFFFF}]
    for {set r 0} {$r < $nr} {incr r} {
        set line "prb$cfg $r"
        for {set g 0} {$g < 16} {incr g} { append line " [rdw $base [expr {($r << 4) | $g}]]" }
        puts $out $line
    }
    flush $out
}
wr 0
end_insystem_source_probe
close $out
