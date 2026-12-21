"""Compare logs/board_results_p6.txt (read over JTAG) with the golden values.
  python tools/parse_board_p6.py logs/board_results_p6.txt"""
import json, sys, csv
res = [l.split() for l in open(sys.argv[1]) if l.strip() and not l.startswith('#')]
bad = 0
def show(ok, txt):
    global bad
    bad += (not ok); print(("  ok   " if ok else "  FAIL ") + txt)
# ---------------- test 2 ----------------
print("TEST 2 (keyed index)")
for unit, lab, src, h in [r for r in res if r[0] == 'P2']:
    v = int(h, 16); f = lambda lo, w: (v >> lo) & ((1 << w) - 1)
    err, chk, sig, cyc, fb, done, ps, fl = f(0, 16), f(16, 16), f(32, 16), f(48, 32), f(80, 8), f(96, 1), f(97, 1), f(98, 1)
    exp = (0x0992, 0xF438) if lab == 'fault' else (0, 0x4F6B)
    ok = done and chk == 9496 and cyc == 9501 and (err, sig) == exp and ps == (lab != 'fault')
    show(ok, f"{lab:13s} errors={err} checked={chk} cycles={cyc} sig={sig:04X} first_bad={fb:02X} pass={ps} fail={fl}")
# ---------------- test 4b ----------------
print("TEST 4b (TLB + re-key + flush + page walks)")
tot = {int(r['k']): r for r in csv.DictReader(open('vectors/rekey_totals.csv'))}
kmap = {'off': 0, 'k16': 16, 'k8': 8, 'k4': 4, 'k2': 2, 'k1': 1, 'off_again': 0}
names = ["mism", "hits", "misses", "missv", "walks", "werr", "wavg", "wmin", "wmax", "cycles", "wcyc", "flcyc", "rekeys", "flsum", "xevs", "initcyc"]
for unit, lab, src, h in [r for r in res if r[0] == 'P4B']:
    v = int(h, 16); c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(names)}
    done, ps, fl = (v >> 392) & 1, (v >> 393) & 1, (v >> 394) & 1
    txt = (f"{lab:13s} mism={c['mism']} hits={c['hits']} misses={c['misses']} victim={c['missv']} walks={c['walks']} "
           f"werr={c['werr']} walk avg/min/max={c['wavg']}/{c['wmin']}/{c['wmax']} run={c['cycles']} rekeys={c['rekeys']} "
           f"flushed={c['flsum']} cross={c['xevs']} ptinit={c['initcyc']} pass={ps}")
    if lab in kmap:
        t = tot[kmap[lab]]
        ok = done and ps and c['mism'] == 0 and c['werr'] == 0 and c['hits'] == int(t['hits']) and c['misses'] == int(t['misses']) \
             and c['missv'] == int(t['victim_misses']) and c['walks'] == int(t['misses']) and c['flsum'] == int(t['flushed']) \
             and c['rekeys'] == int(t['rekeys']) and c['xevs'] == int(t['evict_cross'])
    elif lab == 'k16_noflush': ok = done and fl and c['mism'] == 289
    elif lab == 'badleaf':     ok = done and fl and c['werr'] == 9776 and c['mism'] == 0
    show(ok, txt)
# ---------------- test 5 ----------------
print("TEST 5 (detector, trimmed set)")
exp = json.load(open('rom/expected.json'))
key = {"normal": "normal", "nomean": "nomean", "hpoff": "hpoff", "hpoff+nomean": "hpoff+nomean", "period19": "period19",
       "period19+nomean": "period19+nomean", "period19+hpoff": "period19+hpoff", "all3": "period19+hpoff+nomean", "normal_again": "normal"}
key.update({"warm+" + k: "warm+" + v for k, v in list(key.items()) if k != "normal_again"})
n5 = ["pref", "smis", "amis", "runs", "benf", "atkf", "afif", "benany", "ben60", "atklat", "afilat", "bins", "dmax", "davg"]
emap = dict(pref="prefixes", smis="score_mism", amis="alarm_mism", runs="runs", benf="ben_final", atkf="atk_final", afif="atkf_final",
            benany="ben_any", ben60="ben_any60", atklat="atk_lat_sum", afilat="atkf_lat_sum", bins="bins")
recs = {}
for unit, lab, src, h in [r for r in res if r[0] == 'P5']:
    v = int(h, 16)
    if lab.startswith('run'):
        rr = (v >> 400) & ((1 << 53) - 1)
        recs[int(lab[3:])] = dict(first=rr & 127, first60=(rr >> 7) & 127, final_alarm=(rr >> 14) & 1, final_score=(rr >> 15) & 0x7FFFFFFF, rounds=rr >> 46)
        continue
    c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(n5)}
    sig = (v >> 368) & 0xFFFFFFFF; cyc = (v >> 336) & 0xFFFFFFFF; st = v >> 453
    e = exp[key[lab]]
    diffs = {k: (c[k], e[emap[k]]) for k in emap if c[k] != (e[emap[k]] & 0xFFFFFF)}
    if sig != e["sig"]: diffs["sig"] = (hex(sig), hex(e["sig"]))
    ps = (st >> 1) & 1; warm = (st >> 16) & 1
    want_pass = int(lab in ("normal", "normal_again", "warm+normal"))
    show(not diffs and ps == want_pass, f"{lab:22s} warm={warm} smis={c['smis']} amis={c['amis']} benf={c['benf']} atk={c['atkf']} fill={c['afif']} "
         f"benany={c['benany']} sig={sig:08X} cycles={cyc} pass={ps} diffs={diffs}")
er = list(csv.DictReader(open('rom/expected_runs.csv')))
nd = sum(int(r[k]) != recs[int(r['run'])][k] for r in er for k in ['first', 'first60', 'final_alarm', 'final_score', 'rounds'] if int(r['run']) in recs)
show(len(recs) == len(er) and nd == 0, f"run records read {len(recs)} / {len(er)}, field differences {nd}")
print("ALL MATCH" if bad == 0 else f"{bad} CHECK(S) FAILED")
