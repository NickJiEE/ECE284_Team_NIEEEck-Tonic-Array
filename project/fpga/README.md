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
