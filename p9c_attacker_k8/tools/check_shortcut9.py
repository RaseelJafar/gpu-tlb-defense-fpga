"""Checks the Phase 9a shortcut: one victim stream (Phase 8's k1 recording) with the board's own re-key timer gives
MGPUSim's probe and fill matrices for static, k64, k32 and k1.
usage: python3 tools/check_shortcut9.py <epoch_keys.csv> <k1.ev> <MGPUSim live-rekey-probe runs folder>
(epoch_keys.csv is p8_gemm_replay/vectors/epoch_keys.csv; the .ev recording and the runs folder come from MGPUSim.)"""
import sys, json; sys.path.insert(0, 'tools')
from p8model import load_events, load_keys
from streams9 import stream9
import pack_p8
from p9loop import run
K = load_keys(sys.argv[1])
E = load_events(sys.argv[2])
G = sys.argv[3]
def mat(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
# union stream: keep an H if it changes state under any of the 4 schedules
keep = set()
for k in [0, 64, 32, 1]:
    S = stream9(E, K, (lambda a, k=k: (a // k) if k and a % k == 0 else None))
    keep |= {e[0] for e in S if chr(e[1]) == 'H'}
U = [e for e in E if chr(e[1]) in 'FR' or (chr(e[1]) == 'H' and e[0] in keep)]
w, tup = pack_p8.words(U)
print('union stream events', len(U), 'H kept', sum(1 for e in U if chr(e[1]) == 'H'))
for name, k in [('static', 0), ('k64', 64), ('k32', 32), ('k1', 1)]:
    tot, recs, rows, prows = run(tup, K, timer_k=k)
    sj = json.load(open(f'{G}/{name}_r01_summary.json'))
    print(name, 'probe==', prows == mat(f'{G}/{name}_r01_matrix.csv'), 'fills==', rows == mat(f'{G}/{name}_r01_victim_fills.csv'),
          {x: tot[x] for x in ['rounds', 'walks', 'probe', 'cross', 'flushed', 'rekeys', 'mism', 'alarms']},
          '| MGPUSim', sj['rounds'], sj['victim_walks'], sj['probe_contention_total'], sj['L2_crossPID'], sj['flushed_entries'], sj['rotations'])
    tot2, *_ = run(tup, K, timer_k=k, view_att=True); print('   attacker view: alarms', tot2['alarms'], 'first', tot2['first_alarm'])
