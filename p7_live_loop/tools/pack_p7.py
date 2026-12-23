"""Phase 7 golden data: every switch setting (64 configurations x 96 rounds) from the bit-exact
loop model. cfg = SW9..SW4:
  SW6:4 (bits 2:0) re-key period k: 0 off, 1 k1, 2 k2, 3 k4, 4 k8, 5 k16, 6 k32, 7 k64 (fixed timer)
  SW8:7 (bits 4:3) scenario: 0 benign, 1 attack from round 1, 2 from round 41, 3 from round 81
  SW9   (bit 5)    honeypot window: 0 mean of all rounds (PoC), 1 current round only
Layer C always uses the 60-round warm-up (the rule chosen after Phase 5).
The detector only reports; the re-key is the fixed timer. Writes rom/gold7.hex, rom/tw7.hex, rom/expected.json."""
import json, sys
sys.path.insert(0, 'tools')
from loopmodel import *
from hwmodel import TW, NMIN
KS = [0, 1, 2, 4, 8, 16, 32, 64]
STARTS = [0, 1, 41, 81]
NR = 96
gold = []; exp = {}
for cfg in range(64):
    k = KS[cfg & 7]; sc = (cfg >> 3) & 3; det = cfg >> 5
    rule, hw = "warm", ("last" if det else "cum")
    tot, recs = run("fixed", k, "benign" if sc == 0 else "attack", STARTS[sc], "steered", rule, hw)
    assert len(recs) == NR
    for r in recs: gold.append((r["misses"] << 32) | (r["alarm"] << 31) | r["score"])
    tot.update(cfg=cfg, k=k, scenario=sc, start=STARTS[sc], detector="H current round" if det else "H mean")
    exp[cfg] = tot
    print(cfg, {x: tot[x] for x in ["k", "start", "detector", "first_alarm", "alarms", "false_alarms", "rekeys", "flushed", "misses", "vmiss", "hits"]})
open("rom/gold7.hex", "w").write("\n".join(f"{g:011x}" for g in gold) + "\n")
tw = []
for N in range(NMIN, NR + 1): tw.extend(((c & 0x7FFFF) << 19) | (s & 0x7FFFF) for c, s in TW[N])
open("rom/tw7.hex", "w").write("\n".join(f"{v:010x}" for v in tw) + "\n")
json.dump(exp, open("rom/expected.json", "w"), indent=1)
print("gold", len(gold), "tw", len(tw))
