"""Phase 9 model: MGPUSim liverekeyprobe (attacker Prime+Probe tenant + GEMM victim), replayed.
Victim events (H/F/R) come from a recorded stream; the attacker primes all 256 sets x 8 ways at the start
and after every round, and probes (read-only) at every round end -> probe contention matrix (as in MGPUSim)."""
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from tlbmodel import TLB
from p8model import kset, load_events
M27 = (1 << 27) - 1
ATT = 2                                   # attacker tenant on the board (MGPUSim pid 9000)
def eviction_sets(key0, ways=8):
    es = [[] for _ in range(256)]; left = 256; r = 1          # akita BuildAllEvictionSets: VA = 1 MB, 2 MB, ...
    while left:
        s = kset(r & M27, key0)
        if len(es[s]) < ways:
            es[s].append(r)
            if len(es[s]) == ways: left -= 1
        r += 1
    return es
def resident(t, s, pid, region):
    return any(w and w[0] == pid and w[1] == region for w in t.ways[s])
def prime(t, es):
    for s in range(256):
        for region in es[s]:
            if resident(t, s, ATT, region): continue
            ways, order = t.ways[s], t.order[s]
            v = order[0]; ways[v] = (ATT, region, 1)          # sub 0 (region-aligned VA), evict LRU
            order.remove(v); order.append(v)
def probe(t, es):
    return [sum(1 for region in es[s] if not resident(t, s, ATT, region)) for s in range(256)]
def run(E, K, keysched=None, victim=1):
    """keysched=None: exact mode, re-key + flush at the recorded K events (flush count checked).
    keysched(active) -> new epoch or None: re-key every k active rounds (shortcut from a k1-equivalent stream).
    MGPUSim order at a round end: probe -> (re-key + flush) -> re-prime; the prime is done before the next H/F."""
    t = TLB(); es = eviction_sets(K[0]); prime(t, es)
    ep = 0; probe_rows = []; fill_rows = []; cur = [0]*256; have = False; active = 0
    fl = rot = mism = 0; pend = False
    for c, kd, p, st, v in E:
        kd = chr(kd)
        if kd in 'HF':
            if pend: prime(t, es); pend = False
            r, su = (v >> 20) & M27, (v >> 16) & 15
            s = kset(r, K[ep if p == victim else 0])
            if s != st: mism += 1
            res = t.access(s, p, r, su)
            if kd == 'F' or res[0] != 1:
                if p == victim: cur[s] += 1; have = True
        elif kd == 'R':
            if pend: prime(t, es); pend = False
            probe_rows.append(probe(t, es)); fill_rows.append(cur)
            if keysched is not None and st == 1 and have and sum(cur) > 0:
                active += 1; ne = keysched(active)
                if ne is not None: ep = ne; fl += t.flush(victim); rot += 1
            cur = [0]*256; pend = True
        elif kd == 'K' and keysched is None:
            ep = v & 0x7F; n = t.flush(victim); fl += n; rot += 1
            if n != st: mism += 1
    return probe_rows, fill_rows, dict(flushed=fl, rot=rot, mism=mism)
