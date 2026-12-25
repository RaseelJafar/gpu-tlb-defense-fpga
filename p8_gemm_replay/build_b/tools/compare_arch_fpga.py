"""Phase 8: ARCH (MGPUSim) vs FPGA, same metrics. Inputs: MGPUSim run dir (k*_matrix.csv,
k*_summary.json, k*_epochs.csv), golden/ (bit-exact board model = simulation = board), and the
board/sim RESULT log (run cycles). Writes compare/p8_arch_fpga.csv and prints the comparison numbers."""
import json, sys, os, csv
sys.path.insert(0, 'tools')
KS = [0, 1, 2, 4, 8, 16, 32, 64]
mg = sys.argv[1]; out = []
def mat(p): return [[int(x) for x in l.split(',')] for l in open(p) if l.strip()]
exp = json.load(open('rom/expected8.json'))
for kc, k in enumerate(KS):
    nm = 'static' if k == 0 else f'k{k}'
    sj = os.path.join(mg, f'{nm}_summary.json')
    m = json.load(open(sj)) if os.path.exists(sj) else {}
    f = exp[str(kc << 2)]
    gm = mat(f'golden/matrix_{kc << 2}.csv') if os.path.exists(f'golden/matrix_{kc << 2}.csv') else []
    out.append(dict(k=k, mgpusim_walks=m.get('victim_walks'), fpga_walks=f['walks'],
                    mgpusim_rekeys=m.get('rotations'), fpga_rekeys=f['rekeys'],
                    mgpusim_flushed=m.get('flushed_entries'), fpga_flushed=f['flushed'],
                    mgpusim_rounds=m.get('rounds'), fpga_rounds=f['rounds'],
                    mgpusim_nonzero_sets=m.get('nonzero_sets'),
                    fpga_nonzero_sets=sum(1 for s in range(256) if any(r[s] for r in gm)),
                    fpga_false_alarms=f['false_alarms']))
os.makedirs('compare', exist_ok=True)
w = csv.DictWriter(open('compare/p8_arch_fpga.csv', 'w'), fieldnames=list(out[0])); w.writeheader(); w.writerows(out)
for r in out: print(r)
