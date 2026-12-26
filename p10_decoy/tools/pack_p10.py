"""Phase 10 packer + golden model: the PoC's reactive deception (Phase 5 of the PoC, demo_phase5.py and deceive/)
done with real TLB entries.

One observation (= one PoC fingerprint) on the board:
  clear TLB -> attacker primes 256 sets x 8 (its eviction sets, pid 2) -> victim installs c[s] regions in set s
  (pid 1; c = the PoC's noisy fingerprint of one website) -> [decoy unit installs d[s] hypervisor regions
  (pid 3)] -> attacker probes 256 x 8 (read-only) -> contention row.
The decoy d is the PoC's own injection (deceive/deception.py: strength x jitter x decoy template x coverage
mask + noise), drawn with the PoC's RNG in the PoC's order, made physical: a decoy can only ADD entries, so
negative injections are 0, and a set has 8 ways, so at most 8 decoy entries per set.

usage: python3 tools/pack_p10.py <PoC dir> [--out DIR]
cfg 0: clean, all 500 test fingerprints (baseline accuracy + the genuine decoy-site rows)
cfg 1-4: strength 0.25/0.5/1/2, PoC draw A (classification), 480 fingerprints of sites 1-24
cfg 5-8: strength 0.25/0.5/1/2, PoC draw B (the audit's fresh draw), same 480 fingerprints
ROMs (rom/): vic10.hex (500 x 256 nibbles, addr {obs, set}), dec10.hex (decoy stream, 40-bit words),
dhs10.hex (45 decoy hot sets), rga10/rgv10/rgd10.hex (2048 regions each, addr {set, way}),
st10.hex (16 x {nobs 9, vfirst 9, dbase 17, on 1}), gold10.hex (16 x 176 bits), expected10.json, golden/probe_<cfg>.csv"""
import sys, os, json, copy
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from tlbmodel import TLB
from p8model import kset, load_keys
from p9model import eviction_sets, prime, probe, resident

POC = os.path.abspath(sys.argv[1]); OUT = '.'
if '--out' in sys.argv: OUT = sys.argv[sys.argv.index('--out') + 1]
sys.path.insert(0, POC)
import config
from deceive.websites import WebsiteSet
K = load_keys(os.path.join(HERE, '..', 'vectors', 'epoch_keys.csv'))
M27 = (1 << 27) - 1
DECOY = 0
STR = list(config.DECEPTION_STRENGTHS)          # 0.25, 0.5, 1.0, 2.0

def region_table(start):
    """8 regions per set under the published key (key 0), VA = 1 MB x r from r = start."""
    t = [[] for _ in range(256)]; left = 256; r = start
    while left:
        s = kset(r & M27, K[0])
        if len(t[s]) < 8:
            t[s].append(r)
            if len(t[s]) == 8: left -= 1
        r += 1
    return t

def poc_data():
    """Exactly demo_phase5.py's data and RNG order, with the physical decoy (integer counts d >= 0, <= 8)."""
    rng = np.random.default_rng(config.SEED)
    ws = WebsiteSet(); Xtr, ytr, Xte, yte = ws.dataset()
    dt = ws.templates[DECOY]
    m = yte != DECOY
    draws = {}
    for i, st in enumerate(STR):
        for call in 'AB':                                    # A: deceive() for the classifier, B: for the audit
            p = Xte[m].astype(float)
            s = st * (1.0 + rng.normal(0, 0.15, (p.shape[0], 1)))
            mask = (rng.random(p.shape) < 0.8).astype(float)
            inj = s * dt[None, :] * mask + rng.normal(0, 0.3, p.shape)
            draws[(i, call)] = np.minimum(np.maximum(np.round(inj), 0), 8).astype(int)
    return ws, Xtr, ytr, Xte.astype(int), yte, draws

def install(t, s, pid, region):
    """access (op 0, sub 0) and return (evicted pid or 0)."""
    ways, order = t.ways[s], t.order[s]
    old = ways[order[0]]
    hit = any(w and w[0] == pid and w[1] == region for w in ways)
    t.access(s, pid, region, 0)
    return 0 if (hit or old is None) else old[0]

def observe(primed, c, d, ra, rv, rd):
    t = copy.deepcopy(primed)
    st = dict(vins=0, dins=0, vevd=0, aevv=0, aevd=0)
    for s in range(256):
        for j in range(c[s]):
            e = install(t, s, 1, rv[s][j]); st['vins'] += 1; st['aevv'] += (e == 2)
    if d is not None:
        for s in range(256):
            for j in range(d[s]):
                e = install(t, s, 3, rd[s][j]); st['dins'] += 1; st['vevd'] += (e == 1); st['aevd'] += (e == 2)
    row = probe(t, ra)
    return row, st

