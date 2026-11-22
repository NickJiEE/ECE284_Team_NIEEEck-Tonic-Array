# Part 1 Step 1 (verification) + Step 4 (stimulus generation) for the squeezed layer features[27].
#  - captures the prehooked input of features[27] (squeezed conv) and features[29] (next conv)
#  - builds 4-bit integer activations (0..15) and weights (-7..7)
#  - psum_recovered = ReLU(conv(x_int, w_int)) * x_delta * w_delta  ==  prehooked input of features[29]
#  - writes the text vectors used by core_tb.v
# Usage: python export_squeeze.py --ckpt result/<tag>/model_best.pth.tar --img 0 --out ../project/data
import argparse, os
import torch
import torch.nn.functional as F
import torchvision
import torchvision.transforms as transforms
from models import *
from models.quant_layer import act_quantization

p = argparse.ArgumentParser()
p.add_argument('--ckpt', required=True)
p.add_argument('--img', type=int, default=0)
p.add_argument('--out', default='../project/data')
p.add_argument('--no_eval', action='store_true')
args = p.parse_args()

device = 'cuda' if torch.cuda.is_available() else 'cpu'
# cuDNN uses TF32 for conv by default on Ampere (10-bit mantissa) -> ~1e-3 error vs. the exact integer reference.
torch.backends.cudnn.allow_tf32 = False
torch.backends.cuda.matmul.allow_tf32 = False
normalize = transforms.Normalize(mean=[0.491, 0.482, 0.447], std=[0.247, 0.243, 0.262])
test_set = torchvision.datasets.CIFAR10(root='./data', train=False, download=True,
                                        transform=transforms.Compose([transforms.ToTensor(), normalize]))

model = VGG16_quant_squeeze()
ckpt = torch.load(args.ckpt, map_location='cpu', weights_only=False)
model.load_state_dict(ckpt['state_dict'])
if 'mask27' in ckpt:                                   # +alpha: pruned model
    model.features[27].w_mask = ckpt['mask27']
    print('loaded pruning mask for features[27]: density {:.3f}'.format(ckpt['mask27'].mean().item()))
model.to(device).eval()

# ---------------- accuracy ----------------
if not args.no_eval:
    loader = torch.utils.data.DataLoader(test_set, batch_size=500, shuffle=False, num_workers=2)
    correct = 0
    with torch.no_grad():
        for x, y in loader:
            correct += (model(x.to(device)).argmax(1).cpu() == y).sum().item()
    print('Test accuracy: {:.2f}%  (checkpoint epoch {})'.format(100.0 * correct / len(test_set), ckpt['epoch']))

layer, next_layer = model.features[27], model.features[29]
assert isinstance(layer, QuantConv2d) and layer.in_channels == 8 and layer.out_channels == 8
assert isinstance(model.features[28], nn.ReLU) and isinstance(next_layer, QuantConv2d)

# ---------------- prehooks ----------------
captured = {}
h1 = layer.register_forward_pre_hook(lambda m, inp: captured.__setitem__('x', inp[0].detach().clone()))
h2 = next_layer.register_forward_pre_hook(lambda m, inp: captured.__setitem__('y', inp[0].detach().clone()))
img, label = test_set[args.img]
with torch.no_grad():
    model(img.unsqueeze(0).to(device))
h1.remove(); h2.remove()
x_in = captured['x'][0].cpu()          # [8, 4, 4] input of squeezed layer
y_next = captured['y'][0].cpu()        # [8, 4, 4] prehooked input of the next layer (= ReLU output)

# ---------------- integer weights / activations ----------------
layer.cpu()
w_bit, x_bit = 4, 4
w_alpha = layer.weight_quant.wgt_alpha.detach()
w_delta = w_alpha / (2 ** (w_bit - 1) - 1)                 # weights: sign + 3 bit -> -7..7
with torch.no_grad():
    w_q = layer.weight_quant(layer.weight).detach()
    if layer.w_mask is not None:
        w_q = w_q * layer.w_mask.cpu()
w_int = torch.round(w_q / w_delta)

x_alpha = layer.act_alpha.detach()
x_delta = x_alpha / (2 ** x_bit - 1)                       # activations: 0..15
x_q = act_quantization(x_bit)(x_in, x_alpha).detach()
x_int = torch.round(x_q / x_delta)

print('w_int range [{:.0f}, {:.0f}], x_int range [{:.0f}, {:.0f}]'.format(w_int.min(), w_int.max(), x_int.min(), x_int.max()))
print('rounding residue  w: {:.2e}  x: {:.2e}'.format((w_q / w_delta - w_int).abs().max(), (x_q / x_delta - x_int).abs().max()))

psum_int = F.conv2d(x_int.unsqueeze(0), w_int, padding=1)[0]          # [8, 4, 4] integer psum
psum_recovered = F.relu(psum_int) * w_delta * x_delta
err = (psum_recovered - y_next).abs()
print('psum_recovered vs prehooked input of features[29]:  max abs err {:.3e}   mean {:.3e}'.format(err.max(), err.mean()))
print('integer psum range [{:.0f}, {:.0f}]'.format(psum_int.min(), psum_int.max()))

