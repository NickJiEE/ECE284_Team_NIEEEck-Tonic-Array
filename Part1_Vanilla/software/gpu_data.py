# GPU-resident CIFAR-10 loader (the machine has only 2 CPU cores).
# Same augmentation as the course notebook: RandomCrop(32, pad 4) + RandomHorizontalFlip + Normalize.
import torch
import torchvision

MEAN = torch.tensor([0.491, 0.482, 0.447]).view(1, 3, 1, 1)
STD = torch.tensor([0.247, 0.243, 0.262]).view(1, 3, 1, 1)


def load_split(train, device):
    ds = torchvision.datasets.CIFAR10(root='./data', train=train, download=True)
    x = torch.tensor(ds.data).permute(0, 3, 1, 2).float().div(255).to(device)   # raw [0,1]
    y = torch.tensor(ds.targets).to(device)
    return x, y


class GPULoader:
    def __init__(self, x, y, bs, train, device):
        self.x, self.y, self.bs, self.train, self.device = x, y, bs, train, device
        self.mean, self.std = MEAN.to(device), STD.to(device)

    def __iter__(self):
        device = self.device
        n = self.x.size(0)
        idx = torch.randperm(n, device=device) if self.train else torch.arange(n, device=device)
        for s in range(0, n, self.bs):
            b = idx[s:s + self.bs]
            x, y = self.x[b], self.y[b]
            if self.train:
                B = x.size(0)
                xp = torch.nn.functional.pad(x, (4, 4, 4, 4))            # black padding on the raw image
                ar = torch.arange(32, device=device)
                oy = torch.randint(0, 9, (B,), device=device)
                ox = torch.randint(0, 9, (B,), device=device)
                rows = (oy[:, None] + ar)[:, None, :, None].expand(B, 3, 32, 40)
                x = xp.gather(2, rows)
                cols = (ox[:, None] + ar)[:, None, None, :].expand(B, 3, 32, 32)
                x = x.gather(3, cols)
                flip = torch.rand(B, device=device) < 0.5
                x = torch.where(flip[:, None, None, None], x.flip(3), x)
            yield (x - self.mean) / self.std, y


def get_loaders(bs, device):
    trx, try_ = load_split(True, device)
    tex, tey = load_split(False, device)
    return GPULoader(trx, try_, bs, True, device), GPULoader(tex, tey, bs, False, device)
