# Print Fmax / resources / power from an already-compiled run (no recompile).
# Usage: quartus_sh -t print_summary.tcl part1 1      (same arguments as run_quartus.tcl)
set part [lindex $argv 0]; if {$part eq ""} { set part part1 }
set zg   [lindex $argv 1]; if {$zg   eq ""} { set zg 1 }
set here [file dirname [file normalize [info script]]]
set proj corelet_${part}_zg${zg}
set rpt  [file join $here $proj output_files]
proc grab {file pattern} {
    if {![file exists $file]} { return "  (missing $file)" }
    set out {}; set on 0
    set fh [open $file r]
    while {[gets $fh line] >= 0} {
        if {!$on && [regexp $pattern $line]} { set on 1 }
        if {$on} { append out "  $line\n"; if {[incr on] > 8} { break } }
    }
    close $fh
    return $out
}
puts "================ $proj summary ================"
puts "Fmax, slow corner (Slow 1200mV 100C Model):"
puts [grab $rpt/$proj.sta.rpt {^; Slow 1200mV 100C Model Fmax Summary}]
puts "Resources:"
puts [grab $rpt/$proj.fit.summary {Total logic elements}]
puts "Power (20% input toggle rate):"
puts [grab $rpt/$proj.pow.summary {Total Thermal Power Dissipation}]
