"""Compare the RESULT lines of the Phase 7 simulation (or board readout) with rom/expected.json."""
import json, sys, re
e = json.load(open('rom/expected.json'))
bad = 0
for f in sys.argv[1:]:
    for l in open(f):
        if not l.startswith('RESULT'): continue
        d = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', l)}
        x = e[str(d['cfg'])]
        want = dict(mism=0, rounds=96, alarms=x['alarms'], rekeys=x['rekeys'], frekeys=x['false_alarms'],
                    first=x['first_alarm'], misses=x['misses'], vmiss=x['vmiss'], flushed=x['flushed'],
                    werr=0, hits=x['hits'], sig=x['sig'], pass_=1)
        d['pass_'] = d.get('pass', 0)
        diff = {k: (d[k], v) for k, v in want.items() if d[k] != v}
        bad += bool(diff)
        print(f"cfg {d['cfg']:2d} (k={x['k']}, attack from {x['start']}, detector {x['detector']}): "
              f"re-keys {d['rekeys']} alarms {d['alarms']} false {d['frekeys']} first {d['first']} detect {d['react']} cyc "
              f"misses {d['misses']} run {d['cycles']} cyc  {'= model' if not diff else 'DIFF ' + str(diff)}")
print("ALL MATCH" if bad == 0 else f"{bad} DIFFERENT")
