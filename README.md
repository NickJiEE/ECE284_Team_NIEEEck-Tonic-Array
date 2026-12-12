# VGG16-Systolic-FPGA

ECE 284 (Fall 2026) project by team **NIEEEck Tonic Array**: Nick Ji, Brendon Cheng, Alan Aquino, Gordon Yang, Mustahsin Zarif.

A 4-bit quantized VGG16 runs one layer on an 8x8 weight-stationary systolic array written in Verilog. The array is mapped onto a Cyclone IV GX FPGA, and the same array also processes video frames differentially.

## Results

| | Result |
|---|---|
| Accuracy (4-bit weights and activations, CIFAR-10) | 92.70%, with `features[27]` squeezed to 8 in / 8 out channels and no BatchNorm |
| psum_recovered vs the next layer's input | max error 3.6e-7 |
| Part 1 RTL | 0 mismatches; 1,993 cycles per layer with the full 36-vector stream (`-DWINDOW=0`), 1,453 with the default activation windowing |
| Fmax, slow corner (Slow 1200mV 100C) | 114.84 MHz baseline PEs, 106.11 MHz zero-gating PEs (target 100 MHz) |
| Power, 20% toggle rate | 313.89 mW baseline, 338.93 mW zero-gating |
| Throughput and efficiency (course table: 128 ops/cycle x Fmax; dynamic power at 20%) | 13.58 GOPs/s and 0.0651 TOPs/W zero-gating; 14.70 GOPs/s and 0.0799 TOPs/W baseline |
| Power, switching activity from simulation | 247.49 mW baseline, 262.04 mW zero-gating |
| +alpha (4 kij + 50% pruning, plus windowing) | 92.65% accuracy; pruning alone −40% cycles (1,193), pruning + windowing −55.2% (893) |
| Part 2 (differential frames) | 5 passes instead of 8, 4,250 vs 6,800 cycles (−37%). Unsigned 8-bit frames (X0 nibbles zero-extended, ΔX = sat4(Xi − X0)): all ΔX lie in [−7, 7], so 0% saturation and Y1–Y3 equal the full-precision W×Xi exactly. 0 errors on 2,048 checked vectors |

Quartus Prime 19.1 Lite, device EP4CGX150DF31I7AD. Full Quartus numbers and the required course table (GOPs/s, TOPs/W) are in [`Part4_docs/fpga/post-synth-results.md`](Part4_docs/fpga/post-synth-results.md).

## Our +alpha

We cut wasted work at three levels and measured all three. Activation windowing (testbench addressing only, `WINDOW=1` by default) streams 16 of the 36 vectors per pass, taking a pass from 184 to 124 cycles with bit-identical outputs: 1,993 → 1,453 dense and 1,193 → 893 pruned.

- **Pruning with pass skipping (the gain).** Each kernel position (kij) is one 184-cycle pass, of which only 36 cycles compute. `prune_finetune.py` zeroes whole kernel positions plus 50% of the remaining weights and fine-tunes. The testbench skips any kij whose 8x8 weight tile is all zero (`kij_active.txt`), saving 200 cycles each. At 4 pruned positions: 40% fewer cycles and 42% less energy per layer, at 92.65% accuracy. Three fine-tuning seeds give 92.51-92.58% (mean of the last 10 epochs) versus 92.61% for the same 40-epoch fine-tuning without pruning, so the cost is about 0.1%, within epoch-to-epoch noise (about ±0.1%). Reported accuracies are the best test-set epoch (no separate validation split), which flatters every configuration by about 0.1%.
- **Zero-gating PE (built and measured, an ASIC technique).** With `ZERO_GATE=1`, a zero activation sends only a 1-bit flag east, and a zero weight isolates the multiplier. The psum passes straight through. This cuts multiplier switching by 31% in simulation. On the FPGA, though, it costs about 6% more power and 7% Fmax, because a 4-bit multiplier is tiny there and registers can't be clock-gated.

