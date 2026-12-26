"""Phase 9 stream builder: victim events with the attacker present. Keeps every F, R (and K), and only the
H events that change the TLB state (way not already most recent) under the full model (victim + primed
attacker), so the board's replay of the kept events equals the full replay."""
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from p9model import eviction_sets, prime, probe, kset, M27
from tlbmodel import TLB
def stream9(E, K, keysched=None, victim=1):
    t = TLB(); es = eviction_sets(K[0]); prime(t, es)
    ep = 0; out = []; have = False; active = 0; pend = False; cur = 0
    for e in E:
        c, kd, p, st, v = e; kd = chr(kd)
        if kd in 'HF':
            if pend: prime(t, es); pend = False
            r, su = (v >> 20) & M27, (v >> 16) & 15
            s = kset(r, K[ep if p == victim else 0])
            if kd == 'H':
                mru = t.order[s][-1]; w = t.ways[s][mru]
                if w and w[0] == p and w[1] == r and (w[2] >> su) & 1: continue
            res = t.access(s, p, r, su)
            if kd == 'F' or res[0] != 1:
                if p == victim: cur += 1; have = True
            out.append((c, ord(kd), p, s, v))          # set recomputed under this k's key schedule
        elif kd == 'R':
            if pend: prime(t, es); pend = False
            out.append(e)
            if keysched is not None and st == 1 and have and cur > 0:
                active += 1; ne = keysched(active)
                if ne is not None: ep = ne; t.flush(victim)
            cur = 0; pend = True
        elif kd == 'K' and keysched is None:
            ep = v & 0x7F; t.flush(victim); out.append(e)
    return out
