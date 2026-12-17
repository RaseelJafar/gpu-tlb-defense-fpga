"""Phase 5 golden data: the Phase Two (Board 3a) fused detector, round by round.

Inputs are exactly the Board 3a inputs:
  benign  : victim-fill matrices of the live-rekey runs (v1, v2) and of the probe runs
  attack  : 'access' footprint T[r,s] = 8 for every set and active round (derived, as in Board 3a)
  attack-f: attacker fill matrices of the probe runs (sensitivity)
For every trace, view (raw / steered) and A flag, and every round prefix, the PoC's own
detect/ code gives A, B, C, honeypot, fuse and alarm. A bit-exact integer model of the
FPGA arithmetic is computed next to it and compared.
"""
import json, sys, math
from pathlib import Path
import numpy as np

POC = Path(sys.argv[1]); RES = Path(sys.argv[2]); OUT = Path(sys.argv[3])
sys.path.insert(0, str(POC))
import config
from detect.fusion import fuse
from detect.layer_a_provenance import provenance_score
from detect.layer_c_rhythm import rhythm_score
from evaluation.harness import build_dataset
from evaluation.metrics import operating_point

ds = build_dataset(n_seeds=24)
hp, macro = ds["hp_obj"], ds["macro_model"]
thr = operating_point(ds["label"], ds["fuse"], max_fpr=0.05)["threshold"]
DARK = hp.dark.tolist(); PERIOD = max(2, int(config.ROUNDS_PER_SLICE))
BEN_MAC, ATK_MAC = (0.85, 0.60), (0.14, 0.88)
print("threshold", thr, "dark", DARK, "period", PERIOD)

# ---------- traces ----------
traces = []   # (name, cls, T int array)
def load(f): return np.minimum(np.loadtxt(f, delimiter=",", dtype=np.int64, ndmin=2), 8).astype(np.int64)
for src, d, names in [("v1", RES/"live-rekey/v1-linear-repeat1/runs", ["idle","static","k32","k16","k8","k4","k2","k1"]),
                      ("v2", RES/"live-rekey/v2-affine-repeat8/runs", ["idle","static","k64","k32","k16","k8","k4","k2","k1"])]:
    for n in names: traces.append((f"{src}_{n}", "benign", load(d/f"{n}_matrix.csv")))
pr = RES/"live-rekey-probe/runs"
probe = sorted(p.name[:-len("_summary.json")] for p in pr.glob("*_summary.json"))
for n in probe: traces.append((f"pf_{n}", "benign", load(pr/f"{n}_victim_fills.csv")))
for n in probe:
    s = json.loads((pr/f"{n}_summary.json").read_text())
    if s["idle"] or s["active_rounds"] == 0: continue
    traces.append((f"atk_{n}", "attack", np.full((s["active_rounds"], 256), 8, dtype=np.int64)))
for n in probe:
    s = json.loads((pr/f"{n}_summary.json").read_text())
    if s["idle"] or s["active_rounds"] == 0: continue
    traces.append((f"atkf_{n}", "attack-fills", load(pr/f"{n}_matrix.csv")))

