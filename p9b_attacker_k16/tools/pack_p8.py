"""Phase 8 packer: MGPUSim event streams -> FPGA ROMs + golden data.
usage: python3 tools/pack_p8.py [--out DIR] [--no-whatif] [--no-static] [--fills-only] <static.ev> [k<N>=<path.ev> ...]
  (the 8 exact streams do not fit in one FPGA: build A = what-if + static,k8,k16,k32,k64;
   build B = k2,k4 (--no-whatif --no-static --fills-only); build C = k1 (same flags))
  - the static stream gives the what-if stream (SW4=0, the board re-keys every k) and the exact
    static stream (SW4=1, k off); each k<N>= adds the exact stream of MGPUSim's k=N run.
Writes rom/ev8.hex (40-bit event words, all streams back to back), rom/pg8.hex (page dictionary),
rom/st8.hex (16 x {base, len}), rom/keys8.hex (128 epoch keys), rom/gold8.hex (totals per cfg),
rom/tw8.hex (detector twiddles), rom/expected8.json, golden/matrix_<cfg>.csv, golden/rounds_<cfg>.json.
Event word: [39:38] kind 0=H 1=F 2=R 3=K | [18:0] gap in FPGA cycles (GPU cycles / 20)
  H/F: [37:27] page index (pg8: {pid 2, VA[46:20], VA[19:16]}) [26:19] akita set
  R:   [19] full round      K: [25:19] key epoch, [37:26] entries flushed by akita
cfg (6 bits = SW9..SW4): [0] exact  [3:1] k code (0 off,1,2,4,8,16,32,64)  [4] attack from round 31"""
import sys, json, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8model import load_events, load_keys
from streams import stream_A, stream_B
from p8loop import run, KS
from hwmodel import TW, NMIN
ATK = 31
K = load_keys(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vectors', 'epoch_keys.csv'))
pages = {}
def words(S):
    out = []; prev = None; tup = []
    for c, kd, p, st, v in S:
        kd = chr(kd); g = 0 if prev is None else c // 20 - prev // 20; prev = c
        g = min(g, (1 << 19) - 1)
        if kd in 'HF':
            reg, sub = (v >> 20) & ((1 << 27) - 1), (v >> 16) & 15
            pg = pages.setdefault(((p & 3) << 31) | (reg << 4) | sub, len(pages))
            w = ((0 if kd == 'H' else 1) << 38) | (pg << 27) | (st << 19) | g
            tup.append((kd, g, p, reg, sub, st, 0))
        elif kd == 'R':
            w = (2 << 38) | ((st & 1) << 19) | g; tup.append(('R', g, 0, 0, 0, 0, st & 1))
        else:
            val = (v & 0x7F) | ((st & 0xFFF) << 7)
            w = (3 << 38) | ((st & 0xFFF) << 26) | ((v & 0x7F) << 19) | g; tup.append(('K', g, 0, 0, 0, 0, val))
        out.append(w)
    lastR = max([i for i, t in enumerate(tup) if t[0] == 'R'], default=-1)
    if any(t[0] in 'HF' for t in tup[lastR + 1:]):          # close the last (partial) round
        out.append(2 << 38); tup.append(('R', 0, 0, 0, 0, 0, 0))
    return out, tup
if __name__ == '__main__':
    args = sys.argv[1:]; OUT = '.'
    if args[0] == '--out': OUT = args[1]; args = args[2:]
    nowhat = '--no-whatif' in args; nostat = '--no-static' in args; fo = '--fills-only' in args
    args = [a for a in args if not a.startswith('--no-') and a != '--fills-only']
    os.makedirs(OUT + '/rom', exist_ok=True); os.makedirs(OUT + '/golden', exist_ok=True); os.chdir(OUT)
    E0 = load_events(args[0])
    streams = {}
    if not nowhat: streams['A'] = stream_A(E0)
    if not nostat: streams[0] = stream_B(E0, K)
    del E0
    for a in args[1:]:
        nm, path = a.split('=')
        E = load_events(path); streams[KS.index(int(nm[1:]))] = stream_B(E, K, fills_only=fo); del E
    allw, tab, tups = [], {}, {}
    for key, S in streams.items():
        w, t = words(S); tab[key] = (len(allw), len(w)); allw += w; tups[key] = t
    assert len(pages) <= 2048, len(pages)
    open('rom/ev8.hex', 'w').write('\n'.join(f'{w:010x}' for w in allw) + '\n')
    pg = sorted(pages, key=pages.get)
    open('rom/pg8.hex', 'w').write('\n'.join(f'{x:09x}' for x in pg) + '\n')
    st = [tab.get('A', (0, 0))] * 8 + [tab.get(kc, (0, 0)) for kc in range(8)]
    open('rom/st8.hex', 'w').write('\n'.join(f'{b:05x}{n:05x}' for b, n in st) + '\n')
    kw = []
    for rows, off in K:
        x = off
        for r in range(7, -1, -1): x = (x << 27) | rows[r]
        kw.append(f'{x:056x}')
    open('rom/keys8.hex', 'w').write('\n'.join(kw) + '\n')
    os.makedirs('golden', exist_ok=True)
    gold = []; exp = {}
    for cfg in range(64):
        ex = cfg & 1; kc = (cfg >> 1) & 7; atk = (cfg >> 4) & 1
        key = kc if ex else 'A'
        if (cfg >> 5) or key not in tups: gold.append(0); continue
        tot, recs, rows = run(tups[key], K, bool(ex), 0 if ex else KS[kc], ATK if atk else 0)
        gold.append((tot['walks'] << 64) | (tot['flushed'] << 40) | (tot['rounds'] << 32) | tot['sig'])
        tot.update(cfg=cfg, stream=('exact' if ex else 'what-if'), k=KS[kc], attack_from=ATK if atk else None)
        exp[cfg] = tot
        if atk == 0:
            open(f'golden/matrix_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in rows))
            json.dump(recs, open(f'golden/rounds_{cfg}.json', 'w'))
    open('rom/gold8.hex', 'w').write('\n'.join(f'{g:024x}' for g in gold) + '\n')
    json.dump(exp, open('rom/expected8.json', 'w'), indent=1)
    tw = []
    for N in range(NMIN, 96 + 1): tw.extend(((c & 0x7FFFF) << 19) | (s & 0x7FFFF) for c, s in TW[N])
    open('rom/tw8.hex', 'w').write('\n'.join(f'{v:010x}' for v in tw) + '\n')
    nev = -(-len(allw) // 1024) * 1024
    open('rom/nev.txt', 'w').write(str(nev))
    print('events', len(allw), 'NEV', nev, 'pages', len(pages), 'streams', {str(k): v for k, v in tab.items()})
    for c in sorted(exp):
        e = exp[c]
        print(c, e['stream'], 'k', e['k'], 'atk', e['attack_from'], {x: e[x] for x in ['rounds', 'walks', 'hits', 'flushed', 'rekeys', 'alarms', 'false_alarms', 'first_alarm', 'mism']})
