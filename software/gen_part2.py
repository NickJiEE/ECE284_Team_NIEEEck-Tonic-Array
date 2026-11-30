# Part 2: differential input processing for video frames -- stimulus, golden outputs and accuracy analysis.
#   X0..X3 : 2048 UNSIGNED 8-bit values each (0..255, course update of Nov 23), shape [8, 16, 16] (C, H, W) channel-first,
#            read as 256 pixel vectors x 8 channels
#            (value k -> vector k // 8, channel k % 8).
#   W      : 8x8 4-bit weights = centre tap (kij=4) of the trained squeezed layer features[27]
#            (Part 1 dense model), loaded into the PEs once.
#   Y0     = W x X0 = 16 * (W x X0_hi) + (W x X0_lo)
#            X0_hi = X0 >> 4, X0_lo = X0 & 15, both unsigned 0..15 (PE act_signed = 0, zero-extend)
#   dX_i   = sat4(X_i - X0)  (raw range -255..255, saturated to signed 4-bit [-8, 7], PE act_signed = 1),
#            computed by the host (testbench): one subtract + clamp per pixel, 256 xmem words per delta frame
#   Y_i    = Y0 + W x dX_i
# Usage: python gen_part2.py --frames ../project/differential_input_batch --w ../project/part1/sim/layer27_tensors.pt --out ../project/part2/sim
import argparse, os
import numpy as np
import torch

p = argparse.ArgumentParser()
p.add_argument('--frames', default='../project/differential_input_batch')
p.add_argument('--w', default='../project/part1/sim/layer27_tensors.pt')
p.add_argument('--kij', type=int, default=4)
p.add_argument('--out', default='../project/part2/sim')
args = p.parse_args()
os.makedirs(args.out, exist_ok=True)

ROW = COL = 8
# files are [C=8, H=16, W=16] channel-first, row-major -> one 8-channel vector per pixel t = 16*h + w
X = [np.loadtxt(os.path.join(args.frames, 'X%d.txt' % i), dtype=np.int64).reshape(ROW, -1).T.copy() for i in range(4)]  # [256, 8]
N = X[0].shape[0]
w_int = torch.load(args.w, weights_only=False)['w_int']
W = w_int[:, :, args.kij // 3, args.kij % 3].numpy().astype(np.int64)    # [out c, in r]
assert np.abs(W).max() <= 7
for i, x in enumerate(X):
    assert x.min() >= 0 and x.max() <= 255, 'X%d is not unsigned 8-bit: range [%d, %d] (old signed files?)' % (i, x.min(), x.max())

X0_hi = X[0] >> 4                 # unsigned high nibble 0..15
X0_lo = X[0] & 15                 # unsigned nibble
assert np.array_equal(16 * X0_hi + X0_lo, X[0])
dX_raw = [X[i] - X[0] for i in (1, 2, 3)]
dX = [np.clip(d, -8, 7) for d in dX_raw]

Y_ref = [x @ W.T for x in X]                          # full-precision W x X_i      [256, 8]
Y0 = 16 * (X0_hi @ W.T) + X0_lo @ W.T
assert np.array_equal(Y0, Y_ref[0])
Y_rec = [Y0 + d @ W.T for d in dX]                    # differential reconstruction
Y_hi16 = 16 * (X0_hi @ W.T)                           # largest intermediate on the write path (OFIFO << 4)
assert max(np.abs(y).max() for y in Y_ref + Y_rec + [Y_hi16]) < 2 ** 15, '16b accumulator overflow'


def bits(v, n):
    return format(int(v) & ((1 << n) - 1), '0{}b'.format(n))


def write_act(name, a):         # one 32b word per vector, channel 7 in MSBs
    with open(os.path.join(args.out, name), 'w') as f:
        f.write('#vec0ch7[msb-lsb],...,vec0ch0#\n#vec1ch7,...,vec1ch0#\n#................#\n')
        for v in a:
            f.write(''.join(bits(v[r], 4) for r in reversed(range(ROW))) + '\n')


def write_out(name, y):         # one 128b word per vector, column 7 in MSBs
    with open(os.path.join(args.out, name), 'w') as f:
        f.write('#vec0col7[msb-lsb],...,vec0col0#\n#vec1col7,...,vec1col0#\n#................#\n')
        for v in y:
            f.write(''.join(bits(v[c], 16) for c in reversed(range(COL))) + '\n')


with open(os.path.join(args.out, 'weight.txt'), 'w') as f:
    f.write('#col0row7[msb-lsb],...,col0row0#\n#col1row7,...,col1row0#\n#................#\n')
    for c in range(COL):
        f.write(''.join(bits(W[c, r], 4) for r in reversed(range(ROW))) + '\n')
for i in range(4):                                     # conventional method: both nibbles of every frame
    write_act('x%d_hi.txt' % i, X[i] >> 4)
    write_act('x%d_lo.txt' % i, X[i] & 15)
for i in (1, 2, 3):
    write_act('dx%d.txt' % i, dX[i - 1])
    write_out('y%d_recon.txt' % i, Y_rec[i - 1])
for i in range(4):
    write_out('y%d_ref.txt' % i, Y_ref[i])
write_out('y0.txt', Y0)

# ---------------- analysis ----------------
print('frames: {} vectors x {} channels, X range [{}, {}]'.format(N, ROW, min(x.min() for x in X), max(x.max() for x in X)))
print('W = features[27] kij={} tap, range [{}, {}], zeros {:.1%}'.format(args.kij, W.min(), W.max(), np.mean(W == 0)))
print('X0_hi range [{}, {}] (unsigned), X0_lo range [{}, {}] (unsigned)'.format(X0_hi.min(), X0_hi.max(), X0_lo.min(), X0_lo.max()))
print('Y range [{}, {}], 16*(W x X0_hi) range [{}, {}]  (16b signed accumulator is sufficient: |Y| < 32768)'.format(
      min(y.min() for y in Y_ref), max(y.max() for y in Y_ref), Y_hi16.min(), Y_hi16.max()))
print('worst case for this W: |Y| <= 255 * max_c sum_r |W| = {}, |16 W x X_hi| <= 16 * 15 * max_c sum_r |W| = {}; '
      'any 4b W with |w| <= 7: 8*255*7 = 14280 (fits 16b signed)'.format(255 * np.abs(W).sum(1).max(), 240 * np.abs(W).sum(1).max()))
print('| frame | dX range | dX saturated (4b) | dX zeros | max |err| | MSE | SQNR (dB) |')
print('|---|---|---|---|---|---|---|')
for i in (1, 2, 3):
    d, e = dX_raw[i - 1], (Y_rec[i - 1] - Y_ref[i]).astype(np.float64)
    sat = np.mean((d < -8) | (d > 7))
    mse = np.mean(e ** 2)
    sqnr = float('inf') if mse == 0 else 10 * np.log10(np.mean(Y_ref[i].astype(np.float64) ** 2) / mse)
    print('| X{} | [{}, {}] | {:.2%} | {:.1%} | {:.0f} | {:.3g} | {} |'.format(
          i, d.min(), d.max(), sat, np.mean(dX[i - 1] == 0), np.abs(e).max(), mse, 'inf (exact)' if mse == 0 else '%.1f' % sqnr))
print('passes: conventional {} (2 per frame), differential {} (2 for X0 + 1 per delta frame)'.format(2 * 4, 2 + 3))
print('wrote stimulus to', os.path.abspath(args.out))
