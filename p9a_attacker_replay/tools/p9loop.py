"""Phase 9 bit-exact loop model = what rtl/top_p9.v computes.
Victim events (H/F/R/K) replayed through the keyed TLB as in Phase 8, plus the attacker tenant (pid 2 on the
board, 9000 in MGPUSim): prime all 256 sets x 8 ways before the first event and after every round (after
any re-key), probe all of them (read-only) at every round end -> probe contention matrix (as in MGPUSim).
Detector: SW8 = 0 watches the victim's fills (benign), SW8 = 1 watches the attacker tenant's accesses
(its probe touches all 8 ways of every set every round)."""
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from tlbmodel import TLB, DARK
from p8model import kset
from p9model import eviction_sets, prime, probe
from hwmodel import C_q, score, Q
THR = 655317811; BQ = 8894903; W60 = 60; M27 = (1 << 27) - 1
KS = [0, 1, 2, 4, 8, 16, 32, 64]
def run(S, K, timer_k=None, view_att=False, victim=1):
    """S: tuples (kind, gap, pid, region, sub, eset, val). timer_k=None: re-key at recorded K events
    (flush count checked); timer_k=k: board re-keys every k active rounds (0 = never), K events ignored."""
    t = TLB(); es = eviction_sets(K[0])
    epoch = 0; have = False; active = 0; pend = True
    fills = [0]*256; walks_row = 0
    rows, prows, recs = [], [], []
    tot = dict(walks=0, hits=0, flushed=0, rekeys=0, alarms=0, false_alarms=0, first_alarm=0, sig=0, mism=0,
               rounds=0, probe=0, cross=0)
    Sh, Dh = [], []
    for kind, gap, pid, region, sub, eset, val in S:
        if kind in 'HFR' and pend:
            prime(t, es); pend = False
        if kind in 'HF':
            st = kset(region, K[epoch if pid == victim else 0])
            if timer_k is None and st != eset: tot['mism'] += 1
            res = t.access(st, pid, region, sub)
            if kind == 'H' and res[0] == 1: tot['hits'] += 1
            else:
                if kind == 'H': tot['mism'] += 1
                tot['walks'] += 1
                if res[3]: tot['cross'] += 1
                if pid == victim: fills[st] += 1; walks_row += 1; have = True
        elif kind == 'R':
            pr = probe(t, es); prows.append(pr); tot['probe'] += sum(pr)
            N = len(Sh) + 1
            row = [8]*256 if view_att else [min(f, 8) for f in fills]
            if not view_att: row = [0 if s in DARK else v for s, v in enumerate(row)]
            Sk = sum(row); Dk = sum(row[s] for s in DARK)
            Sh.append(Sk); Dh.append(Dk)
            Cq, nb = C_q(Sh, 20, False)
            Hq = Dk << (Q - 6)
            sc = score(0, BQ, Cq, Hq)
            al = (sc - (35*Cq if N < W60 else 0)) >= THR
            tot['alarms'] += al; tot['false_alarms'] += al and not view_att
            if al and not tot['first_alarm']: tot['first_alarm'] = N
            tot['sig'] = (((tot['sig'] << 1) | (tot['sig'] >> 31)) & 0xFFFFFFFF) ^ sc
            fl = 0
            if timer_k is not None and val == 1 and have and walks_row > 0:
                active += 1
                if timer_k and active % timer_k == 0:
                    epoch += 1; fl = t.flush(victim); tot['flushed'] += fl; tot['rekeys'] += 1
            rows.append([min(f, 1023) for f in fills])
            recs.append(dict(round=N, walks=walks_row, flushed=fl, score=sc, alarm=int(al), epoch=epoch, probe=sum(pr)))
            fills = [0]*256; walks_row = 0; pend = True
        elif kind == 'K' and timer_k is None:
            epoch = val & 0x7F
            fl = t.flush(victim); tot['flushed'] += fl; tot['rekeys'] += 1
            if fl != (val >> 7): tot['mism'] += 1
            recs[-1]['flushed'] = fl; recs[-1]['epoch'] = epoch
    tot['rounds'] = len(rows)
    return tot, recs, rows, prows
