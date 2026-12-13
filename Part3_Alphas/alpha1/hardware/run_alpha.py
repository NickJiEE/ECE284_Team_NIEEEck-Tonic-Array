# Part 1 Step 6 (+alpha) driver: for every model (dense + pruned), export vectors, simulate the RTL with the
# baseline PE (ZERO_GATE=0) and the zero-gating PE (ZERO_GATE=1), and collect accuracy / cycles / toggles.
# Usage (from project/part1): python3 run_alpha.py
import glob, os, re, subprocess, json

ROOT = os.path.dirname(os.path.abspath(__file__))
SW = os.path.join(ROOT, '..', 'software')
models = [('dense', os.path.join(SW, 'result/vgg16_quant_squeeze_lr002/model_best.pth.tar'))]
for d in sorted(glob.glob(os.path.join(SW, 'result/prune_kij*_sp*/model_best.pth.tar'))):
    models.append((os.path.basename(os.path.dirname(d)), d))

with open(os.path.join(ROOT, 'sim', 'filelist')) as f:
    files = [os.path.normpath(os.path.join(ROOT, 'sim', l.strip())) for l in f if l.strip()]


def run(cmd, cwd):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, env=dict(os.environ, CUDA_VISIBLE_DEVICES='0')).stdout


rows = []
for tag, ckpt in models:
    sim = os.path.join(ROOT, 'sim_alpha', tag)
    os.makedirs(sim, exist_ok=True)
    out = run(['python3', 'export_squeeze.py', '--ckpt', ckpt, '--out', sim], SW)
    r = {'model': tag}
    r['acc'] = float(re.search(r'Test accuracy: ([\d.]+)%', out).group(1))
    r['psum_err'] = float(re.search(r'max abs err ([\d.e+-]+)', out).group(1))
    m = re.search(r'weight zeros ([\d.]+)%, activation zeros .*? ([\d.]+)%, active kij (\d)/9', out)
    r['w_zero'], r['a_zero'], r['kij'] = float(m.group(1)), float(m.group(2)), int(m.group(3))
    r['zero_ops'] = float(re.search(r'zero operand \(active kij\): ([\d.]+)%', out).group(1))
    for zg in (0, 1):
        subprocess.run(['iverilog', '-g2012', '-DTOGGLE_STATS', '-DZG=%d' % zg, '-o', 'c%d' % zg] + files, cwd=sim, check=True)
        log = run(['vvp', '-n', 'c%d' % zg], sim)
        r['pass%d' % zg] = 'No error detected' in log
        r['cycles'] = int(re.search(r'total : (\d+)', log).group(1))
        for k, pat in [('areg', 'a_q register'), ('amul', 'multiplier input'), ('prod', 'multiplier output')]:
            r['%s%d' % (k, zg)] = int(re.search(pat + r'\s*: (\d+)', log).group(1))
    rows.append(r)
    print(json.dumps(r), flush=True)

json.dump(rows, open(os.path.join(ROOT, 'sim_alpha', 'results.json'), 'w'), indent=1)
d = rows[0]
print('\n| model | acc % | w zeros | kij | MACs w/ zero operand | cycles | mult-in toggles (base->gated) | mult-out toggles (base->gated) | RTL check |')
print('|---|---|---|---|---|---|---|---|---|')
for r in rows:
    print('| {} | {:.2f} | {:.1f}% | {}/9 | {:.1f}% | {} ({:+.0f}%) | {} -> {} ({:+.0f}% vs dense base) | {} -> {} ({:+.0f}% vs dense base) | {} |'.format(
        r['model'], r['acc'], r['w_zero'], r['kij'], r['zero_ops'], r['cycles'], 100.0 * (r['cycles'] / d['cycles'] - 1),
        r['amul0'], r['amul1'], 100.0 * (r['amul1'] / d['amul0'] - 1),
        r['prod0'], r['prod1'], 100.0 * (r['prod1'] / d['prod0'] - 1),
        'PASS' if r['pass0'] and r['pass1'] else 'FAIL'))
