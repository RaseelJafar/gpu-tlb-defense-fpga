package tlb

// Phase 4 (FPGA): golden trace for live re-key + flush.
//
// Same 32,768-access benign trace as Phase 3 (same generators, same seed).
// PID 1 is the protected tenant ("victim"), PID 2 stays on the published map.
// One round = one 1,024-access time slice. Every k rounds the hypervisor
// does exactly what samples/liverekey does:
//     keyEpoch++; RekeyPID(victim, splitmix(1234, keyEpoch)); FlushPID(victim)
// The flush runs akita's own Invalidate (way dropped, moved to the LRU end).
// Six modes are exported: rotation off, k = 1, 2, 4, 8, 16.
//
// Run: EXPORT_REKEY=<outdir> go test -count=1 -run TestExportRekey ./mem/vm/tlb/

import (
	"fmt"
	"math/rand"
	"os"
	"path/filepath"
	"testing"

	"github.com/sarchlab/akita/v3/mem/vm"
)

const rkSeed = uint64(1234)

var rkModes = []int{0, 1, 2, 4, 8, 16} // 0 = rotation off

// rkSplitmix is samples/liverekey's splitmix (never returns 0).
func rkSplitmix(seed, epoch uint64) uint64 {
	z := seed + epoch*0x9E3779B97F4A7C15
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ^ (z >> 27)) * 0x94D049BB133111EB
	z ^= z >> 31
	if z == 0 {
		return 1
	}
	return z
}

// flush drops every way owned by pid, in way order, like TLB.flushMatching.
func (t *trTLB) flush(pid vm.PID) int {
	n := 0
	for _, set := range t.sets {
		inv := set.(wayInvalidator)
		for w := 0; w < trNumWays; w++ {
			if p := set.PageAt(w); p.Valid && p.PID == pid {
				inv.Invalidate(w)
				n++
			}
		}
	}
	return n
}

type rkTot struct {
	hit, miss, missV, missO, ev, cross, flushed, rekeys int
}

func TestExportRekey(t *testing.T) {
	out := os.Getenv("EXPORT_REKEY")
	if out == "" {
		t.Skip("set EXPORT_REKEY=<output dir>")
	}
	const victim, other = vm.PID(1), vm.PID(2)
	const maxEpoch = trAccesses / trSlice // 32 rounds -> at most 31 re-keys

	// epoch key table: epoch 0 = published map, epoch e = splitmix(seed, e)
	kf, err := os.Create(filepath.Join(out, "epoch_keys.csv"))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintln(kf, "epoch,key,offset,row0,row1,row2,row3,row4,row5,row6,row7")
	epochMaps := make([]*setMap, maxEpoch)
	field := uint64(1)<<(hashHighBit-hashLowBit+1) - 1
	for e := 0; e < maxEpoch; e++ {
		key := uint64(0)
		if e > 0 {
			key = rkSplitmix(rkSeed, uint64(e))
		}
		m := keyedMap(key)
		epochMaps[e] = m
		line := fmt.Sprintf("%d,%x,%x", e, key, m.offset)
		for r := 0; r < hashOutBits; r++ {
			line += fmt.Sprintf(",%x", (m.rows[r]>>hashLowBit)&field)
		}
		fmt.Fprintln(kf, line)
	}
	kf.Close()

	// the trace: identical to TestExportTrace
	r := rand.New(rand.NewSource(2026))
	gens := map[vm.PID]trGen{1: &gemmGen{base: trBase}, 2: &graphGen{base: trBase}}
	pids := make([]vm.PID, trAccesses)
	vas := make([]uint64, trAccesses)
	for i := range vas {
		pids[i] = vm.PID(1 + (i/trSlice)%2)
		vas[i] = gens[pids[i]].next(r) &^ (page64k - 1)
	}

	outc := make([][]trOutcome, len(rkModes))
	tots := make([]rkTot, len(rkModes))
	flushLog, err := os.Create(filepath.Join(out, "flush_log.csv"))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintln(flushLog, "k,before_access,epoch,flushed")
	for mi, k := range rkModes {
		tl := newTrTLB(map[vm.PID]*setMap{victim: epochMaps[0], other: publishedMap()})
		epoch := 0
		s := &tots[mi]
		outc[mi] = make([]trOutcome, trAccesses)
		for i := 0; i < trAccesses; i++ {
			if k > 0 && i > 0 && i%trSlice == 0 && (i/trSlice)%k == 0 {
				epoch++
				tl.maps[victim] = epochMaps[epoch]
				n := tl.flush(victim)
				s.flushed += n
				s.rekeys++
				fmt.Fprintf(flushLog, "%d,%d,%d,%d\n", k, i, epoch, n)
			}
			o := tl.access(pids[i], vas[i])
			outc[mi][i] = o
			if o.hit {
				s.hit++
			} else {
				s.miss++
				if pids[i] == victim {
					s.missV++
				} else {
					s.missO++
				}
			}
			if o.evictValid {
				s.ev++
			}
			if o.evictCross {
				s.cross++
			}
		}
	}
	flushLog.Close()

	f, err := os.Create(filepath.Join(out, "rekey_trace.csv"))
	if err != nil {
		t.Fatal(err)
	}
	hdr := "i,pid,va"
	for _, k := range rkModes {
		hdr += fmt.Sprintf(",k%d_hit,k%d_sub,k%d_ev,k%d_cross", k, k, k, k)
	}
	fmt.Fprintln(f, hdr)
	b := func(x bool) int {
		if x {
			return 1
		}
		return 0
	}
	for i := 0; i < trAccesses; i++ {
		line := fmt.Sprintf("%d,%d,%x", i, pids[i], vas[i])
		for mi := range rkModes {
			o := outc[mi][i]
			line += fmt.Sprintf(",%d,%d,%d,%d", b(o.hit), b(o.subFill), b(o.evictValid), b(o.evictCross))
		}
		fmt.Fprintln(f, line)
	}
	f.Close()

	sf, err := os.Create(filepath.Join(out, "rekey_totals.csv"))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintln(sf, "k,hits,misses,victim_misses,other_misses,evict_valid,evict_cross,flushed,rekeys")
	for mi, k := range rkModes {
		s := tots[mi]
		fmt.Fprintf(sf, "%d,%d,%d,%d,%d,%d,%d,%d,%d\n", k, s.hit, s.miss, s.missV, s.missO, s.ev, s.cross, s.flushed, s.rekeys)
		t.Logf("k=%2d %+v", k, s)
	}
	sf.Close()
}
