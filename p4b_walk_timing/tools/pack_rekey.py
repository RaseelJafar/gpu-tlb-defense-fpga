"""Pack the Phase 4 golden data for the FPGA ROMs.

rekey_trace.hex : one 64-bit word per access
  [63:62] pid
  [61:38] six modes x 4 bits {hit, subfill, evict_valid, evict_cross}; mode m at [61-4m:58-4m]
          modes: 0 = rotation off, 1 = k1, 2 = k2, 3 = k4, 4 = k8, 5 = k16
  [37:31] 0
  [30:0]  VA[46:16]
epoch_keys.hex  : one 224-bit word per epoch {offset, row7..row0}; epoch 0 = published map
"""
import csv, sys
from pathlib import Path
d = Path(sys.argv[1] if len(sys.argv) > 1 else "vectors")
W = 27
ks = [0, 1, 2, 4, 8, 16]
words = []
for r in csv.DictReader(open(d / "rekey_trace.csv")):
    va = int(r["va"], 16)
    w = int(r["pid"]) << 62
    for m, k in enumerate(ks):
        nib = (int(r[f"k{k}_hit"]) << 3) | (int(r[f"k{k}_sub"]) << 2) | (int(r[f"k{k}_ev"]) << 1) | int(r[f"k{k}_cross"])
        w |= nib << (58 - 4 * m)
    w |= (va >> 16) & ((1 << 31) - 1)
    words.append(w)
(d / "rekey_trace.hex").write_text("".join(f"{w:016x}\n" for w in words))
keys = []
for r in csv.DictReader(open(d / "epoch_keys.csv")):
    w = int(r["offset"], 16)
    for i in range(7, -1, -1):
        w = (w << W) | int(r[f"row{i}"], 16)
    keys.append(w)
(d / "epoch_keys.hex").write_text("".join(f"{w:056x}\n" for w in keys))
print(len(words), "accesses,", len(keys), "epoch keys")
