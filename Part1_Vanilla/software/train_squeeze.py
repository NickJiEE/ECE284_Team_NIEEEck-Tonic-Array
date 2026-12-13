# Part 1 Step 1: QAT of VGG16 (4-bit W / 4-bit A) with features[27] squeezed to 8->8 and no BN after it.
# Usage: python train_squeeze.py --gpu 0 --lr 0.05 --epochs 200 --tag vgg16_quant_squeeze
import argparse, os, time
import torch
import torch.nn as nn
import torchvision
import torchvision.transforms as transforms
from models import *

p = argparse.ArgumentParser()
p.add_argument('--gpu', type=int, default=0)
p.add_argument('--lr', type=float, default=0.05)
p.add_argument('--wd', type=float, default=5e-4)
p.add_argument('--epochs', type=int, default=200)
p.add_argument('--bs', type=int, default=128)
p.add_argument('--seed', type=int, default=0)
p.add_argument('--tag', type=str, default='vgg16_quant_squeeze')
p.add_argument('--resume', action='store_true')
args = p.parse_args()

torch.manual_seed(args.seed)
device = 'cuda:%d' % args.gpu
torch.backends.cudnn.benchmark = True

from gpu_data import get_loaders
trainloader, testloader = get_loaders(args.bs, device)

model = VGG16_quant_squeeze().to(device)
criterion = nn.CrossEntropyLoss().to(device)
optimizer = torch.optim.SGD(model.parameters(), lr=args.lr, momentum=0.9, weight_decay=args.wd)
scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs)

fdir = os.path.join('result', args.tag)
os.makedirs(fdir, exist_ok=True)


def run_epoch(loader, train):
    model.train(train)
    correct = total = 0
    loss_sum = 0.0
    with torch.set_grad_enabled(train):
        for x, y in loader:
            x, y = x.to(device, non_blocking=True), y.to(device, non_blocking=True)
            out = model(x)
            loss = criterion(out, y)
            if train:
                optimizer.zero_grad()
                loss.backward()
                optimizer.step()
            loss_sum += loss.item() * x.size(0)
            correct += (out.argmax(1) == y).sum().item()
            total += x.size(0)
    return loss_sum / total, 100.0 * correct / total


best = 0.0
start_epoch = 0
ckpt_path = os.path.join(fdir, 'checkpoint.pth')
if args.resume and os.path.exists(ckpt_path) and os.path.getsize(ckpt_path) > 0:
    ck = torch.load(ckpt_path, map_location=device, weights_only=False)
    model.load_state_dict(ck['state_dict'])
    optimizer.load_state_dict(ck['optimizer'])
    scheduler.load_state_dict(ck['scheduler'])
    start_epoch, best = ck['epoch'], ck['best_prec']
    print('resumed from epoch', start_epoch, 'best', best, flush=True)


def atomic_save(obj, path):
    tmp = path + '.tmp'
    torch.save(obj, tmp)
    os.replace(tmp, path)          # never leaves a half-written checkpoint


t0 = time.time()
for epoch in range(start_epoch, args.epochs):
    tr_loss, tr_acc = run_epoch(trainloader, True)
    scheduler.step()
    _, te_acc = run_epoch(testloader, False)
    is_best = te_acc > best
    best = max(best, te_acc)
    print('Epoch {:3d}  loss {:.4f}  train {:.2f}%  test {:.2f}%  best {:.2f}%  ({:.1f} min)'.format(
        epoch, tr_loss, tr_acc, te_acc, best, (time.time() - t0) / 60), flush=True)
    state = {'epoch': epoch + 1, 'state_dict': model.state_dict(), 'best_prec': best,
             'optimizer': optimizer.state_dict(), 'scheduler': scheduler.state_dict()}
    atomic_save(state, ckpt_path)
    if is_best:
        atomic_save(state, os.path.join(fdir, 'model_best.pth.tar'))
print('DONE best test acc {:.2f}%'.format(best))
