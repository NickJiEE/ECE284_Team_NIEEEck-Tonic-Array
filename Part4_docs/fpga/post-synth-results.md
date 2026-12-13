# Post-synthesis results

Tool: Quartus Prime 19.1.0 Lite Edition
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
| **part1 zg1** | **106.11 MHz** | **338.93 mW** |
| part1 zg0 | 114.84 MHz | 313.89 mW |
| part2 zg1 | 106.27 MHz | 343.11 mW |

## Required course table (Part4_docs/README.md format)

Thermal dynamic power = Quartus "Core Dynamic Thermal Power Dissipation" at 20% input toggle (static power and I/O excluded, as in the template example). Total operations = 8 x 8 MACs x 2 = 128 per cycle. GOPs/s = 128 x Fmax. TOPs/W = GOPs/s / dynamic power in mW.

| Parameter | part1 zg1 (submitted) | part1 zg0 (baseline) | part2 zg1 |
|---|---|---|---|
| Fmax | 106.11 MHz | 114.84 MHz | 106.27 MHz |
| Switching activity | 20% | 20% | 20% |
| PVT | ss-1.2V-100C | ss-1.2V-100C | ss-1.2V-100C |
| Thermal dynamic power | 208.71 mW | 184.02 mW | 212.85 mW |
| Total logic elements | 17,531 | 16,797 | 18,073 |
| Total registers | 12,063 | 11,999 | 12,063 |
| Total operations | 8x8x2 = 128 | 8x8x2 = 128 | 8x8x2 = 128 |
| GOPs/s | 13.58 | 14.70 | 13.60 |
| TOPs/W | 0.0651 | 0.0799 | 0.0639 |

## Resources

| Resource | part1 zg1 | part1 zg0 | part2 zg1 | Available |
|---|---|---|---|---|
| Logic elements | 17,531 (12%) | 16,797 (11%) | 18,073 (12%) | 149,760 |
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
| Fmax, Slow 1200mV 100C | 106.11 MHz | 114.84 MHz | 106.27 MHz |
| Fmax, Slow 1200mV -40C | 121.24 MHz | 130.62 MHz | 121.23 MHz |
| Clock target (`corelet.sdc`) | 10 ns | 10 ns | 10 ns |
| Worst-case setup slack | +0.576 ns | +1.292 ns | +0.590 ns |
| Worst-case hold slack | +0.167 ns | +0.167 ns | +0.166 ns |

## Power (mW)

| Component | part1 zg1 | part1 zg0 | part2 zg1 |
|---|---|---|---|
| Core dynamic | 208.71 | 184.02 | 212.85 |
| Core static | 119.68 | 119.63 | 119.71 |
| I/O | 10.54 | 10.24 | 10.54 |
| **Total** | **338.93** | **313.89** | **343.11** |

## Power with real switching activity (VCD), Part 1

Run: `quartus_sh -t power_vcd.tcl part1 <zero_gate>` (power analyzer only, no recompile). Stimulus is the Part 1 testbench, full layer, 1,993 cycles at 100 MHz, the same for both designs. This is an extra data point; the assignment metric is the 20% input-toggle power above.

| Component (mW) | part1 zg1 (VCD) | part1 zg0 (VCD) | zg1 - zg0 |
|---|---|---|---|
| Core dynamic | 132.02 | 117.69 | +14.33 (+12.2%) |
| Core static | 119.65 | 119.61 | +0.04 |
| I/O | 10.38 | 10.19 | +0.19 |
| **Total** | **262.04** | **247.49** | **+14.55 (+5.9%)** |

Comparison with the 20% vectorless numbers:

| Total power (mW) | 20% vectorless | VCD |
|---|---|---|
| part1 zg1 | 338.93 | 262.04 |
| part1 zg0 | 313.89 | 247.49 |

