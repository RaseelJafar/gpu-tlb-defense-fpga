"""Pack akita's golden TLB trace into a $readmemh file for the FPGA ROM.

trace.hex: one 48-bit word per access
  [47:46] pid
  [45:42] published-map outcome {hit, subfill, evict_valid, evict_cross_pid}
  [41:38] keyed-map outcome     {hit, subfill, evict_valid, evict_cross_pid}
  [37:31] 0
  [30:0]  VA[46:16]  (27-bit region number + 4-bit 64 KB sub-entry)
"""
import csv, sys
from pathlib import Path
d = Path(sys.argv[1] if len(sys.argv) > 1 else "vectors")
words = []
for r in csv.DictReader(open(d / "trace.csv")):
    va = int(r["va"], 16)
    assert va < (1 << 47) and va & 0xFFFF == 0
    p = [int(r[k]) for k in ("pub_hit", "pub_subfill", "pub_evict", "pub_cross")]
    k = [int(r[k]) for k in ("key_hit", "key_subfill", "key_evict", "key_cross")]
    w = (int(r["pid"]) << 46)
    w |= (p[0] << 45) | (p[1] << 44) | (p[2] << 43) | (p[3] << 42)
    w |= (k[0] << 41) | (k[1] << 40) | (k[2] << 39) | (k[3] << 38)
    w |= (va >> 16) & ((1 << 31) - 1)
    words.append(w)
(d / "trace.hex").write_text("".join(f"{w:012x}\n" for w in words))
print(len(words), "accesses ->", d / "trace.hex")
