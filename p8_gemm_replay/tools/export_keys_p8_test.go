package tlb

import (
	"fmt"
	"os"
	"testing"
)

func p8splitmix(seed, epoch uint64) uint64 {
	z := seed + epoch*0x9E3779B97F4A7C15
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ^ (z >> 27)) * 0x94D049BB133111EB
	z ^= z >> 31
	if z == 0 {
		return 1
	}
	return z
}

// TestExportKeysP8 writes the Phase 8 epoch table: epoch 0 = published map,
// epoch e>0 = keyedMap(splitmix(1234, e)), rows as 27-bit masks over VA[46:20].
func TestExportKeysP8(t *testing.T) {
	out := os.Getenv("P8_KEYS")
	if out == "" {
		t.Skip("set P8_KEYS")
	}
	f, _ := os.Create(out)
	defer f.Close()
	fmt.Fprintln(f, "epoch,key,offset,row0,row1,row2,row3,row4,row5,row6,row7")
	for e := uint64(0); e < 128; e++ {
		var m *setMap
		key := uint64(0)
		if e == 0 {
			m = publishedMap()
		} else {
			key = p8splitmix(1234, e)
			m = keyedMap(key)
		}
		fmt.Fprintf(f, "%d,%d,%d", e, key, m.offset)
		for r := 0; r < 8; r++ {
			fmt.Fprintf(f, ",%d", m.rows[r]>>20)
		}
		fmt.Fprintln(f)
	}
}
