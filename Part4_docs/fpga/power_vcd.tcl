# Power analysis driven by REAL switching activity (a VCD from RTL simulation) instead of a fixed toggle rate.
# Uses the projects already compiled by run_quartus.tcl (no recompile): only the power analyzer runs.
#
# Usage, from project/fpga:
#   quartus_sh -t power_vcd.tcl part1 1      # zero-gating corelet
#   quartus_sh -t power_vcd.tcl part1 0      # baseline corelet
#   quartus_sh -t power_vcd.tcl part1 1 kij4 # pruned workload (4 kij + 50%), zero-gating
#   quartus_sh -t power_vcd.tcl part1 0 kij4 # pruned workload, baseline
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
set tag  [lindex $argv 2]
set here [file dirname [file normalize [info script]]]
set proj corelet_${part}_zg${zg}
set pdir [file join $here $proj]
if {![file exists [file join $pdir $proj.qpf]]} { error "Compile first: quartus_sh -t run_quartus.tcl $part $zg" }

proc section {file title maxlines} {
    if {![file exists $file]} { return }
    set fh [open $file r]; set on 0
    while {[gets $fh line] >= 0} {
        if {!$on && [string match "; $title*" $line]} { set on 1 }
        if {$on} { puts "  $line"; if {[incr on] > $maxlines} { break } }
    }
    close $fh
}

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
if {$tag eq ""} { set variants [list $proj ${proj}_top] } else { set variants [list ${proj}_${tag}_top] }
foreach variant $variants {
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
    section $rpt/$proj.pow.rpt {Power Analyzer Simulation Files Read} 10
    show $rpt/$proj.pow.rpt {{signals? .*(match|not found|from simulation)}} 10
}

# leave the project in its normal (vectorless) state
project_open $proj
set_global_assignment -name POWER_USE_INPUT_FILES OFF
export_assignments
project_close
puts "\nFull reports copied to [file join $here power_vcd]/*.pow.rpt"
