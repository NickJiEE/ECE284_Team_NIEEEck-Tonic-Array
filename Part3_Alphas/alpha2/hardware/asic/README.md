# Tiny Tapeout (sky130) port: 2x2 systolic array + SFU

This folder mirrors the layout of the
[ttsky-verilog-template](https://github.com/TinyTapeout/ttsky-verilog-template) (copied from commit `a42e666`).
It is a draft: simulated at RTL level only, not yet hardened.

| Path | Contents |
|---|---|
| `src/project.v` | Top level `tt_um_bdawg4113_systolic2x2`: pin map and command decode |
| `src/systolic2x2.v`, `pe.v` | 2x2 array and zero-gating PE (`ZERO_GATE` parameter) |
| `src/sfu.v` | Accumulate, shift-by-4 and ReLU |
| `src/config.json` | Unchanged template copy (not copied by the port script) |
| `test/` | cocotb host model and tests |
| `info.yaml`, `docs/info.md` | Tiny Tapeout metadata and datasheet |

The RTL here was written for this port and does not include the course template modules. Pinout and protocol are in
[docs/info.md](docs/info.md).

## Test

```
cd asic/test
pip install -r requirements.txt     # needs Icarus Verilog
make -B
```

## Port

Create a repo from the template, then run `asic/port_to_template.sh <that repo>`.

## To do

- [ ] Confirm the shuttle, tile size, top module name and author in `info.yaml`
- [ ] Harden with the template's GDS action; check utilization and timing
- [ ] Gate-level simulation
- [ ] `ZERO_GATE=0` build for the power comparison
- [ ] Arty A7 host and `.xdc`
- [ ] Course permission before publishing
