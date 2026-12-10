# VGG16-Systolic-FPGA

ECE 284 (Fall 2026) project by team **NIEEEck Tonic Array**: Nick Ji, Brendon Chang, Alan Aquino, Gordon Yang, Mustahsin Zarif.

A 4-bit quantized VGG16 runs one layer on an 8x8 weight-stationary systolic array written in Verilog. The array is mapped onto a Cyclone IV GX FPGA, and the same array also processes video frames differentially.

## Results

| | Result |
|---|---|
| Accuracy (4-bit weights and activations, CIFAR-10) | 92.70%, with `features[27]` squeezed to 8 in / 8 out channels and no BatchNorm |
| psum_recovered vs the next layer's input | max error 3.6e-7 |
| Part 1 RTL | 0 mismatches, 1,993 cycles per layer |
| Fmax, slow corner (Slow 1200mV 100C) | 113.01 MHz baseline PEs, 105.59 MHz zero-gating PEs (target 100 MHz) |
| Power, 20% toggle rate | 314.50 mW baseline, 335.69 mW zero-gating |
| Power, switching activity from simulation | 244.71 mW baseline, 260.25 mW zero-gating |
| +alpha (4 kij + 50% pruning) | 92.65% accuracy, −40% cycles, −42% energy per layer |
| Part 2 (differential frames) | 5 passes instead of 8, 4,250 vs 6,800 cycles (−37%). Unsigned 8-bit frames (X0 nibbles zero-extended, ΔX = sat4(Xi − X0)): all ΔX lie in [−7, 7], so 0% saturation and Y1–Y3 equal the full-precision W×Xi exactly. 0 errors on 2,048 checked vectors |

Quartus Prime 20.1.1 Lite, device EP4CGX150DF31I7AD. Full Quartus numbers are in [`project/fpga/post-synth-results.md`](project/fpga/post-synth-results.md).

## Our +alpha

We cut wasted work at two levels and measured both.

- **Pruning with pass skipping (the gain).** Each kernel position (kij) is one 184-cycle pass, of which only 36 cycles compute. `prune_finetune.py` zeroes whole kernel positions plus 50% of the remaining weights and fine-tunes. The testbench skips any kij whose 8x8 weight tile is all zero (`kij_active.txt`), saving 200 cycles each. At 4 pruned positions: 40% fewer cycles and 42% less energy per layer, at 92.65% accuracy. Three fine-tuning seeds give 92.51-92.58% (mean of the last 10 epochs) versus 92.61% for the same 40-epoch fine-tuning without pruning, so the cost is about 0.1%, within epoch-to-epoch noise (about ±0.1%). Reported accuracies are the best test-set epoch (no separate validation split), which flatters every configuration by about 0.1%.
- **Zero-gating PE (built and measured, an ASIC technique).** With `ZERO_GATE=1`, a zero activation sends only a 1-bit flag east, and a zero weight isolates the multiplier. The psum passes straight through. This cuts multiplier switching by 31% in simulation. On the FPGA, though, it costs about 6% more power and 7% Fmax, because a 4-bit multiplier is tiny there and registers can't be clock-gated.

## Repository layout

| Path | Contents |
|---|---|
| `software/models/vgg_quant.py` | `VGG16_quant_squeeze` model; `quant_layer.py` applies an optional pruning mask |
| `software/train_squeeze.py` | QAT training (use `--lr 0.02 --seed 1`; `--resume` continues a run) |
| `software/export_squeeze.py` | psum_recovered check and Part 1 test vectors (TF32 disabled) |
| `software/prune_finetune.py` | kij and unstructured pruning, then fine-tuning |
| `software/gen_part2.py` | Part 2 stimulus and expected outputs |
| `project/part1/verilog` | `core.v` (corelet + SRAMs), `corelet.v` (L0, 8x8 MAC array, OFIFO, SFU), `core_tb.v` |
| `project/part1/sim` | Dense-model vectors and expected `psum.txt` |
| `project/part1/sim_alpha`, `run_alpha.py` | Vectors for every pruned model and `results.json` (accuracy, cycles, toggles) |
| `project/part2/verilog`, `sim` | Part 2 RTL (signed/unsigned PE mode, write-path SFU, Y0 SRAM bank) and vectors |
| `project/fpga` | Quartus scripts, VCD power flow, reports; see its [README](project/fpga/README.md) |
| `project/differential_input_batch` | Provided frames X0–X3 (must be the updated unsigned 8-bit files; `gen_part2.py` rejects the old signed ones) |

## How to run

**Simulation** (Icarus Verilog):

```
cd project/part1/sim
iverilog -g2012 -o compiled -c ../filelist && vvp compiled               # zero-gating PEs (default)
iverilog -g2012 -DZG=0 -o compiled -c ../filelist && vvp compiled        # baseline PEs
#   add -DTOGGLE_STATS to print multiplier switching counts

cd project/part1 && python3 run_alpha.py      # every pruned model, both PE types

cd project/part2/sim
iverilog -g2012 -o compiled -c ../filelist && vvp compiled
```

**Regenerate vectors** (from `software/`, needs a trained checkpoint):

```
python export_squeeze.py --ckpt result/vgg16_quant_squeeze_lr002/model_best.pth.tar --out ../project/part1/sim
python gen_part2.py
```

**FPGA** (Windows or Linux with Quartus):

```
cd project/fpga
quartus_sh -t run_quartus.tcl part1 0      # baseline PEs
quartus_sh -t run_quartus.tcl part1 1      # zero-gating PEs
quartus_sh -t power_vcd.tcl part1 0        # power from simulated switching activity
quartus_sh -t power_vcd.tcl part1 0 kij4   # same, pruned layer
```

Model checkpoints and the CIFAR-10 data are not committed because they're too large. Retrain with `train_squeeze.py`, then run `prune_finetune.py` for the pruned models.
