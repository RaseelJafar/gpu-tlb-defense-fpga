package tlb

// Phase 1 (FPGA): export golden vectors from the SAME keyedMap the simulator
// uses, so the Verilog keyed set-index unit can be checked bit for bit.
// Run: EXPORT_VECTORS=<outdir> go test -run TestExportVectors ./mem/vm/tlb/

import (
	"fmt"
	"math/rand"
	"os"
	"path/filepath"
	"testing"
)

func TestExportVectors(t *testing.T) {
	out := os.Getenv("EXPORT_VECTORS")
	if out == "" {
		t.Skip("set EXPORT_VECTORS=<output dir>")
	}
	const nKeys, nRandom = 16, 9000
	field := uint64(1)<<(hashHighBit-hashLowBit+1) - 1 // 27 bits

	keys := make([]uint64, nKeys) // key 0 = published map
	for k := 1; k < nKeys; k++ {
		keys[k] = uint64(k) * 0x9E3779B97F4A7C15
	}

	kf, err := os.Create(filepath.Join(out, "keys.csv"))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintln(kf, "key_id,key,offset,row0,row1,row2,row3,row4,row5,row6,row7")
	maps := make([]*setMap, nKeys)
	for k, key := range keys {
		m := keyedMap(key)
		maps[k] = m
		line := fmt.Sprintf("%d,%x,%x", k, key, m.offset)
		for r := 0; r < hashOutBits; r++ {
			line += fmt.Sprintf(",%x", (m.rows[r]>>hashLowBit)&field)
		}
		fmt.Fprintln(kf, line)
	}
	kf.Close()

	vf, err := os.Create(filepath.Join(out, "index_vectors.csv"))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintln(vf, "kind,key_id,va,expected_set")
	emit := func(kind string, kid int, va uint64) {
		fmt.Fprintf(vf, "%s,%d,%x,%d\n", kind, kid, va, maps[kid].index(va))
	}
	for k := 0; k < nKeys; k++ {
		emit("region0", k, 0)                                // VA = 0: the affine-offset case
		emit("allones", k, uint64(1)<<(hashHighBit+1)-1)     // every bit set
		emit("highbits", k, ^uint64(0))                      // bits above 46 must be ignored
		for b := hashLowBit; b <= hashHighBit; b++ {         // walking one over VA[46:20]
			emit("walk1", k, uint64(1)<<uint(b))
		}
		emit("lowbits", k, uint64(1)<<hashLowBit-1)          // bits below 20 must be ignored
	}
	rng := rand.New(rand.NewSource(1234))
	for i := 0; i < nRandom; i++ {
		emit("random", rng.Intn(nKeys), rng.Uint64()&(uint64(1)<<(hashHighBit+1)-1))
	}
	vf.Close()
}
