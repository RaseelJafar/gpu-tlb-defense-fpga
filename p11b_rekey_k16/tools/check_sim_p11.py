"""Compare tb_p11 output (RESULT lines in sim.log, sim_probe_<cfg>.csv) with the model (rom/expected11.json, golden/).
usage: python3 tools/check_sim_p11.py <build dir> <log> [log ...]"""
import sys, json, os, re
D = sys.argv[1]; exp = json.load(open(os.path.join(D, 'rom/expected11.json'))); ok = True; seen = set()
for L in sys.argv[2:] or [os.path.join(D, 'sim.log')]:
    for line in open(L):
        if not line.startswith('RESULT'): continue
        r = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', line)}; c = r['cfg']; e = exp[str(c)]; seen.add(c)
        keys = ['rounds', 'walks', 'probe', 'cross', 'rekeys', 'flushed', 'alarms', 'al0', 'al1', 'first',
                'dins', 'vevd', 'aevd', 'hmiss', 'sig']
        bad = [(k, r[k], e[k]) for k in keys if r[k] != e[k]] + [(x, r[x], 0) for x in ['mism', 'werr', 'viol'] if r[x]]
        if r['pass'] != 1: bad.append(('pass', r['pass'], 1))
        f = os.path.join(D, f'sim_probe_{c}.csv'); g = os.path.join(D, f'golden/probe_{c}.csv')
        if e['scenario'] == 'attack' and open(f).read().split() != open(g).read().split(): bad.append(('probe matrix', 'differs', ''))
        ok &= not bad
        print(f"cfg {c:2d} {e['scenario']:6s} k={e['k']:6s} decoy={str(e['decoy']):4s}", 'OK' if not bad else f'FAIL {bad}',
              f"| alarms {r['alarms']} (victim ch {r['al0']}, other ch {r['al1']}) first {r['first']} rekeys {r['rekeys']} "
              f"walks {r['walks']} probe {r['probe']} decoy {r['dins']} victim-evicted {r['vevd']} cycles {r['cycles']}")
print('ALL OK' if ok else 'SOME FAILED', f'({len(seen)} runs)')
