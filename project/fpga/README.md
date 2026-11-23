# Step 5: mapping corelet onto Cyclone IV GX (EP4CGX150DF31I7AD)

Run on any machine with Quartus Prime 19.1 (Lite is enough; Quartus does not run on macOS):

```
cd project/fpga
quartus_sh -t run_quartus.tcl part1 1     # Part 1 corelet with zero-gating PEs (submitted design)
quartus_sh -t run_quartus.tcl part1 0     # same corelet, baseline PEs (for the +alpha power comparison)
quartus_sh -t run_quartus.tcl part2 1     # Part 2 corelet (optional)
```

Each run creates `corelet_<part>_zg<0|1>/` and prints, at the end:
- **Fmax** at the slow corner ("Slow 1200mV 100C Model Fmax Summary")
- logic elements / registers used
- **Total Thermal Power Dissipation** (vectorless, 20% input toggle rate)

Notes
- All data buses are virtual pins (corelet has 456 / 729 signal pins vs ~475 user I/Os); `clk` and `reset` are real pins.
- The 10 ns clock in `corelet.sdc` is only a target; report the Fmax value.
- Already compiled? `quartus_sh -t print_summary.tcl part1 1` prints the summary again without recompiling.
- Pre-checked with Yosys: both corelets synthesize with no latches (~12.2k flip-flops, mostly L0/OFIFO).

## Power from real switching activity (VCD)

The vectorless estimate assumes every input toggles 20% of the time, so it cannot see that 76% of our
operands are zero. `power_vcd/` holds switching activity recorded from RTL simulation of the full layer
(same stimulus for both designs, 100 MHz clock). After the normal compile, run:

```
quartus_sh -t power_vcd.tcl part1 1     # zero-gating
quartus_sh -t power_vcd.tcl part1 0     # baseline
quartus_sh -t power_vcd.tcl part1 1 kij4   # pruned workload (4 kij + 50%), zero-gating
quartus_sh -t power_vcd.tcl part1 0 kij4   # pruned workload, baseline
```

Only the power analyzer runs (no recompile). Regenerate the VCDs from `project/part1/sim` with
`iverilog -g2012 -DZG=1 -DPOWER_VCD='"../../fpga/power_vcd/corelet_part1_zg1.vcd"' -o pw -c ../filelist && vvp pw`.
