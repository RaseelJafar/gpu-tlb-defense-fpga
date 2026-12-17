# board_tests.tcl - Phase 4b tests run over JTAG (quartus_stp -t board_tests.tcl)
# Sets the design's In-System Sources (rotation, faults, start), waits for the run
# to finish, reads the 400-bit probe bus and logs it. Nothing is guessed: every
# number in logs/board_results_all.txt was counted by the FPGA.
set out [open "logs/board_results_all.txt" w]
puts $out "# label sources_hex probe_hex (probe: 16 x 24-bit counters LSB first, then run_count, flags)"

# find the cable and the FPGA device that holds instance P4B
set hw ""
foreach h [get_hardware_names] { puts $out "# cable: $h"; if {$hw eq "" || [string match "*SoC*" $h]} { set hw $h } }
set dev ""
foreach d [get_device_names -hardware_name $hw] {
    puts $out "# device: $d"
    if {[catch {get_insystem_source_probe_instance_info -device_name $d -hardware_name $hw} info] == 0} {
        puts $out "#   instances: $info"
        if {[string match "*P4B*" $info]} { set dev $d }
    }
}
if {$dev eq ""} { puts $out "ERROR no P4B instance found"; close $out; exit 1 }
start_insystem_source_probe -device_name $dev -hardware_name $hw

proc rd {} { return [read_probe_data -instance_index 0 -value_in_hex] }
proc wr {v} { write_source_data -instance_index 0 -value_in_hex -value [format %03X $v] }

proc run_test {label code nofl bad late} {
    global out
    set base [expr {1 | ($code << 3) | ($nofl << 6) | ($bad << 7) | ($late << 8)}]
    wr $base
    after 100
    set v0 [expr "0x[rd]"]
    set rc0 [expr {($v0 >> 384) & 0xFF}]
    wr [expr {$base | 2}]
    after 100
    wr $base
    set h ""
    for {set t 0} {$t < 300} {incr t} {
        after 100
        set h [rd]
        set v [expr "0x$h"]
        if {((($v >> 384) & 0xFF) != $rc0) && ((($v >> 392) & 1) == 1)} break
    }
    puts $out "$label [format %03X $base] $h"
    flush $out
}

run_test off_sw70_sw80_sw90 0 0 0 0
run_test k16_sw70_sw80_sw90 5 0 0 0
run_test k8_sw70_sw80_sw90 4 0 0 0
run_test k4_sw70_sw80_sw90 3 0 0 0
run_test k2_sw70_sw80_sw90 2 0 0 0
run_test k1_sw70_sw80_sw90 1 0 0 0
run_test off_sw70_sw80_sw91 0 1 0 0
run_test k16_sw70_sw80_sw91 5 1 0 0
run_test k8_sw70_sw80_sw91 4 1 0 0
run_test k4_sw70_sw80_sw91 3 1 0 0
run_test k2_sw70_sw80_sw91 2 1 0 0
run_test k1_sw70_sw80_sw91 1 1 0 0
run_test off_sw70_sw81_sw90 0 0 0 1
run_test k16_sw70_sw81_sw90 5 0 0 1
run_test k8_sw70_sw81_sw90 4 0 0 1
run_test k4_sw70_sw81_sw90 3 0 0 1
run_test k2_sw70_sw81_sw90 2 0 0 1
run_test k1_sw70_sw81_sw90 1 0 0 1
run_test off_sw70_sw81_sw91 0 1 0 1
run_test k16_sw70_sw81_sw91 5 1 0 1
run_test k8_sw70_sw81_sw91 4 1 0 1
run_test k4_sw70_sw81_sw91 3 1 0 1
run_test k2_sw70_sw81_sw91 2 1 0 1
run_test k1_sw70_sw81_sw91 1 1 0 1
run_test off_sw71_sw80_sw90 0 0 1 0
run_test k16_sw71_sw80_sw90 5 0 1 0
run_test k8_sw71_sw80_sw90 4 0 1 0
run_test k4_sw71_sw80_sw90 3 0 1 0
run_test k2_sw71_sw80_sw90 2 0 1 0
run_test k1_sw71_sw80_sw90 1 0 1 0
run_test off_sw71_sw80_sw91 0 1 1 0
run_test k16_sw71_sw80_sw91 5 1 1 0
run_test k8_sw71_sw80_sw91 4 1 1 0
run_test k4_sw71_sw80_sw91 3 1 1 0
run_test k2_sw71_sw80_sw91 2 1 1 0
run_test k1_sw71_sw80_sw91 1 1 1 0
run_test off_sw71_sw81_sw90 0 0 1 1
run_test k16_sw71_sw81_sw90 5 0 1 1
run_test k8_sw71_sw81_sw90 4 0 1 1
run_test k4_sw71_sw81_sw90 3 0 1 1
run_test k2_sw71_sw81_sw90 2 0 1 1
run_test k1_sw71_sw81_sw90 1 0 1 1
run_test off_sw71_sw81_sw91 0 1 1 1
run_test k16_sw71_sw81_sw91 5 1 1 1
run_test k8_sw71_sw81_sw91 4 1 1 1
run_test k4_sw71_sw81_sw91 3 1 1 1
run_test k2_sw71_sw81_sw91 2 1 1 1
run_test k1_sw71_sw81_sw91 1 1 1 1
wr 0
end_insystem_source_probe
close $out
