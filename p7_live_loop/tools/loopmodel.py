"""Phase 7 live loop: bit-exact model of TLB -> per-round fill counts -> detector -> re-key + flush.
Used for the expected results and the golden data of the RTL."""
import sys
sys.path.insert(0, 'tools')
from tlbmodel import *
from hwmodel import C_q, score, Q
THR = 655317811                # 100 * 0.3905998530036334 * 2^24 (same as Phase 5)
BQ_BENIGN = 8894903            # B = 0.530 in Q24: benign telemetry value of Board 3 (host input, kept fixed)
W60 = 60
KEYS = load_keys('vectors/epoch_keys.hex'); TR = load_trace('vectors/rekey_trace50.hex')
ROUND = 1024
def key_for(epoch):            # 32 akita epoch keys; after epoch 31 they are reused cyclically (1..31)
    return KEYS[epoch] if epoch < 32 else KEYS[1 + (epoch - 1) % 31]
def run(policy="alarm", k=0, scenario="benign", atk_start=1, view="steered", rule="poc", hwin="cum", passes=3):
    """policy: 'alarm' (re-key on alarm) or 'fixed' (every k rounds, k=0 off).
    scenario: 'benign' or 'attack' (attacker footprint T=8 in every set from round atk_start on)."""
    t = TLB(); epoch = 0; nr = passes * len(TR) // ROUND
    S, D = [], []; recs = []; pending = False
    tot = dict(sig=0, false_alarms=0, hits=0, misses=0, vmiss=0, rekeys=0, flushed=0, alarms=0, false_rekeys=0)
    first_alarm = 0
    for r in range(nr):
        # ---- round boundary: re-key + flush (PID 1) ----
        due = (policy == "fixed" and k and r and r % k == 0) or (policy == "alarm" and pending)
        if due:
            epoch += 1; tot["rekeys"] += 1; tot["flushed"] += t.flush(1)
            if scenario == "benign" or r + 1 <= atk_start: tot["false_rekeys"] += 1
        pending = False
        fills = [0] * 256; rmiss = 0
        for a in range(ROUND):
            pid, region, sub, _ = TR[(r * ROUND + a) % len(TR)]
            s = keyed_set(region, key_for(epoch) if pid == 1 else KEYS[0])
            res = t.access(s, pid, region, sub)
            tot["hits"] += res[0]
            if not res[0]:
                tot["misses"] += 1; tot["vmiss"] += pid == 1; rmiss += 1
                fills[s] += 1
        # ---- what the detector sees this round ----
        row = [min(f, 8) for f in fills]
        if view == "steered":
            row = [0 if s in DARK else v for s, v in enumerate(row)]
        atk = scenario == "attack" and r + 1 >= atk_start
        if atk: row = [8] * 256                          # attacker primes every set (T = 8), as Phase 5
        Sk = sum(row); Dk = sum(row[s] for s in DARK)
        S.append(Sk); D.append(Dk); N = len(S)
        Cq, nb = C_q(S, 20, False)
        Hq = (sum(D) << (Q - 6)) // N if hwin == "cum" else (Dk << (Q - 6))
        sc = score(0, BQ_BENIGN, Cq, Hq)
        sc60 = sc - (35 * Cq if N < W60 else 0)
        al = (sc60 if rule == "warm" else sc) >= THR
        tot["alarms"] += al
        tot["false_alarms"] += al and not atk
        if al and not first_alarm: first_alarm = N
        if policy == "alarm" and al: pending = True
        tot["sig"] = (((tot["sig"] << 1) | (tot["sig"] >> 31)) & 0xFFFFFFFF) ^ sc
        recs.append(dict(round=N, misses=rmiss, S=Sk, D=Dk, Cq=Cq, Hq=Hq, score=sc, alarm=int(al), epoch=epoch, atk=int(atk)))
    tot["first_alarm"] = first_alarm; tot["rounds"] = nr
    return tot, recs
if __name__ == "__main__":
    for view in ("steered", "raw"):
        for rule in ("poc", "warm"):
            for hw in ("cum", "last"):
                for sc, st in (("benign", 0), ("attack", 1), ("attack", 41)):
                    tot, recs = run("alarm", 0, sc, st, view, rule, hw)
                    print(f"{view:7s} {rule:4s} H={hw:4s} {sc:6s}@{st:2d}: first alarm {tot['first_alarm']:2d}  alarms {tot['alarms']:2d}  re-keys {tot['rekeys']:2d} (false {tot['false_rekeys']:2d})  misses {tot['misses']}  victim {tot['vmiss']}")
    for k in (0, 16, 1):
        tot, _ = run("fixed", k, "benign")
        print(f"fixed k={k:2d} benign: re-keys {tot['rekeys']} misses {tot['misses']} victim {tot['vmiss']}")