## Repository layout

| Path | Contents |
|---|---|
| `Part1_Vanilla/software/models/vgg_quant.py` | `VGG16_quant_squeeze` model; `quant_layer.py` applies an optional pruning mask |
| `Part1_Vanilla/software/train_squeeze.py` | QAT training (use `--lr 0.02 --seed 1`; `--resume` continues a run) |
| `Part1_Vanilla/software/export_squeeze.py` | psum_recovered check and Part 1 test vectors (TF32 disabled) |
| `Part3_Alphas/alpha1/software/prune_finetune.py` | kij and unstructured pruning, then fine-tuning |
| `Part2_Diff_Processing/sim/gen_part2.py` | Part 2 stimulus and expected outputs |
| `Part1_Vanilla/hardware/verilog` | `core.v` (corelet + SRAMs), `corelet.v` (L0, 8x8 MAC array, OFIFO, SFU), `core_tb.v` |
| `Part1_Vanilla/hardware/sim` | Dense-model vectors and expected `psum.txt` |
| `Part3_Alphas/alpha1/hardware/sim_alpha`, `run_alpha.py` | Vectors for every pruned model and `results.json` (accuracy, cycles, toggles) |
| `Part2_Diff_Processing/verilog`, `sim` | Part 2 RTL (signed/unsigned PE mode, write-path SFU, Y0 SRAM bank) and vectors |
| `Part4_docs/fpga` | Quartus scripts, VCD power flow, reports; see its [README](Part4_docs/fpga/README.md) |
| `Part2_Diff_Processing/sim/frames` | Provided frames X0–X3 (must be the updated unsigned 8-bit files; `gen_part2.py` rejects the old signed ones) |

## How to run

Run each command block from the repository root unless stated otherwise.

Baseline simulation:
```
cd Part1_Vanilla/hardware/sim
iverilog -g2012 -o compiled -c filelist
vvp compiled
```
Differential simulation:
```
cd Part2_Diff_Processing/sim
iverilog -g2012 -o compiled -c filelist
vvp compiled
```
Alpha experiments (requires trained checkpoints):
```
cd Part3_Alphas/alpha1/hardware
python run_alpha.py
```
Regenerate baseline vectors:
```
cd Part1_Vanilla/software
python export_squeeze.py --ckpt result/vgg16_quant_squeeze_lr002/model_best.pth.tar --out ../hardware/sim
```
Regenerate differential vectors:
```
cd Part2_Diff_Processing/sim
python gen_part2.py
```
FPGA flow:
```
cd Part4_docs/fpga
quartus_sh -t run_quartus.tcl part1 0
quartus_sh -t power_vcd.tcl part1 0
```

Model checkpoints and the CIFAR-10 data are not committed because they're too large. Retrain with `train_squeeze.py`, then run `prune_finetune.py` for the pruned models.

## Final submission organization

- `Part1_Vanilla`: training notebook, model code, baseline RTL and simulation inputs. Run simulation from `hardware/sim` with `iverilog -g2012 -o compiled -c filelist` then `vvp compiled`.
- `Part2_Diff_Processing`: self-contained differential RTL, simulation vectors, source frames and `sim/gen_part2.py` (run from `sim`).
- `Part3_Alphas/alpha1`: pruning and zero-gating experiments, self-contained software and hardware; run `python run_alpha.py` from `hardware` after producing checkpoints in its `software/result`.
- `Part3_Alphas/alpha2/hardware/asic`: draft Tiny Tapeout port, with its own README and tests.
- `Part4_docs`: FPGA flow/results and preserved course reference files.

### Still required before submission

Export the executed training notebook to PDF. Add the four team-named PDFs required by `Part4_docs/README.md`. Confirm the required `ECE284_Team_<Teamname>` remote repository name and the instructor's submission-tag instructions before pushing a final tag. Measured FPGA results use Quartus 19.1.0 Lite, the version the template requests.
