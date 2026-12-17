"""Pack the Phase 5 ROMs and compute the expected board counters (normal + fault modes)."""
import json, sys, math
from pathlib import Path
import numpy as np, pandas as pd
sys.path.insert(0, str(Path(__file__).parent)); from hwmodel import *
V = Path(sys.argv[1]); O = Path(sys.argv[2]); O.mkdir(exist_ok=True)
meta = json.load(open(V/"golden_meta.json")); THR = meta["thr100"]
T_all = np.load(V/"traces.npy", allow_pickle=True)
gr = pd.read_csv(V/"golden_rounds.csv")
traces = meta["traces"]; CLS = {"benign": 0, "attack": 1, "attack-fills": 2}
W60 = 60
# --- ROMs ---
trom = []; ttab = []; bq = []; bq_base = 0
for ti, (name, cls, rows) in enumerate(traces):
    base = len(trom)//64
    if cls != "attack":
        for row in T_all[ti]:
            r = [min(int(v), 8) for v in row]
            for w in range(64): trom.append(r[4*w] | r[4*w+1] << 4 | r[4*w+2] << 8 | r[4*w+3] << 12)
    ttab.append((CLS[cls] << 32) | (rows << 25) | (base << 13) | bq_base)
    for steer in (0, 1):
        sel = gr[(gr.trace == ti) & (gr.steer == steer) & (gr.A == 0)].sort_values("k")
        assert len(sel) == rows; bq += sel.Bq.tolist()
    bq_base += 2*rows
assert len(trom)//64 < 4096 and bq_base < 8192
def wr(f, vals, w): open(O/f, "w").write("\n".join(f"{v & ((1 << w)-1):0{(w+3)//4}x}" for v in vals) + "\n")
wr("trom.hex", trom, 16); wr("ttab.hex", ttab, 34); wr("bq.hex", bq, 25)
tw = [];  [tw.extend(((c & 0x7FFFF) << 19) | (s & 0x7FFFF) for c, s in TW[N]) for N in range(NMIN, NMAX+1)]
assert all(tw_base(N) == sum(range(NMIN, N)) for N in range(NMIN, NMAX+1))
wr("tw.hex", tw, 38)
gold = [int(a) << 31 | int(s) for a, s in zip(gr.alarm_py, gr.score100)]; wr("gold.hex", gold, 32)
print("trom words", len(trom), "rows", len(trom)//64, "tw", len(tw), "bq", len(bq), "gold", len(gold))

# --- full hardware model run (also checks golden scores) ---
def run(mode):
    period = 19 if "period19" in mode else 20
    c = dict(prefixes=0, score_mism=0, alarm_mism=0, runs=0, ben_final=0, atk_final=0, atkf_final=0,
             ben_any=0, ben_any60=0, atk_lat_sum=0, atkf_lat_sum=0, bins=0, sig=0)
    recs = []; gi = 0
    for ti, (name, cls, rows) in enumerate(traces):
        for steer in (0, 1):
            S, D = rows_SD(T_all[ti], cls, steer)
            Cs = [C_q(S[:k], period, "nomean" in mode) for k in range(1, rows+1)]
            for A in (0, 1):
                first = first60 = 0
                for k in range(1, rows+1):
                    Bq = int(bq[gi_b(ti, steer, k)]) if False else None
                    Bq = BQ[(ti, steer, k)]
                    Cq, nb = Cs[k-1]; Hq = H_q(D[:k], "hpoff" in mode)
                    sc = score(A, Bq, Cq, Hq); al = sc >= THR
                    al60 = (sc - (35*Cq if k < W60 else 0)) >= THR
                    g = gold[gi]; gi += 1
                    c["prefixes"] += 1; c["bins"] += nb
                    c["sig"] = (((c["sig"] << 1) | (c["sig"] >> 31)) & 0xFFFFFFFF) ^ sc
                    c["score_mism"] += sc != (g & 0x7FFFFFFF); c["alarm_mism"] += int(al) != (g >> 31)
                    if al and not first: first = k
                    if al60 and not first60: first60 = k
                c["runs"] += 1
                key = {"benign": "ben", "attack": "atk", "attack-fills": "atkf"}[cls]
                c[key+"_final"] += int(al)
                if cls == "benign": c["ben_any"] += first > 0; c["ben_any60"] += first60 > 0
                else: c[key+"_lat_sum"] += first
                recs.append(dict(run=len(recs), name=name, cls=cls, steer=steer, A=A, rounds=rows,
                                 first=first, first60=first60, final_alarm=int(al), final_score=sc))
    return c, recs
BQ = {}
for ti, (name, cls, rows) in enumerate(traces):
    for steer in (0, 1):
        sel = gr[(gr.trace == ti) & (gr.steer == steer) & (gr.A == 0)].sort_values("k")
        for k, b in zip(sel.k, sel.Bq): BQ[(ti, steer, int(k))] = int(b)
exp = {}
for mode in ["normal", "nomean", "hpoff", "hpoff+nomean", "period19", "period19+nomean", "period19+hpoff", "period19+hpoff+nomean"]:
    c, recs = run(mode); exp[mode] = c; print(mode, c)
    if mode == "normal": pd.DataFrame(recs).to_csv(O/"expected_runs.csv", index=False)
json.dump(exp, open(O/"expected.json", "w"), indent=1)
