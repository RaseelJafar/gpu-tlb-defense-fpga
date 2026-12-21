"""Phase 6: pack the TRIMMED Phase 5 detector set (so it fits next to Phases 2 and 4b)
and compute the expected counters. Same golden data and same hardware model as Phase 5
(tools/pack_p5.py); only the trace list is shorter and the twiddle ROM stops at the
longest trace (the table is a prefix of the Phase 5 table, so the values are identical)."""
import json, sys
from pathlib import Path
import numpy as np, pandas as pd
sys.path.insert(0, str(Path(__file__).parent)); from hwmodel import *
V = Path(sys.argv[1]); O = Path(sys.argv[2]); O.mkdir(exist_ok=True)
KEEP = ["v1_static", "v2_idle", "v2_static", "v2_k16", "v2_k1", "pf_idle_r00", "pf_k16_r01", "pf_k1_r01",
        "atk_static_r01", "atk_k16_r01", "atk_k1_r01", "atkf_static_r01", "atkf_k16_r01"]
meta = json.load(open(V/"golden_meta.json")); THR = meta["thr100"]
T_all = np.load(V/"traces.npy", allow_pickle=True)
gr = pd.read_csv(V/"golden_rounds.csv")
alltr = meta["traces"]; idx = [i for i, t in enumerate(alltr) if t[0] in KEEP]
assert len(idx) == len(KEEP)
CLS = {"benign": 0, "attack": 1, "attack-fills": 2}; W60 = 60
trom = []; ttab = []; bq = []; bq_base = 0; gold = []
for ti in idx:
    name, cls, rows = alltr[ti]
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
    # golden rows in the order the core visits them: steer 0/1, A 0/1, k = 1..rows
    for steer in (0, 1):
        for A in (0, 1):
            sel = gr[(gr.trace == ti) & (gr.steer == steer) & (gr.A == A)].sort_values("k")
            for s, c, k, a in zip(sel.score100, sel.Cq, sel.k, sel.alarm_py):
                g60 = int((int(s) - (35*int(c) if int(k) < W60 else 0)) >= THR)
                gold.append(g60 << 32 | int(a) << 31 | int(s))
NMAXT = max(alltr[i][2] for i in idx)
def wr(f, vals, w): open(O/f, "w").write("\n".join(f"{v & ((1 << w)-1):0{(w+3)//4}x}" for v in vals) + "\n")
wr("trom.hex", trom, 16); wr("ttab.hex", ttab, 34); wr("bq.hex", bq, 25); wr("gold.hex", gold, 33)
tw = []
for N in range(NMIN, max(NMAXT, NMIN)+1): tw.extend(((c & 0x7FFFF) << 19) | (s & 0x7FFFF) for c, s in TW[N])
wr("tw.hex", tw, 38)
sizes = dict(NTR=len(idx), NRUN=4*len(idx), NTROM=len(trom), NTW=len(tw), NBQ=len(bq), NGOLD=len(gold), NMAXT=NMAXT)
print(sizes)

BQ = {}
for ti in idx:
    for steer in (0, 1):
        sel = gr[(gr.trace == ti) & (gr.steer == steer) & (gr.A == 0)].sort_values("k")
        for k, b in zip(sel.k, sel.Bq): BQ[(ti, steer, int(k))] = int(b)
def run(mode, warm=False):
    period = 19 if "period19" in mode else 20
    c = dict(prefixes=0, score_mism=0, alarm_mism=0, runs=0, ben_final=0, atk_final=0, atkf_final=0,
             ben_any=0, ben_any60=0, atk_lat_sum=0, atkf_lat_sum=0, bins=0, sig=0)
    recs = []; gi = 0
    for ti in idx:
        name, cls, rows = alltr[ti]
        for steer in (0, 1):
            S, D = rows_SD(T_all[ti], cls, steer)
            Cs = [C_q(S[:k], period, "nomean" in mode) for k in range(1, rows+1)]
            for A in (0, 1):
                first = first60 = 0
                for k in range(1, rows+1):
                    Cq, nb = Cs[k-1]; Hq = H_q(D[:k], "hpoff" in mode)
                    sc = score(A, BQ[(ti, steer, k)], Cq, Hq); al = sc >= THR
                    al60 = (sc - (35*Cq if k < W60 else 0)) >= THR
                    alu = al60 if warm else al
                    g = gold[gi]; gi += 1
                    c["prefixes"] += 1; c["bins"] += nb
                    c["sig"] = (((c["sig"] << 1) | (c["sig"] >> 31)) & 0xFFFFFFFF) ^ sc
                    c["score_mism"] += sc != (g & 0x7FFFFFFF)
                    c["alarm_mism"] += int(alu) != ((g >> 32) & 1 if warm else (g >> 31) & 1)
                    if alu and not first: first = k
                    if al60 and not first60: first60 = k
                c["runs"] += 1
                key = {"benign": "ben", "attack": "atk", "attack-fills": "atkf"}[cls]
                c[key+"_final"] += int(alu)
                if cls == "benign": c["ben_any"] += first > 0; c["ben_any60"] += first60 > 0
                else: c[key+"_lat_sum"] += first
                recs.append(dict(run=len(recs), name=name, cls=cls, steer=steer, A=A, rounds=rows,
                                 first=first, first60=first60, final_alarm=int(alu), final_score=sc))
    return c, recs
exp = {"sizes": sizes}
for warm in (False, True):
    for mode in ["normal", "nomean", "hpoff", "hpoff+nomean", "period19", "period19+nomean", "period19+hpoff", "period19+hpoff+nomean"]:
        c, recs = run(mode, warm); name = ("warm+" if warm else "") + mode; exp[name] = c; print(name, c)
        if mode == "normal": pd.DataFrame(recs).to_csv(O/("expected_runs_warm.csv" if warm else "expected_runs.csv"), index=False)
json.dump(exp, open(O/"expected.json", "w"), indent=1)