- Both VCD variants (`<proj>.vcd`, testbench hierarchy; `<proj>_top.vcd`, corelet as top scope) matched and gave identical results.
- **Coverage is partial.** Only 7,922 of the signals (25.5%) got toggle rates from the VCD; 23,141 (74.5%) were still estimated vectorless. The simulation-file table shows 8.3% unknown. Quartus still reports confidence "Low: user provided insufficient toggle rate data".
- Likely reason (not verified): the VCD records RTL signal names (including generate-block scopes like `row_num[0]` and `gen[0]`), while Quartus matches against the synthesized netlist, where combinational nodes are merged or renamed. Registers match well; much of the logic does not.
- Zero-gating still comes out higher than the baseline here, so this estimate does not show a saving from gating. Because three quarters of the signals were not driven by the VCD, it should not be read as proof that gating saves nothing either.
- Full VCD reports: `power_vcd/*.pow.rpt`. The original 20% reports are kept as `corelet_part1_zg<n>/output_files/*.pow20.rpt` and `*.pow20.summary`, because the VCD run overwrites `pow.rpt` and `pow.summary`.

### Pruned workload (4 kij + 50% pruning), VCD

Run: `quartus_sh -t power_vcd.tcl part1 <zero_gate> kij4` (VCD `corelet_part1_zg<n>_kij4_top.vcd`).

| Component (mW) | part1 zg1 (VCD, kij4) | part1 zg0 (VCD, kij4) | zg1 - zg0 |
|---|---|---|---| 
| Core dynamic | 124.10 | 110.74 | +13.36 (+12.1%) |
| Core static | 119.66 | 119.63 | +0.03 |
| I/O | 10.38 | 10.19 | +0.19 |
| **Total** | **254.13** | **240.56** | **+13.57 (+5.6%)** |

| Total power (mW) | Dense VCD | kij4 VCD | Change |
|---|---|---|---|
| part1 zg1 | 262.04 | 254.13 | -7.91 (-3.0%) |
| part1 zg0 | 247.49 | 240.56 | -6.93 (-2.8%) |

- Coverage is the same as the dense runs: 7,922 signals (25.5%, zg1) and 7,818 (25.9%, zg0) got toggle rates from the VCD. Simulation-file table: Unknown 12.7% / Toggle 44.1% (zg1), Unknown 12.8% / Toggle 43.4% (zg0). Confidence is still "Low".
- Pruning lowers power by about 3% in this estimate; zero-gating is still about 6% above the baseline.
- Reports: `power_vcd/corelet_part1_zg1_kij4_top.pow.rpt`, `power_vcd/corelet_part1_zg0_kij4_top.pow.rpt`.

### Windowed activations, VCD

Run: `quartus_sh -t power_vcd.tcl part1 <zero_gate> win` (dense) or `kij4win` (pruned).

| Total power (mW) | Dense, windowed (1,453 cycles) | Pruned, windowed (893 cycles) |
|---|---|---|
| part1 zg1 | 251.35 | 243.82 |
| part1 zg0 | 233.19 | 227.07 |

- Fewer signals got toggle rates from these VCDs (4,722 or 15.2% for zg1, 4,618 or 15.3% for zg0) than from the full-stream ones (about 25%). Part of the lower power may come from that difference, so compare with the full-stream runs with caution.

## Notes

- All three runs meet the 100 MHz target (10 ns) at the slowest corner, with positive setup and hold slack.
- **Zero-gating vs baseline (+alpha):** in this vectorless estimate, zero-gating shows higher power than the baseline (338.93 mW vs 313.89 mW, +25.0 mW, about 8.0%; dynamic +24.7 mW) and a lower Fmax (106.11 vs 114.84 MHz). It also uses about 730 more logic elements (17,531 vs 16,797), from the gating logic. The 20% toggle rate applies only to inputs and does not reflect real data sparsity, so this estimate cannot show the benefit of zero-gating. The VCD-based analysis above also shows gating higher (+14.6 mW), but only about a quarter of the signals were driven by the VCD.
- **Part 2 vs Part 1 (zg1):** Part 2 adds about 540 logic elements (+3%), +4.2 mW total power, and Fmax is essentially unchanged (106.27 vs 106.11 MHz). It has 727 virtual pins versus 454.
- Static power (about 120 mW, roughly 35% of total) is a fixed device cost in every run, so design changes only affect the dynamic portion.
- Memory bits and multipliers are 0 because the SRAMs are excluded from synthesis and the 4-bit multiplies are built in logic elements.

Source reports: `corelet_<part>_zg<n>/output_files/` (`fit.summary`, `sta.rpt`, `pow.summary`).
