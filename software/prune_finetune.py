# Part 1 Step 6 (+alpha): pruning of the squeezed layer features[27] for the zero-skipping array.
#   --kij_prune K : structured. Remove the K kernel positions (kij) whose 8x8 weight matrix has the smallest
#                   L2 norm. A pruned kij is an all-zero weight tile -> the whole pass is skipped in hardware.
#   --sparsity s  : unstructured. Zero the fraction s of the remaining weights with the smallest magnitude.
#                   Zero weights are gated in the PE (no multiplier activity).
# The mask is applied to the quantized weight in every forward pass, so pruned weights are exactly 0.
# Usage: python prune_finetune.py --gpu 0 --kij_prune 3 --sparsity 0.5 --epochs 40
import argparse, os, time
import torch
import torch.nn as nn
from models import *
from gpu_data import get_loaders

p = argparse.ArgumentParser()
p.add_argument('--ckpt', default='result/vgg16_quant_squeeze_lr002/model_best.pth.tar')
p.add_argument('--gpu', type=int, default=0)
p.add_argument('--kij_prune', type=int, default=0)
p.add_argument('--sparsity', type=float, default=0.0)
p.add_argument('--epochs', type=int, default=40)
p.add_argument('--lr', type=float, default=0.005)
p.add_argument('--wd', type=float, default=5e-4)
p.add_argument('--bs', type=int, default=128)
p.add_argument('--seed', type=int, default=0)
args = p.parse_args()

torch.manual_seed(args.seed)
device = 'cuda:%d' % args.gpu
torch.backends.cudnn.benchmark = True
tag = 'prune_kij{}_sp{:02d}'.format(args.kij_prune, int(round(args.sparsity * 100)))
fdir = os.path.join('result', tag)
os.makedirs(fdir, exist_ok=True)

trainloader, testloader = get_loaders(args.bs, device)
model = VGG16_quant_squeeze()
model.load_state_dict(torch.load(args.ckpt, map_location='cpu', weights_only=False)['state_dict'])
model.to(device)
layer = model.features[27]

# ---------------- mask ----------------
with torch.no_grad():
    w = layer.weight
    w_norm = (w - w.mean()) / w.std()            # the quantizer works on the normalized weight
    mask = torch.ones_like(w)
    if args.kij_prune > 0:
        kij_norm = w_norm.pow(2).sum(dim=(0, 1)).flatten()          # [9]
        drop = torch.argsort(kij_norm)[:args.kij_prune]
        for k in drop.tolist():
            mask[:, :, k // 3, k % 3] = 0
        print('pruned kij positions:', sorted(drop.tolist()), ' kij L2 norms:', [round(v, 2) for v in kij_norm.tolist()])
    if args.sparsity > 0:
        alive = mask.bool()
        n_drop = int(round(args.sparsity * alive.sum().item()))
        mag = w_norm.abs().masked_fill(~alive, float('inf')).flatten()
        idx = torch.argsort(mag)[:n_drop]
        mask.view(-1)[idx] = 0
layer.w_mask = mask.to(device)
print('features[27] mask density: {:.3f} ({} / {} weights kept)'.format(mask.mean().item(), int(mask.sum()), mask.numel()))

criterion = nn.CrossEntropyLoss().to(device)
optimizer = torch.optim.SGD(model.parameters(), lr=args.lr, momentum=0.9, weight_decay=args.wd)
scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs)


def run_epoch(loader, train):
    model.train(train)
    correct = total = 0
    with torch.set_grad_enabled(train):
        for x, y in loader:
            out = model(x)
            loss = criterion(out, y)
            if train:
                optimizer.zero_grad()
                loss.backward()
                optimizer.step()
            correct += (out.argmax(1) == y).sum().item()
            total += x.size(0)
    return 100.0 * correct / total


_, acc0 = None, run_epoch(testloader, False)
print('accuracy right after pruning (no fine-tune): {:.2f}%'.format(acc0), flush=True)
best = 0.0
t0 = time.time()
for epoch in range(args.epochs):
    tr = run_epoch(trainloader, True)
    scheduler.step()
    te = run_epoch(testloader, False)
    if te > best:
        best = te
        state = {'epoch': epoch + 1, 'state_dict': model.state_dict(), 'best_prec': best,
                 'mask27': mask.cpu(), 'kij_prune': args.kij_prune, 'sparsity': args.sparsity}
        torch.save(state, os.path.join(fdir, 'model_best.pth.tar.tmp'))
        os.replace(os.path.join(fdir, 'model_best.pth.tar.tmp'), os.path.join(fdir, 'model_best.pth.tar'))
    print('Epoch {:3d}  train {:.2f}%  test {:.2f}%  best {:.2f}%  ({:.1f} min)'.format(
        epoch, tr, te, best, (time.time() - t0) / 60), flush=True)
print('DONE {} density {:.3f} after-prune {:.2f}% best {:.2f}%'.format(tag, mask.mean().item(), acc0, best))