# ---------------- stimulus files for core_tb.v ----------------
os.makedirs(args.out, exist_ok=True)
row = col = 8
H = W = 4
P = H + 2           # padded 6x6 -> len_nij = 36
K = 3


def bits(v, n):
    return format(int(v) & ((1 << n) - 1), '0{}b'.format(n))


x_pad = F.pad(x_int, (1, 1, 1, 1))     # [8, 6, 6]
a_flat = x_pad.reshape(row, P * P)     # nij = y*6 + x

# activation: one 32b word per nij, channel 7 in MSBs ... channel 0 in LSBs
with open(os.path.join(args.out, 'activation_tile0.txt'), 'w') as f:
    f.write('#time0row7[msb-lsb],time0row6[msb-lst],....,time0row0[msb-lst]#\n')
    f.write('#time1row7[msb-lsb],time1row6[msb-lst],....,time1row0[msb-lst]#\n')
    f.write('#................#\n')
    for nij in range(P * P):
        f.write(''.join(bits(a_flat[r, nij], 4) for r in reversed(range(row))) + '\n')

# weight: per kij, one 32b word per output column c holding w[c, ic=7..0]
for kij in range(K * K):
    ky, kx = divmod(kij, K)
    with open(os.path.join(args.out, 'weight_itile0_otile0_kij{}.txt'.format(kij)), 'w') as f:
        f.write('#col0row7[msb-lsb],col0row6[msb-lst],....,col0row0[msb-lst]#\n')
        f.write('#col1row7[msb-lsb],col1row6[msb-lst],....,col1row0[msb-lst]#\n')
        f.write('#................#\n')
        for c in range(col):
            f.write(''.join(bits(w_int[c, r, ky, kx], 4) for r in reversed(range(row))) + '\n')

# expected outputs: 16b per column, column 7 in MSBs ... column 0 in LSBs
def write_out(name, t):
    flat = t.reshape(col, H * W)
    with open(os.path.join(args.out, name), 'w') as f:
        f.write('#time0col7[msb-lsb],time0col6[msb-lst],....,time0col0[msb-lst]#\n')
        f.write('#time1col7[msb-lsb],time1col6[msb-lst],....,time1col0[msb-lst]#\n')
        f.write('#................#\n')
        for o in range(H * W):
            f.write(''.join(bits(flat[c, o], 16) for c in reversed(range(col))) + '\n')

write_out('psum.txt', F.relu(psum_int))      # after accumulation + ReLU (what sfp_out returns)
write_out('psum_noRelu.txt', psum_int)       # after accumulation only (debug)

# +alpha: a kij whose 8x8 weight tile is all zero is skipped (no load / execute / accumulate)
kij_active = [int((w_int[:, :, k // K, k % K] != 0).any()) for k in range(K * K)]
with open(os.path.join(args.out, 'kij_active.txt'), 'w') as f:
    f.write('#kij_active[0..8]#\n#1=executed#\n#0=all-zero-weights-skipped#\n')
    for a in kij_active:
        f.write('{}\n'.format(a))
act_kij = [k for k in range(K * K) if kij_active[k]]

# sparsity statistics (operand pairs actually streamed through the array)
w_zero = (w_int == 0).float().mean().item()
a_zero = (a_flat == 0).float().mean().item()
pairs = 0; zero_pairs = 0
for k in act_kij:
    wk = w_int[:, :, k // K, k % K]                    # [oc, ic]
    for nij in range(P * P):
        prod_zero = (wk == 0) | (a_flat[:, nij] == 0)[None, :]
        pairs += prod_zero.numel(); zero_pairs += prod_zero.sum().item()
print('weight zeros {:.1%}, activation zeros (padded 6x6, incl. padding) {:.1%}, active kij {}/9 {}'.format(
      w_zero, a_zero, len(act_kij), act_kij))
print('MAC slots with a zero operand (active kij): {:.1%} of {}'.format(zero_pairs / pairs, pairs))

# psum SRAM address list for accumulation: psum of (kij, nij) is stored at kij*36 + nij (active kij only)
with open(os.path.join(args.out, 'acc_address.txt'), 'w') as f:
    f.write('#acc_add_ij[10:0]_for_onij0_kij0..8#\n#then_onij1...#\n#................#\n')
    for o in range(H * W):
        oy, ox = divmod(o, W)
        for kij in act_kij:
            ky, kx = divmod(kij, K)
            f.write(bits(kij * P * P + (oy + ky) * P + (ox + kx), 11) + '\n')

torch.save({'kij_active': kij_active, 'x_int': x_int, 'w_int': w_int, 'psum_int': psum_int, 'x_delta': x_delta, 'w_delta': w_delta,
            'psum_recovered': psum_recovered, 'y_next': y_next, 'img': args.img, 'label': label},
           os.path.join(args.out, 'layer27_tensors.pt'))
print('wrote stimulus to', os.path.abspath(args.out))
