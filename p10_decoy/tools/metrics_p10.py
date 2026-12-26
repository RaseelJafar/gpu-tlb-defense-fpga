"""Score probe matrices (from the board or golden/) with the PoC's own attacker and audit models,
following demo_phase5.py: attacker = FingerprintClassifier trained on the PoC's clean training set;
accuracy + redirect-to-decoy on the deceived fingerprints (cfg 1-4); audit AUC = discriminability()
of the genuine decoy-site fingerprints (cfg 0 rows 0-19) vs the audit draw (cfg 5-8).
usage: python3 metrics_p10.py <PoC dir> <dir with probe_<cfg>.csv or board_probe_<cfg>.csv> [prefix]"""
import sys, os, numpy as np
POC, D = sys.argv[1], sys.argv[2]; pre = sys.argv[3] if len(sys.argv) > 3 else 'probe_'
sys.path.insert(0, POC)
import config
from deceive.websites import WebsiteSet
from deceive.classifier import FingerprintClassifier
from deceive.deception import discriminability
def load(c): return np.array([[int(x) for x in l.split(',')] for l in open(os.path.join(D, f'{pre}{c}.csv')) if l.strip()])
ws = WebsiteSet(); Xtr, ytr, Xte, yte = ws.dataset()
clf = FingerprintClassifier().fit(Xtr, ytr)
X0 = load(0); yv = yte[yte != 0]
print(f'clean (cfg 0): attacker accuracy {clf.accuracy(X0, yte):.3f}   (PoC 0.928, chance {1/config.FP_SITES_SIM:.2f})')
gd = X0[:20]
for i, st in enumerate(config.DECEPTION_STRENGTHS):
    Xd = load(1 + i); pr = clf.predict(Xd)
    auc = discriminability(gd, load(5 + i))
    print(f'strength {st:>4}: attacker accuracy {(pr == yv).mean():.3f}   redirected to decoy {(pr == 0).mean():.3f}   audit AUC {auc:.3f}')
