# Post-synthesis results

Tool: Quartus Prime 20.1.1 Lite Edition
Device: Cyclone IV GX EP4CGX150DF31I7AD (final timing and power models)
Top-level entity: `corelet`
Power: vectorless, 20% toggle rate on inputs. Quartus rates confidence as "Low: user provided insufficient toggle rate data".

Runs (`quartus_sh -t run_quartus.tcl <part> <zero_gate>`):

| Run | Design |
|---|---|
| `part1 1` | Part 1 corelet, zero-gating PEs (submitted design) |
| `part1 0` | Part 1 corelet, baseline PEs |
| `part2 1` | Part 2 corelet (signed/unsigned PE mode + Y0 write-path SFU) |

## Final numbers

| Run | Fmax, slow corner (1200mV 100C) | Total power (20% input toggle) |
|---|---|---|
| **part1 zg1** | **105.59 MHz** | **335.69 mW** |
| part1 zg0 | 113.01 MHz | 314.50 mW |
| part2 zg1 | 105.67 MHz | 346.36 mW |

## Resources

| Resource | part1 zg1 | part1 zg0 | part2 zg1 | Available |
|---|---|---|---|---|
| Logic elements | 17,547 (12%) | 16,796 (11%) | 18,066 (12%) | 149,760 |
| Combinational functions | 12,488 (8%) | 11,748 (8%) | 13,036 (9%) | 149,760 |
| Dedicated logic registers | 12,063 (8%) | 11,999 (8%) | 12,063 (8%) | 149,760 |
| Memory bits | 0 | 0 | 0 | 6,635,520 |
| Embedded 9-bit multipliers | 0 | 0 | 0 | 720 |
| Real pins | 2 | 2 | 2 | 508 |
| Virtual pins | 454 | 454 | 727 | - |
| PLLs | 0 | 0 | 0 | 8 |

`clk` and `reset` are real pins; all data buses are virtual pins.

## Timing

| Item | part1 zg1 | part1 zg0 | part2 zg1 |
|---|---|---|---|
| Fmax, Slow 1200mV 100C | 105.59 MHz | 113.01 MHz | 105.67 MHz |
| Fmax, Slow 1200mV -40C | 119.7 MHz | 128.8 MHz | 120.13 MHz |
| Clock target (`corelet.sdc`) | 10 ns | 10 ns | 10 ns |
| Worst-case setup slack | +0.529 ns | +1.151 ns | +0.537 ns |
| Worst-case hold slack | +0.160 ns | +0.167 ns | +0.167 ns |

## Power (mW)

| Component | part1 zg1 | part1 zg0 | part2 zg1 |
|---|---|---|---|
| Core dynamic | 205.79 | 184.62 | 216.09 |
| Core static | 119.67 | 119.64 | 119.73 |
| I/O | 10.24 | 10.24 | 10.54 |
| **Total** | **335.69** | **314.50** | **346.36** |

## Power with real switching activity (VCD), Part 1

Run: `quartus_sh -t power_vcd.tcl part1 <zero_gate>` (power analyzer only, no recompile). Stimulus is the Part 1 testbench, full layer, 1,993 cycles at 100 MHz, the same for both designs. This is an extra data point; the assignment metric is the 20% input-toggle power above.

| Component (mW) | part1 zg1 (VCD) | part1 zg0 (VCD) | zg1 - zg0 |
|---|---|---|---|
| Core dynamic | 130.41 | 114.89 | +15.52 (+13.5%) |
| Core static | 119.64 | 119.62 | +0.02 |
| I/O | 10.19 | 10.19 | 0 |
| **Total** | **260.25** | **244.71** | **+15.54 (+6.4%)** |

Comparison with the 20% vectorless numbers:

| Total power (mW) | 20% vectorless | VCD |
|---|---|---|
| part1 zg1 | 335.69 | 260.25 |
| part1 zg0 | 314.50 | 244.71 |

