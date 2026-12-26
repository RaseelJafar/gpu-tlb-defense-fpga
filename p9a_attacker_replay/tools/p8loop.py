"""Phase 8 bit-exact loop model = what the RTL (rtl/top_p8.v) computes, event by event.
Stream words come from tools/pack_p8.py (A = static what-if stream, B = exact re-keyed stream).
Per event:  H -> keyed set, TLB lookup; miss -> page walk + fill (counted)
            F -> keyed set, page walk + fill (always: akita's MSHR is per exact VA)
            R -> end of round: detector scores the round; A-mode: re-key every k active full rounds
            K -> B-mode: re-key to the recorded epoch + FlushPID(victim), flushed must match
The detector is the Phase 7 live detector (C and H, 60-round warm-up, steered view)."""
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from tlbmodel import TLB, DARK
from p8model import kset
from hwmodel import C_q, score, Q
THR = 655317811; BQ = 8894903; W60 = 60; M27 = (1 << 27) - 1
KS = [0, 1, 2, 4, 8, 16, 32, 64]
def run(S, K, mode_exact, k=0, atk_start=0, hwin=1, victim=1):
    t = TLB(); epoch = 0; have = False; active = 0
    fills = [0]*256; walks_row = 0; rnum = 0; fl_row = 0
    rows, recs = [], []
    tot = dict(walks=0, hits=0, flushed=0, rekeys=0, alarms=0, false_alarms=0, first_alarm=0,
               sig=0, mism=0, rounds=0)
    Sh, Dh = [], []
    for kind, gap, pid, region, sub, eset, val in S:
        if kind in 'HF':
            st = kset(region, K[epoch if pid == victim else 0])
            if mode_exact and st != eset: tot['mism'] += 1
            res = t.access(st, pid, region, sub)
            if kind == 'H' and res[0] == 1: tot['hits'] += 1
            else:
                if kind == 'H' and mode_exact: tot['mism'] += 1
                tot['walks'] += 1
                if pid == victim: fills[st] += 1; walks_row += 1; have = True
        elif kind == 'R':
            rnum += 1
            atk = atk_start and rnum >= atk_start
            row = [min(f, 8) for f in fills]
            row = [0 if s in DARK else v for s, v in enumerate(row)]          # steered view
            if atk: row = [8]*256
            Sk = sum(row); Dk = sum(row[s] for s in DARK)
            Sh.append(Sk); Dh.append(Dk); N = len(Sh)
            Cq, nb = C_q(Sh, 20, False)
            Hq = (Dk << (Q - 6)) if hwin else (sum(Dh) << (Q - 6)) // N
            sc = score(0, BQ, Cq, Hq)
            sc60 = sc - (35*Cq if N < W60 else 0)
            al = sc60 >= THR
            tot['alarms'] += al; tot['false_alarms'] += al and not atk
            if al and not tot['first_alarm']: tot['first_alarm'] = N
            tot['sig'] = (((tot['sig'] << 1) | (tot['sig'] >> 31)) & 0xFFFFFFFF) ^ sc
            fl = 0
            if not mode_exact and val == 1 and have:                        # full round, victim known
                active += 1
                if k and active % k == 0:
                    epoch += 1; fl = t.flush(victim); tot['flushed'] += fl; tot['rekeys'] += 1
            rows.append([min(f, 1023) for f in fills])
            recs.append(dict(round=N, walks=walks_row, flushed=fl, score=sc, alarm=int(al), epoch=epoch, S=Sk, D=Dk, Cq=Cq, Hq=Hq))
            fills = [0]*256; walks_row = 0
        elif kind == 'K':
            epoch = val & 0x7F
            fl = t.flush(victim); tot['flushed'] += fl; tot['rekeys'] += 1
            if fl != (val >> 7): tot['mism'] += 1
            recs[-1]['flushed'] = fl; recs[-1]['epoch'] = epoch
    tot['rounds'] = rnum
    return tot, recs, rows
