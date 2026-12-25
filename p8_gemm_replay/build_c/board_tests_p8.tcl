# board_tests_p8.tcl - Phase 8 GEMM replay tests over JTAG (quartus_stp -t board_tests_p8.tcl)
# Does NOT program the board: it drives instance P8 of the design already on the FPGA.
# Runs every exact stream in this build and the what-if mode with every k (benign and attack);
# for every benign run it reads back the whole fill matrix and the round records.
# Compare: python tools/check_board_p8.py
set out [open "logs/board_results_p8.txt" w]
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} i] == 0} {
        puts $out "#   instances: $i"; if {[string match "*P8*" $i]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P8 instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %06X $v] }
proc probe_int {} { return [expr "0x[rd]"] }
set cfgs {}
foreach atk {0 1} { foreach ex {1 0} { for {set k 0} {$k < 8} {incr k} { lappend cfgs [expr {($atk << 4) | ($k << 1) | $ex}] } } }
foreach cfg $cfgs {
    set base [expr {1 | ($cfg << 2)}]
    wr $base; after 100
    set v0 [probe_int]; set rc0 [expr {($v0 >> 360) & 0xFF}]
    wr [expr {$base | 2}]; after 50; wr $base
    set h ""
    for {set t 0} {$t < 600} {incr t} {
        after 100
        set h [rd]; set v [expr "0x$h"]
        if {((($v >> 360) & 0xFF) != $rc0) && ((($v >> 368) & 1) == 1)} break
    }
    puts $out "cfg$cfg [format %06X $base] $h"; flush $out
    set v [expr "0x$h"]; set nr [expr {($v >> 24) & 0xFFFFFF}]
    if {(($cfg >> 4) & 1) == 0 && $nr > 0} {
        for {set r 0} {$r < $nr} {incr r} {
            set line "rec$cfg $r"
            wr [expr {$base | ((4096 | $r) << 8)}]; after 2
            append line " [expr {([probe_int] >> 409) & ((1 << 80) - 1)}]"
            for {set g 0} {$g < 32} {incr g} {
                wr [expr {$base | ((($r << 5) | $g) << 8)}]; after 2
                append line " [expr {([probe_int] >> 409) & ((1 << 80) - 1)}]"
            }
            puts $out $line
        }
        flush $out
    }
}
wr 0
end_insystem_source_probe
close $out
