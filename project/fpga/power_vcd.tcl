# Power analysis driven by REAL switching activity (a VCD from RTL simulation) instead of a fixed toggle rate.
# Uses the projects already compiled by run_quartus.tcl (no recompile): only the power analyzer runs.
#
# Usage, from project/fpga:
#   quartus_sh -t power_vcd.tcl part1 1      # zero-gating corelet
#   quartus_sh -t power_vcd.tcl part1 0      # baseline corelet
#
# The VCDs in power_vcd/ come from the Part 1 testbench (full layer, 1,993 cycles at 10 ns = 100 MHz, the
# same stimulus for both designs). Each design is analyzed twice, because Quartus may expect the VCD's
# top scope to be either the testbench (core_tb/core_instance/corelet_instance) or corelet itself:
#   <proj>.vcd      testbench hierarchy kept
#   <proj>_top.vcd  corelet_instance is the top scope
# Send back the whole printed output: the power numbers AND the signal-matching lines, which tell us
# which VCD Quartus actually used.

load_package flow

set part [lindex $argv 0]; if {$part eq ""} { set part part1 }
set zg   [lindex $argv 1]; if {$zg   eq ""} { set zg 1 }
set here [file dirname [file normalize [info script]]]
set proj corelet_${part}_zg${zg}
set pdir [file join $here $proj]
if {![file exists [file join $pdir $proj.qpf]]} { error "Compile first: quartus_sh -t run_quartus.tcl $part $zg" }

proc show {file patterns maxlines} {
    if {![file exists $file]} { puts "  (missing $file)"; return }
    set fh [open $file r]; set n 0
    while {[gets $fh line] >= 0} {
        foreach p $patterns { if {[regexp -nocase $p $line]} { puts "  $line"; incr n; break } }
        if {$n >= $maxlines} { break }
    }
    close $fh
}

cd $pdir
foreach variant [list $proj ${proj}_top] {
    set vcd [file join $here power_vcd $variant.vcd]
    if {![file exists $vcd]} { puts "missing $vcd"; continue }

    project_open $proj
    set_global_assignment -name POWER_USE_INPUT_FILES ON
    set_global_assignment -name POWER_INPUT_FILE_NAME $vcd -section_id pwr_vcd
    set_instance_assignment -name POWER_READ_INPUT_FILE pwr_vcd -to corelet
    set_global_assignment -name POWER_VCD_FILTER_GLITCHES ON
    set_global_assignment -name POWER_DEFAULT_INPUT_IO_TOGGLE_RATE "20%"
    export_assignments
    set ok [catch {execute_module -tool pow} msg]
    project_close

    set rpt [file join $pdir output_files]
    catch {file copy -force $rpt/$proj.pow.rpt [file join $here power_vcd $variant.pow.rpt]}
    puts "\n================ $variant (VCD: [file tail $vcd]) ================"
    if {$ok} { puts "  power analyzer FAILED: $msg" }
    show $rpt/$proj.pow.summary {Thermal Power|Confidence} 8
    puts "  -- signal matching --"
    show $rpt/$proj.pow.rpt {simulation file|vcd|matched|not found|toggle rate data|% of} 20
}

# leave the project in its normal (vectorless) state
project_open $proj
set_global_assignment -name POWER_USE_INPUT_FILES OFF
export_assignments
project_close
puts "\nFull reports copied to [file join $here power_vcd]/*.pow.rpt"