if __name__ == '__main__':
    ws, Xtr, ytr, Xte, yte, draws = poc_data()
    os.makedirs(OUT + '/rom', exist_ok=True); os.makedirs(OUT + '/golden', exist_ok=True)
    ra = eviction_sets(K[0])                    # attacker (as Phase 9a): r = 1, 2, 3, ...
    rv = region_table(1 << 20)                  # victim regions (VA 1 TB up)
    rd = region_table(1 << 21)                  # decoy regions, hypervisor-owned (VA 2 TB up)
    hot = [int(s) for s in np.nonzero(ws.templates[DECOY])[0]]
    assert len(hot) == 45
    t0 = TLB(); prime(t0, ra)
    first = int(np.nonzero(yte != DECOY)[0][0]); assert first == 20 and (yte[:20] == 0).all()
    # ---- decoy stream: per fingerprint 5 dense words (45 hot sets, 10 nibbles each; word 4 bits [24:20] =
    #      noise count n) + ceil(n/5) words of 5 noise set indices (d = 1 there) ----
    dec = []; dbase = {}
    for ci in range(1, 9):
        i, call = (ci - 1) % 4, 'AB'[(ci - 1) // 4]
        D = draws[(i, call)]; dbase[ci] = len(dec)
        for o in range(D.shape[0]):
            noise = [s for s in range(256) if s not in hot and D[o, s] > 0]
            assert all(D[o, s] == 1 for s in noise) and len(noise) < 32
            nib = [int(D[o, s]) for s in hot] + [0] * 5
            for w in range(5):
                x = 0
                for k in range(10): x |= nib[10*w + k] << (4*k)
                if w == 4: x |= len(noise) << 20
                dec.append(x)
            for w in range(0, len(noise), 5):
                x = 0
                for k, s in enumerate(noise[w:w+5]): x |= s << (8*k)
                dec.append(x)
    assert len(dec) < (1 << 17)
    open(OUT + '/rom/dec10.hex', 'w').write('\n'.join(f'{x:010x}' for x in dec) + '\n')
    open(OUT + '/rom/vic10.hex', 'w').write('\n'.join(f'{int(v):x}' for row in Xte for v in row) + '\n')
    open(OUT + '/rom/dhs10.hex', 'w').write('\n'.join(f'{s:02x}' for s in hot) + '\n')
    for nm, tb in [('rga10', ra), ('rgv10', rv), ('rgd10', rd)]:
        open(f'{OUT}/rom/{nm}.hex', 'w').write('\n'.join(f'{tb[s][j]:07x}' for s in range(256) for j in range(8)) + '\n')
    # ---- golden per cfg ----
    gold = [0] * 16; st_tab = [0] * 16; exp = {}
    for ci in range(9):
        if ci == 0: C, D, vf = Xte, None, 0
        else:
            i, call = (ci - 1) % 4, 'AB'[(ci - 1) // 4]
            C, D, vf = Xte[first:], draws[(i, call)], first
        tot = dict(obs=0, ptot=0, vins=0, dins=0, vevd=0, aevv=0, aevd=0); sig = 0; rows = []
        for o in range(C.shape[0]):
            row, st = observe(t0, C[o], None if D is None else D[o], ra, rv, rd)
            want = np.minimum(C[o] + (0 if D is None else D[o]), 8)
            assert list(want) == row, (ci, o)                      # the physical additive model holds exactly
            rows.append(row); tot['obs'] += 1; tot['ptot'] += sum(row)
            for k in st: tot[k] += st[k]
            for g in range(16):
                w = 0
                for k in range(16): w |= row[16*g + k] << (4*k)
                sig = (((sig << 1) | (sig >> 31)) & 0xFFFFFFFF) ^ (w & 0xFFFFFFFF) ^ (w >> 32)
        tot['sig'] = sig
        st_tab[ci] = (C.shape[0] << 27) | (vf << 18) | ((dbase.get(ci, 0)) << 1) | (ci > 0)
        M = (1 << 24) - 1
        gold[ci] = ((tot['ptot'] & M) << 152) | ((tot['vins'] & M) << 128) | ((tot['dins'] & M) << 104) | \
                   ((tot['vevd'] & M) << 80) | ((tot['aevv'] & M) << 56) | ((tot['aevd'] & M) << 32) | sig
        tot.update(cfg=ci, strength=None if ci == 0 else STR[(ci - 1) % 4], draw=None if ci == 0 else 'AB'[(ci - 1) // 4])
        exp[ci] = tot
        open(f'{OUT}/golden/probe_{ci}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in rows))
        print(ci, tot)
    open(OUT + '/rom/st10.hex', 'w').write('\n'.join(f'{x:010x}' for x in st_tab) + '\n')
    open(OUT + '/rom/gold10.hex', 'w').write('\n'.join(f'{g:044x}' for g in gold) + '\n')
    json.dump(exp, open(OUT + '/rom/expected10.json', 'w'), indent=1)
    np.savez(OUT + '/golden/poc_sets.npz', Xtr=Xtr, ytr=ytr, Xte=Xte, yte=yte)
    print('decoy stream words', len(dec), 'victim nibbles', Xte.size)
