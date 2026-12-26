"""Compare tb_p10 output (RESULT lines and sim_probe_<cfg>.csv) with the model (rom/expected10.json, golden/).
usage: python3 tools/check_sim_p10.py [sim.log]   (run from the phase folder)"""
import sys, json, re, os
LOG = sys.argv[1] if len(sys.argv) > 1 else 'sim.log'
exp = json.load(open('rom/expected10.json'))
ok = True
for line in open(LOG):
    if not line.startswith('RESULT'): continue
    r = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', line)}
    e = exp[str(r['cfg'])]
    bad = [(k, r[k], e[k]) for k in ['obs', 'ptot', 'vins', 'dins', 'vevd', 'aevv', 'aevd', 'sig'] if r[k] != e[k]]
    if r['mism'] or r['pass'] != 1: bad.append(('pass', r['pass'], 1))
    f = f"sim_probe_{r['cfg']}.csv"
    same = os.path.exists(f) and open(f).read().split() == open(f"golden/probe_{r['cfg']}.csv").read().split()
    if not same: bad.append(('probe matrix', 'differs', 'golden'))
    lab = 'clean' if r['cfg'] == 0 else f"strength {e['strength']} draw {e['draw']}"
    print(f"cfg {r['cfg']} {lab:20s} {'OK' if not bad else 'FAIL ' + str(bad)} | probe {r['ptot']} decoy entries {r['dins']} "
          f"victim evicted by decoy {r['vevd']} run cycles {r['cycles']} | matrix {'== model' if same else '!= MODEL'}")
    ok &= not bad
print('ALL OK' if ok else 'SOME FAILED')
