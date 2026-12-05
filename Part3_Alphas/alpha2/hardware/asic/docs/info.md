<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A 2x2 weight-stationary systolic array multiplies 4-bit activations (unsigned or signed) by 4-bit signed weights and
produces 16-bit partial sums. A special function unit accumulates partial sums per column (optionally shifted left by
4) and applies ReLU. A zero activation or zero weight gates the multiplier. An external host holds all memory.

| Pin | Direction | Use |
|---|---|---|
| `ui[7:0]` | in | Data byte |
| `uo[7:0]` | out | Result byte |
| `uio[2:0]` | in | Command |
| `uio[3]` | in | Command valid |
| `uio[4]` | out | Ack, toggles after every accepted command except NOP |
| `uio[5]` | in | EXEC: signed activations. ACC_HI: shift operand left by 4 |
| `uio[6]` | in | Read the high byte |
| `uio[7]` | in | Column select |

| Command | Code | Action |
|---|---|---|
| NOP | 0 | None (`uo` shows the array psum) |
| LOAD_W | 1 | `ui = {w[1][c], w[0][c]}`; send column 1, then column 0 |
| EXEC | 2 | One array step; `ui = {row 1, row 0}` |
| ACC_LO | 3 | Latch the low operand byte |
| ACC_HI | 4 | Add `{ui, low byte}` to the selected accumulator |
| CLR | 5 | Clear the selected accumulator |
| RD_ACC | 6 | `uo` shows the accumulator |
| RD_RELU | 7 | `uo` shows ReLU(accumulator) |

The host skews the rows: step `s` carries row 0 of vector `s` and row 1 of vector `s-1`. After step `s`, column 0
holds the psum of vector `s-1` and column 1 that of vector `s-2`. A pass of N vectors takes N+2 steps. Keep the
signed bit constant during a pass.

## How to test

Hold `rst_n` low for a few clocks. Drive each command and its data before a rising clock edge. Load the weights,
stream the vectors with EXEC, read each psum (command NOP with valid low), then use CLR, ACC_LO/ACC_HI and
RD_ACC/RD_RELU. `test/test.py` is a reference host.

## External hardware

An FPGA board (planned: Digilent Arty A7) that holds the activation, weight and psum memories and drives the clock.
