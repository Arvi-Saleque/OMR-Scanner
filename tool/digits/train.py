# Trains the small handwritten-digit CNN the app uses to read roll boxes
# (lib/core/paper/digit_reader.dart), writing assets/models/digits_cnn.bin.
# Data: MNIST, with augmentation that mimics phone photos of pen digits (thickness, slant, blur, offset).
#   pip install torch numpy
#   python3 tool/digits/train.py /path/to/mnist assets/models/digits_cnn.bin
# (the MNIST dir holds the four *-ubyte.gz files)
import gzip, struct, sys, math
import numpy as np, torch, torch.nn as nn, torch.nn.functional as F
torch.manual_seed(0); np.random.seed(0)
D = sys.argv[1].rstrip('/') + '/'
OUT = sys.argv[2]
def load(img, lab):
    with gzip.open(D + img) as f:
        _, n, r, c = struct.unpack('>IIII', f.read(16)); x = np.frombuffer(f.read(), np.uint8).reshape(n, 1, r, c)
    with gzip.open(D + lab) as f:
        f.read(8); y = np.frombuffer(f.read(), np.uint8)
    return torch.tensor(x, dtype=torch.float32) / 255, torch.tensor(y, dtype=torch.long)
xtr, ytr = load('train-images-idx3-ubyte.gz', 'train-labels-idx1-ubyte.gz')
xte, yte = load('t10k-images-idx3-ubyte.gz', 't10k-labels-idx1-ubyte.gz')

class Net(nn.Module):
    def __init__(s):
        super().__init__()
        s.c1 = nn.Conv2d(1, 16, 5, padding=2); s.c2 = nn.Conv2d(16, 32, 5, padding=2)
        s.f1 = nn.Linear(32 * 7 * 7, 64); s.f2 = nn.Linear(64, 10)
    def forward(s, x):
        x = F.max_pool2d(F.relu(s.c1(x)), 2); x = F.max_pool2d(F.relu(s.c2(x)), 2)
        return s.f2(F.relu(s.f1(x.flatten(1))))

def augment(x):
    n = x.shape[0]
    a = (torch.rand(n) - 0.5) * 2 * math.radians(14)
    sh = (torch.rand(n) - 0.5) * 0.5
    sc = 0.85 + torch.rand(n) * 0.3
    sx = sc * (0.85 + torch.rand(n) * 0.3)
    tx, ty = (torch.rand(n) - 0.5) * 0.2, (torch.rand(n) - 0.5) * 0.2
    th = torch.zeros(n, 2, 3)
    th[:, 0, 0] = torch.cos(a) / sx; th[:, 0, 1] = (-torch.sin(a) + sh) / sx; th[:, 0, 2] = tx
    th[:, 1, 0] = torch.sin(a) / sc; th[:, 1, 1] = torch.cos(a) / sc; th[:, 1, 2] = ty
    x = F.grid_sample(x, F.affine_grid(th, x.shape, align_corners=False), align_corners=False)
    # stroke thickness: dilate some, erode some
    r = torch.rand(n)
    dil = F.max_pool2d(x, 3, 1, 1); ero = -F.max_pool2d(-x, 3, 1, 1)
    x = torch.where((r < 0.3)[:, None, None, None], dil, torch.where((r > 0.85)[:, None, None, None], ero, x))
    # blur + contrast + noise, like a photographed pen stroke
    k = torch.tensor([1., 2., 1.]); k = (k[:, None] * k[None]) / 16
    bl = F.conv2d(x, k[None, None], padding=1)
    x = torch.where((torch.rand(n) < 0.5)[:, None, None, None], bl, x)
    x = x * (0.6 + torch.rand(n, 1, 1, 1) * 0.5)
    x = x + torch.randn_like(x) * 0.04
    return x.clamp(0, 1)

net = Net(); opt = torch.optim.Adam(net.parameters(), 2e-3)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, 3e-3, total_steps=8 * (60000 // 128) + 8)
for ep in range(8):
    net.train(); perm = torch.randperm(60000)
    for i in range(0, 60000 - 127, 128):
        idx = perm[i:i + 128]
        loss = F.cross_entropy(net(augment(xtr[idx])), ytr[idx], label_smoothing=0.05)
        opt.zero_grad(); loss.backward(); opt.step(); sched.step()
    net.eval()
    with torch.no_grad():
        acc = (net(xte).argmax(1) == yte).float().mean().item()
        acca = (net(augment(xte)).argmax(1) == yte).float().mean().item()
    print(f'epoch {ep} loss {loss.item():.3f} test {acc:.4f} test-augmented {acca:.4f}', flush=True)
# export: magic, then each tensor as float32 little-endian, in the order the Dart code reads them
with open(OUT, 'wb') as f:
    f.write(b'DGT1')
    for k in ['c1.weight', 'c1.bias', 'c2.weight', 'c2.bias', 'f1.weight', 'f1.bias', 'f2.weight', 'f2.bias']:
        t = net.state_dict()[k].numpy().astype('<f4'); f.write(t.tobytes())
        print(k, tuple(t.shape))
