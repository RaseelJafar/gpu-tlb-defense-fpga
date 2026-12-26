"""Phase 9 packer: MGPUSim liverekeyprobe victim streams + the attacker's eviction sets -> FPGA ROMs + golden data.
usage: python3 tools/pack_p9.py --out DIR [timer=<k1-like.ev>] [k16=<path.ev>] [k8=...] [k4=...] [k2=...]
  timer=  one victim stream (MGPUSim k1 GEMM recording) that serves static, k64, k32 and k1: the attacker evicts
          the victim every round, so the victim's TLB behaviour is the same at these k; the board re-keys itself.
  kN=     the stream recorded from MGPUSim's own liverekeyprobe run with re-key every N rounds (re-keys at its K).
Writes rom/ev9.hex, pg9.hex, keys9.hex, es9.hex (2048 x 27-bit attacker regions {set, way}), st9.hex
(8 x {timer, base, len} by k code), gold9.hex (64 x 120 bits {walks24, flushed24, rounds8, sig32, probe16, xpid16}),
tw8.hex, expected9.json, nev.txt, golden/fills_<cfg>.csv, golden/probe_<cfg>.csv, golden/rounds_<cfg>.json.
cfg (6 bits = SW9..SW4): [3:1] k code (0 off,1,2,4,8,16,32,64)  [4] detector view: attacker tenant; [0],[5] = 0."""
import sys, json, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8model import load_events, load_keys
from streams9 import stream9
from p9model import eviction_sets
import pack_p8
from p9loop import run, KS
from hwmodel import TW, NMIN
K = load_keys(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vectors', 'epoch_keys.csv'))
TIMER_KS = [0, 64, 32, 1]
def sched(k):
    return (lambda a: (a // k) if k and a % k == 0 else None)
def union_stream(E):
    keep = set()
    for k in TIMER_KS:
        keep |= {e[0] for e in stream9(E, K, sched(k)) if chr(e[1]) == 'H'}
    return [e for e in E if chr(e[1]) in 'FR' or (chr(e[1]) == 'H' and e[0] in keep)]
if __name__ == '__main__':
    args = sys.argv[1:]; OUT = '.'
    if args[0] == '--out': OUT = args[1]; args = args[2:]
    OUT = os.path.abspath(OUT)
    paths = dict(a.split('=') for a in args)
    os.makedirs(OUT + '/rom', exist_ok=True); os.makedirs(OUT + '/golden', exist_ok=True)
    streams = {}                       # name -> event list
    if 'timer' in paths:
        streams['timer'] = union_stream(load_events(paths['timer']))
    for nm in ['k16', 'k8', 'k4', 'k2', 'k1', 'k32', 'k64']:
        if nm in paths: streams[nm] = stream9(load_events(paths[nm]), K)
    allw, tab, tups = [], {}, {}
    for nm, S in streams.items():
        w, t = pack_p8.words(S); tab[nm] = (len(allw), len(w)); allw += w; tups[nm] = t
    assert len(pages := pack_p8.pages) <= 2048, len(pages)
    os.chdir(OUT)
    open('rom/ev9.hex', 'w').write('\n'.join(f'{w:010x}' for w in allw) + '\n')
    open('rom/pg9.hex', 'w').write('\n'.join(f'{x:09x}' for x in sorted(pages, key=pages.get)) + '\n')
    # stream table by k code: recorded stream if present, else the timer stream for static/k64/k32/k1
    st = []; src = {}
    for kc in range(8):
        nm = f'k{KS[kc]}'
        if nm in tab: st.append((0,) + tab[nm]); src[kc] = (nm, None)
        elif 'timer' in tab and KS[kc] in TIMER_KS: st.append((1,) + tab['timer']); src[kc] = ('timer', KS[kc])
        else: st.append((0, 0, 0))
    open('rom/st9.hex', 'w').write('\n'.join(f'{(t << 40) | (b << 20) | n:011x}' for t, b, n in st) + '\n')
    kw = []
    for rows, off in K:
        x = off
        for r in range(7, -1, -1): x = (x << 27) | rows[r]
        kw.append(f'{x:056x}')
    open('rom/keys9.hex', 'w').write('\n'.join(kw) + '\n')
    es = eviction_sets(K[0])
    open('rom/es9.hex', 'w').write('\n'.join(f'{r:07x}' for s in range(256) for r in es[s]) + '\n')
    gold = []; exp = {}
    for cfg in range(64):
        kc = (cfg >> 1) & 7; att = (cfg >> 4) & 1
        if (cfg & 0x21) or kc not in src: gold.append(0); continue
        nm, tk = src[kc]
        tot, recs, rows, prows = run(tups[nm], K, timer_k=tk, view_att=bool(att))
        M24, M16 = (1 << 24) - 1, (1 << 16) - 1
        gold.append(((tot['walks'] & M24) << 96) | ((tot['flushed'] & M24) << 72) | ((tot['rounds'] & 255) << 64)
                    | (tot['sig'] << 32) | ((tot['probe'] & M16) << 16) | (tot['cross'] & M16))
        tot.update(cfg=cfg, stream=nm, k=KS[kc], view=('attacker' if att else 'victim'))
        exp[cfg] = tot
        if not att:
            open(f'golden/fills_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in rows))
            open(f'golden/probe_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in prows))
            json.dump(recs, open(f'golden/rounds_{cfg}.json', 'w'))
    open('rom/gold9.hex', 'w').write('\n'.join(f'{g:030x}' for g in gold) + '\n')
    json.dump(exp, open('rom/expected9.json', 'w'), indent=1)
    tw = []
    for N in range(NMIN, 96 + 1): tw.extend(((c & 0x7FFFF) << 19) | (s & 0x7FFFF) for c, s in TW[N])
    open('rom/tw8.hex', 'w').write('\n'.join(f'{v:010x}' for v in tw) + '\n')
    nev = -(-len(allw) // 1024) * 1024
    open('rom/nev.txt', 'w').write(str(nev))
    print('events', len(allw), 'NEV', nev, 'pages', len(pages), 'streams', tab)
    for c in sorted(exp):
        e = exp[c]
        print(c, e['stream'], 'k', e['k'], e['view'], {x: e[x] for x in ['rounds', 'walks', 'probe', 'cross', 'flushed', 'rekeys', 'alarms', 'false_alarms', 'first_alarm', 'mism']})
