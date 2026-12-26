"""Turn logs/board_results_p9.txt (JTAG probe words + read-back) into RESULT lines, board fill and probe matrices
(logs/board_fills_<cfg>.csv, logs/board_probe_<cfg>.csv) and round records, then compare: totals vs the model
(rom/expected9.json), every matrix vs the model (golden/) and vs MGPUSim's liverekeyprobe results
(directory given as 2nd argument: <name>_r01_matrix.csv = probe matrix, <name>_r01_victim_fills.csv = fills)."""
import sys, os, json
names = ["mism", "rounds", "walks", "hits", "rekeys", "flushed", "alarms", "falarms", "first", "react",
         "cycles", "werr", "dmax", "wcyc"]
pairs = [('rounds', 'rounds'), ('walks', 'walks'), ('probe', 'probe'), ('cross', 'cross'), ('rekeys', 'rekeys'),
         ('flushed', 'flushed'), ('alarms', 'alarms'), ('falarms', 'false_alarms'), ('first', 'first_alarm'), ('sig', 'sig')]
exp = json.load(open('rom/expected9.json'))
res = {}; fills = {}; probes = {}; recs = {}
for l in open(sys.argv[1]):
    if l.startswith('#') or not l.strip(): continue
    p = l.split()
    if p[0].startswith('cfg'):
        v = int(p[2], 16)
        c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(names)}
        c['probe'] = (v >> 336) & 0xFFFF; c['cross'] = (v >> 352) & 0xFFFF
        c['pass'] = (v >> 377) & 1; c['cfg'] = (v >> 379) & 63; c['sig'] = (v >> 385) & 0xFFFFFFFF
        if c['rounds'] == 0: continue                      # k not in this build
        res[c['cfg']] = c
    elif p[0].startswith('rec'):
        cfg = int(p[0][3:]); r = int(p[1]); w = [int(x) for x in p[2:]]; rec = w[0]
        recs.setdefault(cfg, []).append(dict(round=r + 1, score=rec & 0xFFFFFFFF, walks=(rec >> 32) & 0xFFFF,
                                             alarm=(rec >> 48) & 1, epoch=(rec >> 49) & 0x7F, flushed=(rec >> 56) & 0xFFF))
        row = []
        for g in w[1:]: row += [(g >> (10*j)) & 0x3FF for j in range(8)]
        fills.setdefault(cfg, []).append(row)
    elif p[0].startswith('prb'):
        cfg = int(p[0][3:]); row = []
        for g in [int(x) for x in p[2:]]: row += [(g >> (4*j)) & 0xF for j in range(8)]
        probes.setdefault(cfg, []).append(row)
def load(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
bad = 0
print('Totals vs model:')
for cfg, c in sorted(res.items()):
    e = exp[str(cfg)]
    b = [(a, c[a], e[x]) for a, x in pairs if c[a] != e[x]] + [(x, c[x], 0) for x in ['mism', 'werr'] if c[x]]
    if c['pass'] != 1: b.append(('pass', c['pass'], 1))
    bad += bool(b)
    print(f"  cfg {cfg:2d} k={e['k']:<2d} {e['view']:8s} {'OK  ' if not b else 'FAIL'} rounds {c['rounds']} walks {c['walks']} "
          f"probe {c['probe']} cross {c['cross']} rekeys {c['rekeys']} flushed {c['flushed']} alarms {c['alarms']} "
          f"false {c['falarms']} first {c['first']} cycles {c['cycles']}" + (f'  {b}' if b else ''))
print('Matrices:')
KN = {0: 'static'}
for cfg in sorted(fills):
    k = exp[str(cfg)]['k']; nm = KN.get(k, f'k{k}')
    F, P = fills[cfg], probes.get(cfg, [])
    open(f'logs/board_fills_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in F))
    open(f'logs/board_probe_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in P))
    json.dump(recs[cfg], open(f'logs/board_rounds_{cfg}.json', 'w'))
    okf = F == load(f'golden/fills_{cfg}.csv'); okp = P == load(f'golden/probe_{cfg}.csv'); bad += (not okf) + (not okp)
    msg = f"  {nm:6s}: fills {'== model' if okf else '!= MODEL'}, probe {'== model' if okp else '!= MODEL'} ({len(P)} rounds, probe total {sum(map(sum, P))})"
    if len(sys.argv) > 2:
        for kind, suf, M in [('probe', 'matrix', P), ('fills', 'victim_fills', F)]:
            q = os.path.join(sys.argv[2], f'{nm}_r01_{suf}.csv')
            if os.path.exists(q):
                same = load(q) == M; bad += not same
                msg += f"; {kind} vs MGPUSim: {'IDENTICAL' if same else 'DIFFERENT'}"
    print(msg)
print('ALL MATCH' if bad == 0 else f'{bad} DIFFERENCES')
