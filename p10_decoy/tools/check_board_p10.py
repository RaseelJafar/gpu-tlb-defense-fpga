"""Turn logs/board_results_p10.txt (JTAG probe words + read-back) into counters and board probe matrices
(logs/board_probe_<cfg>.csv), and compare both with the model (rom/expected10.json, golden/probe_<cfg>.csv).
usage: python3 tools/check_board_p10.py logs/board_results_p10.txt"""
import sys, json
names = ['mism', 'obs', 'ptot', 'vins', 'dins', 'vevd', 'aevv', 'aevd']
exp = json.load(open('rom/expected10.json'))
res, mats = {}, {}
for l in open(sys.argv[1]):
    if l.startswith('#') or not l.strip(): continue
    p = l.split()
    if p[0].startswith('cfg'):
        v = int(p[2], 16)
        c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(names)}
        c['cycles'] = (v >> 192) & 0xFFFFFFFF; c['dcyc'] = (v >> 224) & 0xFFFFFFFF; c['sig'] = (v >> 256) & 0xFFFFFFFF
        c['done'] = (v >> 296) & 1; c['pass'] = (v >> 297) & 1; c['cfg'] = (v >> 299) & 15
        res[int(p[0][3:])] = c
    elif p[0].startswith('prb'):
        cfg = int(p[0][3:]); row = []
        for w in [int(x) for x in p[2:]]: row += [(w >> (4*k)) & 15 for k in range(16)]
        mats.setdefault(cfg, []).append(row)
def load(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
bad = 0
for cfg in sorted(res):
    c, e = res[cfg], exp[str(cfg)]
    b = [(k, c[k], e[k]) for k in ['obs', 'ptot', 'vins', 'dins', 'vevd', 'aevv', 'aevd', 'sig'] if c[k] != e[k]]
    if c['mism'] or not c['pass']: b.append(('pass', c['pass'], 1))
    M = mats.get(cfg, [])
    open(f'logs/board_probe_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in M))
    same = M == load(f'golden/probe_{cfg}.csv')
    if not same: b.append(('probe matrix', 'differs', 'golden'))
    bad += bool(b)
    lab = 'clean' if cfg == 0 else f"strength {e['strength']} draw {e['draw']}"
    print(f"cfg {cfg} {lab:20s} {'OK  ' if not b else 'FAIL'} fingerprints {c['obs']} probe {c['ptot']} decoy entries {c['dins']} "
          f"victim evicted by decoy {c['vevd']} decoy cycles {c['dcyc']} run cycles {c['cycles']} | matrix {'== model' if same else '!= MODEL'}"
          + (f'  {b}' if b else ''))
print('ALL MATCH' if bad == 0 else f'{bad} FAILED')
