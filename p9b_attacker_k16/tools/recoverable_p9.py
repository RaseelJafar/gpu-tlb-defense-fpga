"""Recoverable share (MGPUSim liverekeyprobe analyze.py, Table 7.4 counterpart) from probe matrices.
recov(run) = probe contention inside the static footprint F0 / active rounds; share = recov / recov(static).
Active rounds = MGPUSim's rule: FULL rounds with victim activity (a partial last round does not count).
usage: recoverable_p9.py <static_probe.csv> <static_rounds.json> [static_summary.json]
                         name=<probe.csv>,<rounds.json>[,<summary.json>] ...
rounds.json = round records (walks per round); summary.json = MGPUSim summary (full_rounds); without it all
rounds are taken as full."""
import sys, json
def load(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
def active(rj, sj=None):
    R = json.load(open(rj)); full = json.load(open(sj))['full_rounds'] if sj else len(R)
    return sum(1 for r in R[:full] if r['walks'] > 0)
a = sys.argv[1:]; ssum = a[2] if len(a) > 2 and '=' not in a[2] else None
S = load(a[0]); F0 = [s for s in range(256) if sum(r[s] for r in S) > 0]
ref = sum(r[s] for r in S for s in F0) / active(a[1], ssum)
print(f'static: |F0| = {len(F0)} sets, recoverable per round {ref:.4f}')
for x in a[2 + (ssum is not None):]:
    nm, rest = x.split('='); p = rest.split(',')
    M = load(p[0]); act = active(p[1], p[2] if len(p) > 2 else None); rec = sum(r[s] for r in M for s in F0) / act
    print(f'{nm}: active rounds {act}  recoverable per round {rec:.4f}  share {rec / ref:.4f}')
