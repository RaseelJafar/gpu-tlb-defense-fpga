"""Phase 8 golden model: replay MGPUSim's L2-TLB event stream (liverekey -events) through the
bit-exact FPGA TLB model (tlbmodel.TLB) with the akita keyed index, and rebuild the per-round
per-set victim fill matrix.

Event record (20 B LE): cycle u64 | kind u8 ('H','F','R','K') | pid u8 | set u16 | value u64
  H lookup hit, F fill after walk, L lookup miss that issued a walk, M lookup merged in MSHR:
     value = full VA (64 KB page: region = VA>>20, sub = VA>>16 & 15)
  R: value = row number (1-based) closed, set = 1 if full round; K: value = new key epoch, set = flushed.
Only H, F, R, K change TLB state; L and M are kept for timing/analysis."""
import struct, sys, csv
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from tlbmodel import TLB

def load_events(path):
    b = open(path, 'rb').read()
    return [struct.unpack_from('<QBBHQ', b, i) for i in range(0, len(b) - len(b) % 20, 20)]

def load_keys(path):
    keys = []
    for r in csv.DictReader(open(path)):
        keys.append(([int(r['row%d' % i]) for i in range(8)], int(r['offset'])))
    return keys

def kset(region, key):
    rows, off = key; s = 0
    for r in range(8): s |= (bin(region & rows[r]).count('1') & 1) << r
    return s ^ off

def replay(events, keys, k=None, victim=1):
    """k=None: exact mode, re-key where the stream says (K markers) and check every event.
    k=int: closed-loop mode, ignore K markers and re-key the victim every k victim-active rounds
    (k=0: never). Returns dict with matrix rows, walks, flushed, mismatches."""
    t = TLB(); epoch = {}               # pid -> epoch (0 = published)
    rows = []; cur = [0]*256; walks = 0; hits = 0; flushed = 0; mism = 0; rot = 0
    have = False; active = 0; walks_row = 0; flushed_row = 0; rowinfo = []
    for cyc, kind, pid, st, val in events:
        kind = chr(kind)
        if kind in 'HF':
            region, sub = (val >> 20) & ((1 << 27) - 1), (val >> 16) & 15
            s = kset(region, keys[epoch.get(pid, 0)])
            res = t.access(s, pid, region, sub)   # same state change as akita's hit-visit or fill
            hit = res[0] == 1 and kind == 'H'       # an F is always a walk + fill (MSHR is per exact VA)
            if k is None and (s != st or (kind == 'H' and not hit)): mism += 1
            if hit: hits += 1
            else:
                walks += 1
                if pid == victim: cur[s] += 1; walks_row += 1
        elif kind == 'R':
            if walks_row: have = True
            full = st == 1
            rows.append(cur); rowinfo.append((epoch.get(victim, 0), flushed_row, walks_row))
            if k is not None and k > 0 and have and full:
                active += 1
                if active % k == 0:
                    epoch[victim] = epoch.get(victim, 0) + 1
                    n = t.flush(victim); flushed += n; rot += 1
                    rowinfo[-1] = (rowinfo[-1][0], n, walks_row)
            cur = [0]*256; walks_row = 0; flushed_row = 0
        elif kind == 'K' and k is None:
            epoch[pid] = val
            n = t.flush(pid); flushed += n; rot += 1
            if n != st: mism += 1
            rowinfo[-1] = (rowinfo[-1][0], n, rowinfo[-1][2])
    if any(cur): rows.append(cur); rowinfo.append((epoch.get(victim, 0), 0, walks_row))
    return dict(rows=rows, info=rowinfo, walks=walks, hits=hits, flushed=flushed, mism=mism, rot=rot)

def load_matrix(path):
    return [[int(x) for x in l.split(',')] for l in open(path) if l.strip()]

if __name__ == '__main__':
    ev, keys, mat = sys.argv[1], sys.argv[2], sys.argv[3]
    E = load_events(ev); K = load_keys(keys); M = load_matrix(mat)
    from collections import Counter
    print('events', len(E), Counter(chr(e[1]) for e in E), 'pids', Counter(e[2] for e in E))
    r = replay(E, K)
    n = min(len(M), len(r['rows']))
    rowdiff = sum(1 for i in range(n) if M[i] != r['rows'][i])
    print('exact replay: mism=%d walks=%d hits=%d flushed=%d rot=%d rows model=%d csv=%d rowdiff=%d total_csv=%d'
          % (r['mism'], r['walks'], r['hits'], r['flushed'], r['rot'], len(r['rows']), len(M), rowdiff, sum(map(sum, M))))
