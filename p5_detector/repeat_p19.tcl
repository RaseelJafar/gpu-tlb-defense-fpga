# board_tests.tcl - Phase 5 detector tests over JTAG (quartus_stp -t board_tests.tcl)
# Runs all 168 detector runs in normal mode and in the 7 fault modes, reads the
# counters, then reads the 168 per-run records. Every number is counted by the FPGA.
set out [open "logs/repeat_p19.txt" w]
puts $out "# label sources_hex probe_hex  (probe layout in PHASE5_SUMMARY.md)"
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} info] == 0} {
        puts $out "#   instances: $info"
        if {[string match "*P5*" $info]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P5 instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw
proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %04X $v] }
proc run_mode {label flt} {
    global out
    set base [expr {1 | ($flt << 11)}]
    wr $base; after 100
    set v0 [expr "0x[rd]"]; set rc0 [expr {($v0 >> 461) & 0xFF}]
    wr [expr {$base | 2}]; after 50; wr $base
    set h ""
    for {set t 0} {$t < 100} {incr t} {
        after 100
        set h [rd]; set v [expr "0x$h"]
        if {((($v >> 461) & 0xFF) != $rc0) && ((($v >> 453) & 1) == 1)} break
    }
    puts $out "$label [format %04X $base] $h"; flush $out
}
run_mode period19_a 4
for {set i 0} {$i < 30} {incr i} { after 30; puts $out "reread$i 2001 [rd]" }
run_mode normal_a 0
for {set i 0} {$i < 30} {incr i} { after 30; puts $out "rereadN$i 0001 [rd]" }
flush $out
wr 0
end_insystem_source_probe
close $out
