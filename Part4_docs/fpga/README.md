# Step 5: mapping corelet onto Cyclone IV GX (EP4CGX150DF31I7AD)

Run on any machine with Quartus Prime 19.1 (Lite is enough; Quartus does not run on macOS):

```
cd project/fpga
quartus_sh -t run_quartus.tcl part1 1     # Part 1 corelet with zero-gating PEs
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

Only the power analyzer runs (no recompile). These committed VCDs use the **full 36-vector stream**.
To regenerate one, run this from `project/part1/sim` (`-DWINDOW=0` is required on this branch):
`iverilog -g2012 -DZG=1 -DWINDOW=0 -DPOWER_VCD='"../../fpga/power_vcd/corelet_part1_zg1.vcd"' -o pw -c ../filelist && vvp pw`.

## Power with activation windowing (branch `Brendon`)

Windowing streams only 16 of the 36 activation vectors per pass. Its address logic is in the testbench
(`core_tb.v`), so it is **not synthesized**: `corelet.v` is unchanged, and Step 5 area, Fmax and 20%
toggle power stay the same. What can be measured is power from the windowed switching activity.

### 1. Regenerate the windowed VCDs if needed (Ubuntu, from the repo root; needs Icarus Verilog and Python 3)

```bash
cd project/part1/sim
for zg in 0 1; do
  for run in "win dense" "kij4win prune_kij4_sp50"; do
    set -- $run; tag=$1; data=$2
    out="$(cd ../../fpga/power_vcd && pwd)/corelet_part1_zg${zg}_${tag}_top.vcd"
    iverilog -g2012 -DZG=$zg -DWINDOW=1 -DPOWER_VCD="\"$out\"" -o /tmp/pw.vvp -c ../filelist
    echo "== zg$zg $tag"
    (cd ../sim_alpha/$data && vvp /tmp/pw.vvp | grep -E 'total|error')
  done
done
```

Each run must print `No error detected`, with **1453** total cycles for `win` and **893** for `kij4win`.

Then make `corelet_instance` the top scope, which is what `power_vcd.tcl` expects for tagged runs:

```bash
cd ../../fpga/power_vcd
python3 - corelet_part1_zg*win_top.vcd <<'EOF'
import sys
for path in sys.argv[1:]:
    head, end, body = open(path).read().partition('$enddefinitions')
    if '$scope module core_tb $end' not in head:
        continue                                   # already converted
    for scope in ('core_tb', 'core_instance'):
        head = head.replace('$scope module %s $end\n' % scope, '', 1)
        i = head.rindex('$upscope $end\n')
        head = head[:i] + head[i + len('$upscope $end\n'):]
    open(path, 'w', newline='\n').write(head + end + body)
EOF
cd ../../..
```

### 2. Get the VCDs on the Quartus machine

The four `corelet_part1_zg*win_top.vcd` files are committed in `project/fpga/power_vcd/`, so check out
`Brendon` and pull. Step 1 is only needed to regenerate them, for example after changing the RTL,
testbench or test vectors.

### 3. Run the power analyzer (Quartus 19.1, from `project/fpga`)

```
quartus_sh -t power_vcd.tcl part1 1 win        # dense, zero-gating
quartus_sh -t power_vcd.tcl part1 0 win        # dense, baseline
quartus_sh -t power_vcd.tcl part1 1 kij4win    # pruned, zero-gating
quartus_sh -t power_vcd.tcl part1 0 kij4win    # pruned, baseline
```

If it reports `Compile first`, or the analyzer fails because the compile database is missing, compile and retry:
`quartus_sh -t run_quartus.tcl part1 1` and `quartus_sh -t run_quartus.tcl part1 0`.

### 4. Compute energy per layer

Energy (uJ) = total power (mW) x cycles x 10 ns / 1000, at 100 MHz.

| PEs | Layer | Stream | Cycles | VCD power (mW) | Energy (uJ) |
|---|---|---|---|---|---|
| Baseline | Dense | full | 1993 | 247.49 | 4.93 |
| Baseline | Dense | windowed | 1453 | 233.19 | 3.39 |
| Baseline | Pruned | full | 1193 | 240.56 | 2.87 |
| Baseline | Pruned | windowed | 893 | 227.07 | 2.03 |
| Zero-gating | Dense | full | 1993 | 262.04 | 5.22 |
| Zero-gating | Dense | windowed | 1453 | 251.35 | 3.65 |
| Zero-gating | Pruned | full | 1193 | 254.13 | 3.03 |
| Zero-gating | Pruned | windowed | 893 | 243.82 | 2.18 |

Windowed runs matched fewer signals (about 15%) than full-stream runs (about 25%), so treat their energy as rough.

If Quartus crashes with `realloc(): invalid pointer` in a container, preload a udev stub, for example
`LD_PRELOAD=/opt/udev-stub/libudev.so.1 quartus_sh ...` on the Coder workspace.

### Cautions

- **Do not overwrite the full-stream VCDs.** Windowing is on by default on this branch, so any VCD command
  without `-DWINDOW=0` records windowed activity. Keep the `win` / `kij4win` names for windowed files.
- **Energy does not have to scale with cycles.** Windowing removes work but may change the average power
  per cycle, so measure it before claiming a saving.
- **Low confidence.** Earlier VCD runs gave toggle rates to only about 25% of signals and Quartus rated
  confidence "Low". Check the signal-matching lines of each new run and report them with the power.
- **Simulator version.** A newer Icarus Verilog may also record parameters and generate indices, which the
  committed VCDs lack. In a check of the dense full-stream run (zero-gating), every signal in the committed
  VCD had the same number of changes in the new one; the extra entries changed only once, at the start.
  Quartus match percentages may still differ.
- **Corelet only.** The estimate excludes the SRAMs and any controller. The windowed address generator has
  not been built, so its area, timing and power are unknown.
- **Reports get overwritten.** Each power run replaces `output_files/<proj>.pow.rpt` and `.pow.summary`
  (a copy goes to `power_vcd/<name>.pow.rpt`), and recompiling replaces the other reports. The saved
  `.pow20.*` files hold the 20% toggle results. Check `git status` and commit only what you mean to keep.

## Filling the course FPGA table

The template table (`Part4_docs/fpga_report_table_example.png`) needs Fmax, switching activity (20%), PVT (ss-1.2V-100C), thermal dynamic power, logic elements, registers, total operations, GOPs/s and TOPs/W. Take Fmax from the slow 1200mV 100C line and the counts from the fit summary (`print_summary.tcl`). Use "Core Dynamic Thermal Power Dissipation" from `output_files/*.pow20.summary` as the dynamic power. Then:

- Total operations = 8 x 8 MACs x 2 = 128 per cycle
- GOPs/s = 128 x Fmax (MHz) / 1000
- TOPs/W = GOPs/s / dynamic power (mW)

Filled-in values for every run are in `post-synth-results.md`. Course-format images of the table are `Part4_docs/fpga_table_zero_gating.png` (submitted design) and `fpga_table_vanilla.png` (baseline PEs).
