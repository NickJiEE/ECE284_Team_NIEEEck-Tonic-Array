# Part2_Diff_Processing

Project Part 2: differential input processing for video frames.

## What goes here

- `verilog/`: the full design, extended from `Part1_Vanilla/hardware`, and a new `core_tb.v` for this part.
- `sim/`: `filelist`, the stimulus and expected-output files, and the Python code that generates them.

## What the design computes

All passes use the same weights W, loaded into the PEs once and never reloaded.

1. **Y0 = W × X0** at 8-bit precision, on the systolic array, in two passes: Y0 = 16 × (W × X0_high) + (W × X0_low).
2. **ΔXi = Xi − X0** for i = 1, 2, 3, one pass each.
3. **Yi = Y0 + W × ΔXi**: the raw convolution outputs (psums), with no ReLU.

The conventional method needs 2 passes per 8-bit frame. The differential method needs 2 passes for X0 and 1 per delta frame.

## Expected RTL changes

- **PE/MAC**: a mode signal so the 4-bit PE handles both unsigned activations (X0 nibbles) and signed activations (ΔX).
- **SFP**: shift-and-add of the two nibble passes for Y0, and addition of Y0 to W × ΔXi.
- **Memory**: storage for X0, ΔXi and the stored Y0 (for example, a dedicated psum SRAM bank). Check that the accumulator is wide enough.
- **Control**: sequence 2 passes for X0, then 1 per delta frame, with W kept loaded.

## How TAs check it

```
cd Part2_Diff_Processing/sim
iveri filelist
irun
```

The design must compile with no errors. The hardware Y0 and Y1 to Y3 must match the expected files exactly, and the testbench must print the number of passes (or cycles) for the conventional and the differential method.

## Add to this README before you submit

- Whether ΔXi is computed by the testbench (emulating the host or DRAM) or in RTL.
- The pass or cycle counts from your simulation.

Put the accuracy analysis (see `sim/README.md`) in your report in `Part4_docs`.

## Submitted filenames

`sim/weight.txt` contains the center-tap weight matrix. Inputs are `x0_hi.txt`, `x0_lo.txt` and `dx1.txt` through `dx3.txt`; expected outputs are `y0.txt` and `y1_recon.txt` through `y3_recon.txt`. Full-precision references are `y0_ref.txt` through `y3_ref.txt`. Source frames are in `sim/frames`. Run `gen_part2.py` from `sim` to regenerate vectors and print accuracy analysis.
