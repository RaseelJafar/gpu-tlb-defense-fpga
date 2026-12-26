"""Phase 8 stream builders (both consumed bit-exactly by the RTL and by p8model.replay).
A ('what-if'): from the static (k off) MGPUSim stream: every F, every R, and for each
   (pid, 64 KB page) only the FIRST H of each round. With k off on the board this gives exactly
   MGPUSim's static fills (checked); with k on, the board re-keys every k active rounds itself.
B ('exact'): from a re-keyed MGPUSim stream: every F, R, K, and only the H events that change the
   TLB state (way not already most-recent) under that run's own keys -> bit-exact replay of akita.
   fills_only (builds B and C, k1 k2 k4 - too many events otherwise): drop every H. akita never evicts a
   valid entry in these runs (L2_evictValid = 0), so LRU order never decides anything; checked by
   p8loop: identical walks, flushes, sets and fill matrix with and without the H events."""
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from p8model import load_events, load_keys, kset
from tlbmodel import TLB
M27 = (1 << 27) - 1
def stream_A(E):
    out = []; seen = set()
    for e in E:
        kd = chr(e[1])
        if kd == 'H':
            key = (e[2], e[4] >> 16)
            if key in seen: continue
            seen.add(key); out.append(e)
        elif kd == 'F': out.append(e)
        elif kd == 'R': out.append(e); seen = set()
    while out and chr(out[-1][1]) == 'H': out.pop()     # trailing lookups after the last round: no-ops
    return out
def stream_B(E, K, victim=1, fills_only=False):
    out = []; t = TLB(); ep = {}
    for e in E:
        c, kd, p, s, v = e; kd = chr(kd)
        if kd in 'HF':
            r, su = (v >> 20) & M27, (v >> 16) & 15
            st = kset(r, K[ep.get(p, 0)])
            if kd == 'H' and fills_only: continue      # visits only reorder LRU; with no valid eviction (akita
                                                        # L2_evictValid = 0) they cannot change any fill, flush or set
            if kd == 'H':
                mru = t.order[st][-1]; w = t.ways[st][mru]
                if w and w[0] == p and w[1] == r and (w[2] >> su) & 1: continue   # no-op visit
            t.access(st, p, r, su); out.append(e)
        elif kd == 'R': out.append(e)
        elif kd == 'K': ep[p] = v; t.flush(p); out.append(e)
    return out
if __name__ == '__main__':
    from collections import Counter
    K = load_keys(sys.argv[2]); E = load_events(sys.argv[1])
    for nm, S in (('A', stream_A(E)), ('B', stream_B(E, K))):
        print(nm, len(S), Counter(chr(e[1]) for e in S))
