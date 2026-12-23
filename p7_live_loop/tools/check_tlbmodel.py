"""Check tlbmodel.py against akita: every access outcome and the per-k totals (rekey_totals.csv)."""
import csv, sys
sys.path.insert(0, 'tools'); from tlbmodel import *
keys = load_keys('vectors/epoch_keys.hex'); tr = load_trace('vectors/rekey_trace50.hex')
tot = {int(r['k']): r for r in csv.DictReader(open('vectors/rekey_totals.csv'))}
for mode, k in enumerate([0, 1, 2, 4, 8, 16]):
    t = TLB(); epoch = 0; mism = hits = miss = vmiss = cross = flushed = rekeys = 0
    for a, (pid, region, sub, codes) in enumerate(tr):
        if k and a and a % 1024 == 0 and (a // 1024) % k == 0:
            epoch += 1; rekeys += 1; flushed += t.flush(1)
        s = keyed_set(region, keys[epoch if pid == 1 else 0])
        r = t.access(s, pid, region, sub)
        mism += CODE[r] != codes[mode]; hits += r[0]; miss += 1 - r[0]; vmiss += (1 - r[0]) * (pid == 1); cross += r[3]
    T = tot[k]
    ok = mism == 0 and (hits, miss, vmiss, cross, flushed, rekeys) == tuple(int(T[x]) for x in ['hits', 'misses', 'victim_misses', 'evict_cross', 'flushed', 'rekeys'])
    print(f"k={k:2d} mism={mism} hits={hits} misses={miss} victim={vmiss} cross={cross} flushed={flushed} rekeys={rekeys}  {'= akita' if ok else 'DIFFERENT'}")
