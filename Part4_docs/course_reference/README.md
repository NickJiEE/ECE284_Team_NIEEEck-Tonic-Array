# ECE 284 project: VGG16 on an 8x8 systolic array + differential video frames

| Folder | Contents |
| --- | --- |
| `software/` | QAT model (`models/vgg_quant.py`: `VGG16_quant_squeeze`), training (`train_squeeze.py`), pruning (`prune_finetune.py`), Part 1 vector export (`export_squeeze.py`), Part 2 vectors and analysis (`gen_part2.py`), training logs |
| `project/part1/verilog` | Part 1 RTL: `core.v` (corelet + SRAMs), `corelet.v` (L0, 8x8 array, OFIFO, SFU), zero-gating PE (`ZERO_GATE` parameter), `core_tb.v` |
| `project/part1/sim` | Stimulus and expected outputs for the dense model (`activation_tile0.txt`, `weight_itile0_otile0_kij*.txt`, `psum.txt`, ...) |
| `project/part1/sim_alpha` | +alpha: vectors for every pruned model, `results.json` (made by `run_alpha.py`) |
| `project/part2/verilog`, `sim` | Part 2 RTL (signed/unsigned PE mode, write-path SFU, Y0 SRAM bank) and vectors |
| `project/fpga` | Quartus 19.1 scripts for Step 5 (`run_quartus.tcl`, see its README) |
| `project/differential_input_batch` | Provided frames X0-X3 (updated unsigned 8-bit files) |

## Results
- Accuracy 92.70% (4b W / 4b A), features[27] squeezed to 8x8 without BN; psum_recovered error 3.6e-7.
- Part 1 RTL: 0 errors (32 vectors), 1,993 cycles per layer.
- +alpha: 4 kij + 50% pruning -> 92.65% (3 seeds: 92.51-92.58% last-10-epoch mean vs 92.61% for unpruned fine-tuning, about 0.1% cost), -40% cycles and -42% energy per layer; all models pass in both PE modes. Zero-gating cuts multiplier switching 31% in simulation but costs about 6% power on the FPGA.
- Part 2: 5 vs 8 passes, 4,250 vs 6,800 cycles (-37%). Frames are unsigned 8-bit: both X0 nibble passes zero-extend (act_signed = 0), the dX passes sign-extend, dX = sat4(X_i - X0) in [-8, 7]. With the updated frames all dX lie in [-7, 7]: 0% saturation, Y1-Y3 equal full-precision W*X_i (max |err| 0), 22-24% of dX are zero. 0 errors on 2,048 checked vectors (Y0, Y1-Y3 recon, Y0-Y3 conventional).

## Run
```
# Part 1 (from project/part1/sim)
iverilog -g2012 -o compiled -c ../filelist && vvp compiled
#   +alpha switching stats / baseline PE: add -DTOGGLE_STATS and -DZG=0
# Part 2 (from project/part2/sim)
iverilog -g2012 -DTOGGLE_STATS -o compiled -c ../filelist && vvp compiled
# regenerate vectors (from software/)
python export_squeeze.py --ckpt <model_best.pth.tar> --out ../project/part1/sim
python gen_part2.py
```
Model checkpoints and the CIFAR-10 data are not committed (too large); retrain with `train_squeeze.py --lr 0.02 --seed 1`.
