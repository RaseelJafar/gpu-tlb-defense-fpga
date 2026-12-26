"""Compare tb_p9 output (sim.log RESULT lines, sim_matrix_<cfg>.csv, sim_probe_<cfg>.csv) with the model.
usage: python3 check_sim_p9.py <build dir> [sim.log]"""
import sys, json, os, re
D = sys.argv[1]; LOG = sys.argv[2] if len(sys.argv) > 2 else os.path.join(D, 'sim.log')
exp = json.load(open(os.path.join(D, 'rom/expected9.json')))
ok = True
for line in open(LOG):
    if not line.startswith('RESULT'): continue
    r = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', line)}
    e = exp[str(r['cfg'])]
    pairs = [('rounds', 'rounds'), ('walks', 'walks'), ('probe', 'probe'), ('cross', 'cross'), ('rekeys', 'rekeys'),
             ('flushed', 'flushed'), ('alarms', 'alarms'), ('falarms', 'false_alarms'), ('first', 'first_alarm'),
             ('sig', 'sig')]
    bad = [(a, r[a], e[b]) for a, b in pairs if r[a] != e[b]]
    bad += [(x, r[x], 0) for x in ['mism', 'werr', 'viol'] if r[x]]
    if r['pass'] != 1: bad.append(('pass', r['pass'], 1))
    cfg = r['cfg']; base = cfg & ~16
    for kind, gold in [('matrix', 'fills'), ('probe', 'probe')]:
        f = os.path.join(D, f'sim_{kind}_{cfg}.csv'); g = os.path.join(D, f'golden/{gold}_{base}.csv')
        if os.path.exists(f) and os.path.exists(g):
            same = open(f).read().split() == open(g).read().split()
            if not same: bad.append((kind, 'differs', 'golden'))
    print('cfg', cfg, e['stream'], 'k', e['k'], e['view'], 'OK' if not bad else f'FAIL {bad}',
          '| walks', r['walks'], 'probe', r['probe'], 'cross', r['cross'], 'rekeys', r['rekeys'], 'flushed', r['flushed'],
          'alarms', r['alarms'], 'cycles', r['cycles'])
    ok &= not bad
print('ALL OK' if ok else 'SOME FAILED')
