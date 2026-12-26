"""Turn logs/board_results_p11.txt into counters, round records and probe matrices (logs/board_probe_<cfg>.csv),
and compare with the model (rom/expected11.json, golden/). usage: python3 tools/check_board_p11.py logs/board_results_p11.txt"""
import sys, json
names = ['mism', 'rounds', 'walks', 'rekeys', 'flushed', 'alarms', 'al0', 'al1', 'first', 'dins', 'vevd', 'aevd',
         'hmiss', 'cycles', 'dcyc']
exp = json.load(open('rom/expected11.json')); res, mats = {}, {}
for l in open(sys.argv[1]):
    if l.startswith('#') or not l.strip(): continue
    p = l.split()
    if p[0].startswith('cfg'):
        v = int(p[2], 16)
        c = {n: (v >> (24 * i)) & 0xFFFFFF for i, n in enumerate(names)}
        c['probe'] = (v >> 360) & 0xFFFF; c['cross'] = (v >> 376) & 0xFFFF; c['pass'] = (v >> 401) & 1
        c['cfg'] = (v >> 403) & 63; c['sig'] = (v >> 409) & 0xFFFFFFFF
        res[int(p[0][3:])] = c
    elif p[0].startswith('rec'):
        cfg = int(p[0][3:]); w = [int(x) for x in p[2:]]
        if len(w) > 1:
            row = []
            for g in w[1:]: row += [(g >> (4 * k)) & 15 for k in range(8)]
            mats.setdefault(cfg, []).append(row)
def load(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
bad = 0
for cfg, c in sorted(res.items()):
    e = exp[str(cfg)]
    b = [(k, c[k], e[k]) for k in ['rounds', 'walks', 'probe', 'cross', 'rekeys', 'flushed', 'alarms', 'al0', 'al1',
                                    'first', 'dins', 'vevd', 'aevd', 'hmiss', 'sig'] if c[k] != e[k]]
    if c['mism'] or not c['pass']: b.append(('pass', c['pass'], 1))
    if cfg in mats:
        open(f'logs/board_probe_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in mats[cfg]))
        if mats[cfg] != load(f'golden/probe_{cfg}.csv'): b.append(('probe matrix', 'differs', 'golden'))
    bad += bool(b)
    print(f"cfg {cfg:2d} {e['scenario']:6s} k={e['k']:6s} decoy={str(e['decoy']):4s} {'OK  ' if not b else 'FAIL'} alarms {c['alarms']} "
          f"(victim ch {c['al0']}, other ch {c['al1']}) first {c['first']} rekeys {c['rekeys']} walks {c['walks']} probe {c['probe']} "
          f"decoy {c['dins']} victim-evicted {c['vevd']} cycles {c['cycles']}" + (f'  {b}' if b else ''))
print('ALL MATCH' if bad == 0 else f'{bad} FAILED')