- Both VCD variants (`<proj>.vcd`, testbench hierarchy; `<proj>_top.vcd`, corelet as top scope) matched and gave identical results.
- **Coverage is partial.** Only 7,922 of the signals (25.5%) got toggle rates from the VCD; 23,148 (74.5%) were still estimated vectorless. The simulation-file table shows 8.3% unknown. Quartus still reports confidence "Low: user provided insufficient toggle rate data".
- Likely reason (not verified): the VCD records RTL signal names (including generate-block scopes like `row_num[0]` and `gen[0]`), while Quartus matches against the synthesized netlist, where combinational nodes are merged or renamed. Registers match well; much of the logic does not.
- Zero-gating still comes out higher than the baseline here, so this estimate does not show a saving from gating. Because three quarters of the signals were not driven by the VCD, it should not be read as proof that gating saves nothing either.
- Full VCD reports: `power_vcd/*.pow.rpt`. The original 20% reports are kept as `corelet_part1_zg<n>/output_files/*.pow20.rpt` and `*.pow20.summary`, because the VCD run overwrites `pow.rpt` and `pow.summary`.

### Pruned workload (4 kij + 50% pruning), VCD

Run: `quartus_sh -t power_vcd.tcl part1 <zero_gate> kij4` (VCD `corelet_part1_zg<n>_kij4_top.vcd`).

| Component (mW) | part1 zg1 (VCD, kij4) | part1 zg0 (VCD, kij4) | zg1 - zg0 |
|---|---|---|---| 
| Core dynamic | 122.38 | 107.77 | +14.61 (+13.6%) |
| Core static | 119.66 | 119.64 | +0.02 |
| I/O | 10.19 | 10.19 | 0 |
| **Total** | **252.23** | **237.60** | **+14.63 (+6.2%)** |

| Total power (mW) | Dense VCD | kij4 VCD | Change |
|---|---|---|---|
| part1 zg1 | 260.25 | 252.23 | -8.02 (-3.1%) |
| part1 zg0 | 244.71 | 237.60 | -7.11 (-2.9%) |

- Coverage is the same as the dense runs: 7,922 signals (25.5%, zg1) and 7,818 (25.8%, zg0) got toggle rates from the VCD. Simulation-file table: Unknown 12.7% / Toggle 44.1% (zg1), Unknown 12.8% / Toggle 43.4% (zg0). Confidence is still "Low".
- Pruning lowers power by about 3% in this estimate; zero-gating is still about 6% above the baseline.
- Reports: `power_vcd/corelet_part1_zg1_kij4_top.pow.rpt`, `power_vcd/corelet_part1_zg0_kij4_top.pow.rpt`.

## Notes

- All three runs meet the 100 MHz target (10 ns) at the slowest corner, with positive setup and hold slack.
- **Zero-gating vs baseline (+alpha):** in this vectorless estimate, zero-gating shows higher power than the baseline (335.69 mW vs 314.50 mW, +21.2 mW, about 6.7%; dynamic +21.2 mW) and a lower Fmax (105.59 vs 113.01 MHz). It also uses about 750 more logic elements (17,547 vs 16,796), from the gating logic. The 20% toggle rate applies only to inputs and does not reflect real data sparsity, so this estimate cannot show the benefit of zero-gating. The VCD-based analysis above also shows gating higher (+15.5 mW), but only about a quarter of the signals were driven by the VCD.
- **Part 2 vs Part 1 (zg1):** Part 2 adds about 520 logic elements (+3%), +10.7 mW total power, and Fmax is essentially unchanged (105.67 vs 105.59 MHz). It has 727 virtual pins versus 454.
- Static power (about 120 mW, roughly 35% of total) is a fixed device cost in every run, so design changes only affect the dynamic portion.
- Memory bits and multipliers are 0 because the SRAMs are excluded from synthesis and the 4-bit multiplies are built in logic elements.

Source reports: `corelet_<part>_zg<n>/output_files/` (`fit.summary`, `sta.rpt`, `pow.summary`).
