"""Bit-exact Python model of the Phase 4/4b TLB datapath (keyed_index.v + tlb_region.v + the
re-key/flush control of top_p4b.v). Checked against akita: tools/check_tlbmodel.py."""
W = 27
DARK = [26, 43, 66, 95, 234, 243, 244, 247]
def load_keys(path):
    keys = []
    for l in open(path):
        x = int(l, 16)
        rows = [(x >> (r*W)) & ((1 << W)-1) for r in range(8)]
        keys.append((rows, (x >> (8*W)) & 0xFF))
    return keys
def keyed_set(va_hi, key):
    rows, off = key; s = 0
    for r in range(8): s |= (bin(va_hi & rows[r]).count("1") & 1) << r
    return s ^ off
def load_trace(path):
    """rekey_trace50.hex -> list of (pid, region, sub, codes[6])"""
    out = []
    for l in open(path):
        w = int(l, 16)
        out.append((2 if w >> 49 else 1, (w >> 4) & ((1 << W)-1), w & 0xF, [(w >> (46-3*m)) & 7 for m in range(6)]))
    return out
CODE = {(1,0,0,0): 1, (0,1,0,0): 2, (0,0,1,0): 3, (0,0,1,1): 4, (0,0,0,0): 0}
class TLB:
    def __init__(self):
        self.clear()
    def clear(self):
        self.ways = [[None]*8 for _ in range(256)]      # (pid, region, submask) or None
        self.order = [list(range(8)) for _ in range(256)]
    def access(self, s, pid, region, sub):
        ways, order = self.ways[s], self.order[s]
        match = [i for i in range(8) if ways[i] and ways[i][0] == pid and ways[i][1] == region]
        if match:
            mw = match[0]
            if ways[mw][2] >> sub & 1: res = (1, 0, 0, 0)
            else: ways[mw] = (pid, region, ways[mw][2] | (1 << sub)); res = (0, 1, 0, 0)
            touched = mw
        else:
            v = order[0]; old = ways[v]
            ev = old is not None; cr = ev and old[0] != pid
            ways[v] = (pid, region, 1 << sub); res = (0, 0, int(ev), int(cr)); touched = v
        order.remove(touched); order.append(touched)
        return res
    def flush(self, pid):
        n = 0
        for s in range(256):
            ways, order = self.ways[s], self.order[s]
            F = [ways[j] is not None and ways[j][0] == pid for j in range(8)]
            n += sum(F)
            new = [j for j in range(7, -1, -1) if F[j]] + [o for o in order if not F[o]]
            for j in range(8):
                if F[j]: ways[j] = None
            self.order[s] = new
        return n
