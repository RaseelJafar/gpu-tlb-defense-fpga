"""Pack akita's golden CSVs into $readmemh .hex files (Icarus) and .mif files (Quartus ROMs).

keys.hex           : one 224-bit word per key  = {offset[7:0], row7[26:0], ..., row0[26:0]}
index_vectors.hex  : one 48-bit word per vector = {key_id[7:0], 5'b0, VA[46:20], expected_set[7:0]}
"""
import csv, sys
from pathlib import Path

W = 27
vdir = Path(sys.argv[1] if len(sys.argv) > 1 else "vectors")

def mif(path, width, words):
    with open(path, "w") as f:
        f.write(f"WIDTH={width};\nDEPTH={len(words)};\nADDRESS_RADIX=UNS;\nDATA_RADIX=HEX;\nCONTENT BEGIN\n")
        for i, w in enumerate(words):
            f.write(f"  {i} : {w:0{(width + 3) // 4}X};\n")
        f.write("END;\n")

keys = []
for r in csv.DictReader(open(vdir / "keys.csv")):
    word = int(r["offset"], 16)
    for i in range(7, -1, -1):
        row = int(r[f"row{i}"], 16)
        assert row < (1 << W)
        word = (word << W) | row
    keys.append(word)
vecs = []
for r in csv.DictReader(open(vdir / "index_vectors.csv")):
    va_hi = (int(r["va"], 16) >> 20) & ((1 << W) - 1)
    vecs.append((int(r["key_id"]) << 40) | (va_hi << 8) | int(r["expected_set"]))

(vdir / "keys.hex").write_text("".join(f"{w:056x}\n" for w in keys))
(vdir / "index_vectors.hex").write_text("".join(f"{w:012x}\n" for w in vecs))
mif(vdir / "keys.mif", 224, keys)
mif(vdir / "index_vectors.mif", 48, vecs)
print(f"{len(keys)} keys, {len(vecs)} vectors written to {vdir}")
