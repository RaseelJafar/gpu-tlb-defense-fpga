# board_tests_p9.tcl - Phase 9 attacker-view tests over JTAG (quartus_stp -t board_tests_p9.tcl)
# Does NOT program the board: it drives instance P9 of the design already on the FPGA.
# Runs every k of this build with the detector watching the victim (SW8=0) and the attacker (SW8=1);
# for every victim-view run it reads back the round records, the fill matrix and the probe matrix.
# Compare: python tools/check_board_p9.py logs/board_results_p9.txt [MGPUSim runs dir]
set out [open "logs/board_results_p9.txt" w]
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} i] == 0} {
        puts $out "#   instances: $i"; if {[string match "*P9*" $i]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P9 instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %06X $v] }
proc probe_int {} { return [expr "0x[rd]"] }
proc rdw {base a} { wr [expr {$base | ($a << 8)}]; after 2; return [expr {([probe_int] >> 417) & ((1 << 80) - 1)}] }
set cfgs {}
foreach att {0 1} { for {set k 0} {$k < 8} {incr k} { lappend cfgs [expr {($att << 4) | ($k << 1)}] } }
foreach cfg $cfgs {
    set base [expr {1 | ($cfg << 2)}]
    wr $base; after 100
    set v0 [probe_int]; set rc0 [expr {($v0 >> 368) & 0xFF}]
    wr [expr {$base | 2}]; after 50; wr $base
    set h ""
    for {set t 0} {$t < 600} {incr t} {
        after 100
        set h [rd]; set v [expr "0x$h"]
        if {((($v >> 368) & 0xFF) != $rc0) && ((($v >> 376) & 1) == 1)} break
    }
    puts $out "cfg$cfg [format %06X $base] $h"; flush $out
    set v [expr "0x$h"]; set nr [expr {($v >> 24) & 0xFFFFFF}]
    if {(($cfg >> 4) & 1) == 0 && $nr > 0} {
        for {set r 0} {$r < $nr} {incr r} {
            set line "rec$cfg $r [rdw $base [expr {4096 | $r}]]"
            for {set g 0} {$g < 32} {incr g} { append line " [rdw $base [expr {($r << 5) | $g}]]" }
            puts $out $line
            set line "prb$cfg $r"
            for {set g 0} {$g < 32} {incr g} { append line " [rdw $base [expr {8192 | ($r << 5) | $g}]]" }
            puts $out $line
        }
        flush $out
    }
}
wr 0
end_insystem_source_probe
close $out
