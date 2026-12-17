package tlb

// Phase 3 (FPGA): golden TLB replay traces.
//
// Two benign tenants share the 256-set x 8-way region TLB, time-sliced. Every
// access is run through the SAME region-set code (internal.NewRegionSet) and
// the SAME set maps (publishedMap / keyedMap) that the simulator uses, with a
// fill applied right after each miss (no MSHR overlap). The expected outcome
// of every access is exported so the Verilog TLB can be checked access by
// access, once under the published map and once with per-tenant secret keys.
//
// Run: EXPORT_TRACE=<outdir> go test -count=1 -run TestExportTrace ./mem/vm/tlb/

import (
	"fmt"
	"math/rand"
	"os"
	"path/filepath"
	"testing"

	"github.com/sarchlab/akita/v3/mem/vm"
	"github.com/sarchlab/akita/v3/mem/vm/tlb/internal"
)

const (
	trNumSets    = 256
	trNumWays    = 8
	trLog2Region = 20 // 1 MB region per way
	trLog2Page   = 16 // 64 KB sub-entries, 16 per way
	trAccesses   = 32768
	trSlice      = 1024 // accesses per time slice before the other tenant runs
	trBase       = uint64(0x7000_0000_0000)
)

// outcome of one access, the same events the simulator counts.
type trOutcome struct{ hit, subFill, evictValid, evictCross bool }

type trTLB struct {
	sets []internal.RegionSet
	maps map[vm.PID]*setMap
}

func newTrTLB(maps map[vm.PID]*setMap) *trTLB {
	t := &trTLB{maps: maps}
	for i := 0; i < trNumSets; i++ {
		t.sets = append(t.sets, internal.NewRegionSet(trNumWays, trLog2Region, trLog2Page))
	}
	return t
}

// access mirrors TLB.lookup + TLB.parseBottom with the fill done at once.
func (t *trTLB) access(pid vm.PID, va uint64) trOutcome {
	set := t.sets[t.maps[pid].index(va)%trNumSets]
	if way, page, found := set.Lookup(pid, va); found && page.Valid {
		set.Visit(way)
		return trOutcome{hit: true}
	}
	page := vm.Page{PID: pid, VAddr: va, Valid: true}
	var o trOutcome
	way, resident := set.RegionWay(pid, va)
	if resident {
		o.subFill = true
	} else {
		var ok bool
		way, ok = set.Evict()
		if !ok {
			panic("failed to evict")
		}
		victim := set.PageAt(way)
		if victim.Valid {
			o.evictValid = true
			o.evictCross = victim.PID != pid
		}
	}
	set.Update(way, page)
	set.Visit(way)
	return o
}

// benign address generators (no attack pattern: GEMM-like and graph-like).
type trGen interface{ next(r *rand.Rand) uint64 }

const region = uint64(1) << trLog2Region
const page64k = uint64(1) << trLog2Page

// gemmGen: stream A row-wise, stride through B column-wise, reuse a C tile.
type gemmGen struct {
	base       uint64
	a, b, step uint64
}

func (g *gemmGen) next(r *rand.Rand) uint64 {
	g.step++
	switch g.step % 3 {
	case 0: // A: sequential 64 KB pages over 512 MB, 4 touches per page
		va := g.base + (g.a/4)*page64k%(512*region)
		g.a++
		return va
	case 1: // B: column walk, 8 MB stride over 512 MB
		va := g.base + 512*region + (g.b*8*region)%(512*region) + (g.b/64%16)*page64k
		g.b++
		return va
	default: // C: hot output tile of 64 regions
		return g.base + 1024*region + uint64(r.Intn(64))*region + uint64(r.Intn(16))*page64k
	}
}

// graphGen: 70 % hot vertices (400 regions), 30 % uniform over 4096 regions.
type graphGen struct{ base uint64 }

func (g *graphGen) next(r *rand.Rand) uint64 {
	n := 4096
	if r.Intn(10) < 7 {
		n = 400
	}
	return g.base + uint64(r.Intn(n))*region + uint64(r.Intn(16))*page64k
}

func TestExportTrace(t *testing.T) {
	out := os.Getenv("EXPORT_TRACE")
	if out == "" {
		t.Skip("set EXPORT_TRACE=<output dir>")
	}

	// key ids refer to keys.csv from TestExportVectors (key k = k*golden).
	keyP1, keyP2 := uint64(3), uint64(7)
	golden := uint64(0x9E3779B97F4A7C15)
	pub := map[vm.PID]*setMap{1: publishedMap(), 2: publishedMap()}
	keyed := map[vm.PID]*setMap{
		1: keyedMap(keyP1 * golden),
		2: keyedMap(keyP2 * golden),
	}
	tp, tk := newTrTLB(pub), newTrTLB(keyed)

	r := rand.New(rand.NewSource(2026))
	gens := map[vm.PID]trGen{
		1: &gemmGen{base: trBase},
		2: &graphGen{base: trBase}, // same virtual layout, different tenant
	}

	f, err := os.Create(filepath.Join(out, "trace.csv"))
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	fmt.Fprintln(f, "i,pid,va,pub_hit,pub_subfill,pub_evict,pub_cross,key_hit,key_subfill,key_evict,key_cross")

	type tot struct{ hit, miss, sub, ev, cross int }
	var sp, sk tot
	add := func(s *tot, o trOutcome) {
		if o.hit {
			s.hit++
		} else {
			s.miss++
		}
		if o.subFill {
			s.sub++
		}
		if o.evictValid {
			s.ev++
		}
		if o.evictCross {
			s.cross++
		}
	}
	b := func(x bool) int {
		if x {
			return 1
		}
		return 0
	}
	for i := 0; i < trAccesses; i++ {
		pid := vm.PID(1 + (i/trSlice)%2)
		va := gens[pid].next(r) &^ (page64k - 1)
		op, ok := tp.access(pid, va), tk.access(pid, va)
		add(&sp, op)
		add(&sk, ok)
		fmt.Fprintf(f, "%d,%d,%x,%d,%d,%d,%d,%d,%d,%d,%d\n", i, pid, va,
			b(op.hit), b(op.subFill), b(op.evictValid), b(op.evictCross),
			b(ok.hit), b(ok.subFill), b(ok.evictValid), b(ok.evictCross))
	}

	s, err := os.Create(filepath.Join(out, "trace_totals.csv"))
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	fmt.Fprintln(s, "mode,accesses,hits,misses,subfills,evict_valid,evict_cross_pid")
	fmt.Fprintf(s, "published,%d,%d,%d,%d,%d,%d\n", trAccesses, sp.hit, sp.miss, sp.sub, sp.ev, sp.cross)
	fmt.Fprintf(s, "keyed,%d,%d,%d,%d,%d,%d\n", trAccesses, sk.hit, sk.miss, sk.sub, sk.ev, sk.cross)
	t.Logf("published %+v", sp)
	t.Logf("keyed     %+v", sk)
}
