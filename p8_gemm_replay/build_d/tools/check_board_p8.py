"""Turn logs/board_results_p8.txt (JTAG probe words + read-back) into RESULT lines, board fill
matrices (logs/board_matrix_<cfg>.csv) and round records, then compare: totals vs model
(check_sim_p8.py), every matrix vs the model (golden/matrix_<cfg>.csv) and, for the exact
streams and A with k off, vs MGPUSim's own k*_matrix.csv (directory given as 2nd argument)."""
import sys, subprocess, os, json
names = ["mism", "rounds", "walks", "hits", "rekeys", "flushed", "alarms", "falarms", "first", "react",
         "cycles", "werr", "dmax", "wcyc", "nev"]
lines = []; mats = {}; recs = {}
for l in open(sys.argv[1]):
    if l.startswith('#') or not l.strip(): continue
    p = l.split()
    if p[0].startswith('cfg'):
        v = int(p[2], 16)
        c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(names)}
        c["pass"] = (v >> 369) & 1; c["cfg"] = (v >> 371) & 63; c["sig"] = (v >> 377) & 0xFFFFFFFF
        if c["rounds"] == 0: continue                      # stream not in this build
        lines.append("RESULT " + " ".join(f"{k}={c[k]}" for k in ["cfg"] + names + ["sig", "pass"]))
    elif p[0].startswith('rec'):
        cfg = int(p[0][3:]); r = int(p[1]); w = [int(x) for x in p[2:]]
        rec = w[0]
        recs.setdefault(cfg, []).append(dict(round=r + 1, score=rec & 0xFFFFFFFF, walks=(rec >> 32) & 0xFFFF,
                                             alarm=(rec >> 48) & 1, epoch=(rec >> 49) & 0x7F, flushed=(rec >> 56) & 0xFFF))
        row = []
        for g in w[1:]: row += [(g >> (10*j)) & 0x3FF for j in range(8)]
        mats.setdefault(cfg, []).append(row)
os.makedirs('logs', exist_ok=True)
open("logs/board_results_p8_parsed.txt", "w").write("\n".join(lines) + "\n")
subprocess.run([sys.executable, "tools/check_sim_p8.py", "logs/board_results_p8_parsed.txt"])
exp = json.load(open('rom/expected8.json')); KS = [0, 1, 2, 4, 8, 16, 32, 64]
def load(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
bad = 0
for cfg, M in sorted(mats.items()):
    open(f'logs/board_matrix_{cfg}.csv', 'w').write(''.join(','.join(map(str, r)) + '\n' for r in M))
    json.dump(recs[cfg], open(f'logs/board_rounds_{cfg}.json', 'w'))
    g = load(f'golden/matrix_{cfg}.csv'); ok = g == M; bad += not ok
    msg = f"cfg {cfg:2d} {exp[str(cfg)]['stream']:17s} k={exp[str(cfg)]['k']}: board matrix {'== model' if ok else '!= MODEL'} ({len(M)} rounds, {sum(map(sum, M))} fills)"
    if len(sys.argv) > 2:
        k = exp[str(cfg)]['k']
        nm = ('static' if k == 0 else f'k{k}') if (cfg & 1 or k == 0) else None
        p = os.path.join(sys.argv[2], f'{nm}_matrix.csv') if nm else None
        if p and os.path.exists(p):
            mg = load(p); same = mg == M; bad += not same
            msg += f"; vs MGPUSim {nm}_matrix.csv: {'IDENTICAL' if same else 'DIFFERENT'}"
    print(msg)
print("MATRICES ALL MATCH" if bad == 0 else f"{bad} MATRIX DIFFERENCES")
