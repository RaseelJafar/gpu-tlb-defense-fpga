"""Phase 6: repack the Phase 2 and Phase 4b test vectors into narrower ROM words.
Same values, same order; every word is unpacked again and compared with the original.
  python tools/pack_p6_4b.py <p2 index_vectors.hex> <p4b rekey_trace.hex> vectors/"""
import sys
from pathlib import Path
p2, p4b, O = sys.argv[1], sys.argv[2], Path(sys.argv[3])
# ---- Phase 4b: 64-bit {pid 2, outcome 6x4, 0 x7, VA[46:16] 31} -> 50-bit {tenant 1, code 6x3, VA 31}
ENC = {0b0000: 0, 0b1000: 1, 0b0100: 2, 0b0010: 3, 0b0011: 4}; DEC = {v: k for k, v in ENC.items()}
orig = [int(l, 16) for l in open(p4b)]; out = []
for x in orig:
    pid, e, va = (x >> 62) & 3, (x >> 38) & 0xFFFFFF, x & 0x7FFFFFFF
    assert pid in (1, 2) and (x >> 31) & 0x7F == 0
    codes = 0
    for m in range(6): codes = (codes << 3) | ENC[(e >> (20 - 4*m)) & 0xF]
    w = ((pid == 2) << 49) | (codes << 31) | va
    # round trip
    e2 = 0
    for m in range(6): e2 = (e2 << 4) | DEC[(w >> (46 - 3*m)) & 7]
    assert ((2 if w >> 49 else 1) << 62 | e2 << 38 | (w & 0x7FFFFFFF)) == x
    out.append(w)
open(O/"rekey_trace50.hex", "w").write("\n".join(f"{v:013x}" for v in out) + "\n")
# ---- Phase 2: 48-bit {key 8, 0 x5, VA 27, expected 8} -> 39-bit {key 4, VA 27, expected 8}
v = [int(l, 16) for l in open(p2)]; out2 = []
for x in v:
    assert (x >> 44) == 0 and (x >> 35) & 0x1F == 0
    w = (((x >> 40) & 0xF) << 35) | (x & ((1 << 35) - 1))
    assert ((w >> 35) << 40 | (w & ((1 << 35) - 1))) == x
    out2.append(w)
open(O/"index_vectors39.hex", "w").write("\n".join(f"{w:010x}" for w in out2) + "\n")
print("4b words", len(out), "p2 words", len(out2), "round trip OK")
