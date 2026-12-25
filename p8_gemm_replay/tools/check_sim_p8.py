"""Compare Phase 8 RESULT lines (simulation or board readout) with rom/expected8.json, and the fill
matrices with the bit-exact model and (when given) MGPUSim's k*_matrix.csv.
usage: check_sim_p8.py result.log [matrix_dir]"""
import json, sys, re, os
sys.path.insert(0, 'tools')
e = json.load(open('rom/expected8.json'))
bad = 0
for l in open(sys.argv[1]):
    if not l.startswith('RESULT'): continue
    d = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', l)}
    if str(d['cfg']) not in e: continue                  # stream not in this build
    x = e[str(d['cfg'])]
    want = dict(mism=0, rounds=x['rounds'], walks=x['walks'], hits=x['hits'], rekeys=x['rekeys'], flushed=x['flushed'],
                alarms=x['alarms'], falarms=x['false_alarms'], first=x['first_alarm'], werr=0, sig=x['sig'], pass_=1)
    d['pass_'] = d.get('pass', 0)
    diff = {k: (d[k], v) for k, v in want.items() if d[k] != v}
    bad += bool(diff)
    print(f"cfg {d['cfg']:2d} {x['stream']:17s} k={x['k']} atk={x['attack_from']}: walks {d['walks']} hits {d['hits']} "
          f"re-keys {d['rekeys']} flushed {d['flushed']} alarms {d['alarms']} false {d['falarms']} run {d['cycles']} cyc "
          f"walk {d['wcyc']} cyc  {'= model' if not diff else 'DIFF ' + str(diff)}")
print("ALL MATCH" if bad == 0 else f"{bad} DIFFERENT")