# ---------- integer model of the hardware ----------
LBITS = 14; L = 1 << LBITS
AMP = 17
Q = 24
NMAX = 128
TW = {N: [(int(round((1 << AMP)*math.cos(2*math.pi*m/N))), int(round((1 << AMP)*math.sin(2*math.pi*m/N)))) for m in range(N)] for N in range(8, NMAX+1)}
RS = int(__import__('os').environ.get('RS', '8'))
LUT = [int(round((1 << AMP)*math.cos(2*math.pi*i/L))) for i in range(L)]   # 19-bit signed
def phase_idx(m, N):            # round(L*m/N) via reciprocal multiply, as the RTL does
    R = -((-(1 << 32)) // (2*N))   # ceil(2^32/(2N))
    return (((2*m*L + N) * R) >> 32) % L
def bank_round(v, d):           # Python round(v/d) with ties to even, integers
    q, r = divmod(v, d)
    if 2*r < d: return q
    if 2*r > d: return q+1
    return q if q % 2 == 0 else q+1
def hw_C(S):
    N = len(S)
    if N < 8: return 0
    s1 = sum(S); s2 = sum(x*x for x in S); a = sum(x if n % 2 == 0 else -x for n, x in enumerate(S))
    tot2 = N*s2 - s1*s1
    if tot2 == 0: return 0
    if N % 2 == 0: tot2 += a*a
    e = 0
    for h in (1, 2, 3):
        c = bank_round(N*h, PERIOD)
        for b in (c-1, c, c+1):
            if 1 <= b < N//2 + 1:
                re = im = 0; r = 0
                for x0 in S:
                    x = N*x0 - s1                       # mean removed, scaled by N (integer)
                    c_, s_ = TW[N][r]
                    re += x*c_; im += x*s_
                    r += b
                    if r >= N: r -= N
                re = (re + (1 << (RS-1))) >> RS; im = (im + (1 << (RS-1))) >> RS
                e += re*re + im*im                                          # scaled by N^2 * 2^(2*(AMP-RS))
    return min(1 << Q, (2*e << Q) // ((tot2*N*N) << (2*(AMP-RS))))          # C in Q24
def hw_H(D, N): return (sum(D) << (Q-6)) // N      # mean/8 over 8 dark sets, Q24
THR100 = math.ceil(thr*100*(1 << Q))

# ---------- golden per prefix ----------
rows = []; per_round = []
for ti, (name, cls, T0) in enumerate(traces):
    for steer in (0, 1):
        T = T0.copy()
        if steer and cls == "benign": T[:, DARK] = 0
        for A in (0, 1):
            mac = BEN_MAC if cls == "benign" else ATK_MAC
            meta = {"provenance": "gfx->compute-import", "pointer_chasing": True} if A else {}
            S = T.sum(1).tolist(); D = T[:, DARK].sum(1).tolist()
            first_py = first_hw = None; maxdiff = 0
            for k in range(1, T.shape[0]+1):
                P = T[:k]
                s = {"A": provenance_score(meta), "B": macro.score([float((P > 0).mean()), *mac]),
                     "C": rhythm_score(P), "honeypot": hp.score(P)}
                f = fuse(s)
                Bq = int(round(s["B"]*(1 << Q)))
                Cq = hw_C(S[:k]); Hq = hw_H(D[:k], k)
                sc = 15*(1 << Q)*A + 20*Bq + 35*Cq + 30*Hq
                al_py = f >= thr; al_hw = sc >= THR100
                maxdiff = max(maxdiff, abs(sc/100/(1 << Q) - f))
                if al_py and first_py is None: first_py = k
                if al_hw and first_hw is None: first_hw = k
                per_round.append((ti, steer, A, k, Bq, Cq, Hq, sc, int(al_hw), int(al_py), f))
            rows.append(dict(trace=ti, name=name, cls=cls, steer=steer, A=A, rounds=T.shape[0],
                             fuse_py=f, alarm_py=bool(al_py), alarm_hw=bool(al_hw),
                             first_py=first_py or T.shape[0], first_hw=first_hw or T.shape[0],
                             C_py=s["C"], C_hw=Cq/(1 << Q), H_py=s["honeypot"], H_hw=Hq/(1 << Q), maxdiff=maxdiff))
import pandas as pd
df = pd.DataFrame(rows); df.to_csv(OUT/"golden_traces.csv", index=False)
pr_df = pd.DataFrame(per_round, columns="trace steer A k Bq Cq Hq score100 alarm_hw alarm_py fuse_py".split())
pr_df.to_csv(OUT/"golden_rounds.csv", index=False)
print(len(traces), "traces,", len(pr_df), "prefix scores")
print("alarm disagreements hw vs PoC (prefix level):", int((pr_df.alarm_hw != pr_df.alarm_py).sum()))
print("final-alarm disagreements:", int((df.alarm_hw != df.alarm_py).sum()), " latency disagreements:", int((df.first_hw != df.first_py).sum()))
print("max |fuse_hw - fuse_py| =", df.maxdiff.max())
json.dump({"threshold": thr, "thr100": THR100, "dark": DARK, "period": PERIOD, "lbits": LBITS, "Q": Q, "amp": AMP, "rs": RS,
           "traces": [(n, c, int(T.shape[0])) for n, c, T in traces]}, open(OUT/"golden_meta.json", "w"), indent=1)
np.save(OUT/"traces.npy", np.array([T for _, _, T in traces], dtype=object), allow_pickle=True)
