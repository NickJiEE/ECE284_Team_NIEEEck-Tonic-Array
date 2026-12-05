# Part 1 Step 5: map corelet.v onto Cyclone IV GX EP4CGX150DF31I7AD (course spec: Quartus Prime 19.1).
# NOTE: the results in post-synth-results.md were produced with Quartus Prime 20.1.1 Lite, not 19.1.
# Runs synthesis, place & route, timing analysis (slow corner) and power analysis (20% input toggle rate),
# then prints Fmax and power.
#
# Usage (from this folder, on any machine with Quartus 19.1 Lite/Standard):
#   quartus_sh -t run_quartus.tcl part1 1     # Part 1 corelet, zero-gating PEs (+alpha)
#   quartus_sh -t run_quartus.tcl part1 0     # Part 1 corelet, baseline PEs
#   quartus_sh -t run_quartus.tcl part2 1     # Part 2 corelet (signed/unsigned PE mode + Y0 write-path SFU)
# Windows GUI: Tools > Tcl Scripts..., or the Tcl console: source run_quartus.tcl (edits argv defaults below).
#
# corelet has 456 (Part 1) / 729 (Part 2) signal pins; the package has ~475 user I/Os, so all data buses
# are VIRTUAL pins (clk and reset stay real pins). This is the usual way to map a block that is not a full chip.

load_package flow

set part [lindex $argv 0]; if {$part eq ""} { set part part1 }
set zg   [lindex $argv 1]; if {$zg   eq ""} { set zg 1 }
set here [file dirname [file normalize [info script]]]
if {$part eq "part1"} {
    set src [file join $here .. .. Part1_Vanilla hardware verilog]
} elseif {$part eq "part2"} {
    set src [file join $here .. .. Part2_Diff_Processing verilog]
} else { error "Unknown part: $part" }
set proj corelet_${part}_zg${zg}

file mkdir [file join $here $proj]
cd [file join $here $proj]
project_new $proj -overwrite

set_global_assignment -name FAMILY "Cyclone IV GX"
set_global_assignment -name DEVICE EP4CGX150DF31I7AD
set_global_assignment -name TOP_LEVEL_ENTITY corelet
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
foreach f [lsort [glob -directory $src *.v]] {
    set b [file tail $f]
    if {[lsearch -exact {core_tb.v core.v sram_32b_w2048.v sram_128b_w2048.v} $b] >= 0} { continue }
    set_global_assignment -name VERILOG_FILE $f
}
set_parameter -name ZERO_GATE $zg
set_global_assignment -name SDC_FILE [file join $here corelet.sdc]

foreach bus {inst xmem_q pmem_q pmem_d ymem_q ymem_d sfp_out} {
    set_instance_assignment -name VIRTUAL_PIN ON -to "${bus}\[*\]"
}
set_instance_assignment -name VIRTUAL_PIN ON -to ofifo_valid

# power analysis: vectorless, 20% toggle rate on inputs
set_global_assignment -name POWER_USE_INPUT_FILES OFF
set_global_assignment -name POWER_DEFAULT_INPUT_IO_TOGGLE_RATE "20%"
set_global_assignment -name POWER_PRESET_COOLING_SOLUTION "23 MM HEAT SINK WITH 200 LFPM AIRFLOW"
set_global_assignment -name POWER_BOARD_THERMAL_MODEL "NONE (CONSERVATIVE)"

execute_flow -compile
execute_module -tool pow
project_close

# ---------------- summary ----------------
proc grab {file pattern} {
    set out {}
    if {![file exists $file]} { return "  (missing $file)" }
    set fh [open $file r]
    set on 0
    while {[gets $fh line] >= 0} {
        if {[regexp $pattern $line]} { set on 1 }
        if {$on} { append out "  $line\n"; if {[incr on] > 8} { break } }
    }
    close $fh
    return $out
}
set rpt [file join [pwd] output_files]
puts "\n================ $proj summary ================"
puts "Fmax, slow corner (Slow 1200mV 100C Model):"
puts [grab $rpt/$proj.sta.rpt {^; Slow 1200mV 100C Model Fmax Summary}]
puts "Resources:"
puts [grab $rpt/$proj.fit.summary {Total logic elements}]
puts "Power (20% input toggle rate):"
puts [grab $rpt/$proj.pow.summary {Total Thermal Power Dissipation}]
puts "Full reports: $rpt"
