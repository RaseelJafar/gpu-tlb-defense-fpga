# board_tests_p7.tcl - Phase 7 live loop tests over JTAG (quartus_stp -t board_tests_p7.tcl)
# Does NOT program the board: it drives instance P7 of the design already on the FPGA,
# runs all 64 switch settings and logs the counters. Compare: python tools/check_board_p7.py
set out [open "logs/board_results_p7.txt" w]
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} i] == 0} {
        puts $out "#   instances: $i"; if {[string match "*P7*" $i]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P7 instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %02X $v] }
for {set cfg 0} {$cfg < 64} {incr cfg} {
    set base [expr {1 | ($cfg << 2)}]
    wr $base; after 100
    set v0 [expr "0x[rd]"]; set rc0 [expr {($v0 >> 384) & 0xFF}]
    wr [expr {$base | 2}]; after 50; wr $base
    set h ""
    for {set t 0} {$t < 300} {incr t} {
        after 100
        set h [rd]; set v [expr "0x$h"]
        if {((($v >> 384) & 0xFF) != $rc0) && ((($v >> 392) & 1) == 1)} break
    }
    puts $out "cfg$cfg [format %02X $base] $h"; flush $out
}
wr 0
end_insystem_source_probe
close $out
