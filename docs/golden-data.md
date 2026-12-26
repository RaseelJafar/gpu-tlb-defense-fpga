# Regenerating the golden data

The `.hex` files in each phase are committed, so you do **not** need this page to simulate or compile. Use it to rebuild the golden data from the simulator or the PoC, or to make new test sets.

## Phases 1 to 4b: from akita (Go)

The export tools are Go test files that run **inside akita's own `mem/vm/tlb` package**, so they use the real `keyedMap`, `RegionSet` and `Invalidate` code.

**Needs:** Go 1.22 or newer, and akita branch **`phaseTwo`** (commit `7f882e0d`), which has the keyed index *with* the affine offset:

```sh
git clone -b phaseTwo https://github.com/sarimurad/akita
```

> **Checked:** on `phaseTwo` @ `7f882e0d`, all three export tests run and every exported CSV (Phases 1, 3 and 4), and every packed `.hex` and `.mif`, is **byte-identical** to the files committed here.
> Other branches do not work: `gpu-tlb-sidechannel` and `main` have no `keyed.go`, and `live-rekey` @ `8d761936` has the key rows but no offset (the Phase 1 and 4 exports fail with `m.offset undefined`, and Phase 3's keyed columns come out different).

| Phase | Copy this file into `akita/mem/vm/tlb/` | Run in akita | Then pack, in the phase folder |
|---|---|---|---|
| 1, 2 | `p1_keyed_index/tools/export_vectors_test.go` | `EXPORT_VECTORS=<phase>/vectors go test -count=1 -run TestExportVectors ./mem/vm/tlb/` | `python3 tools/to_hex.py vectors` |
| 3 | `p3_tlb_replay/tools/export_trace_test.go` | `EXPORT_TRACE=<phase>/vectors go test -count=1 -run TestExportTrace ./mem/vm/tlb/` | `python3 tools/pack_trace.py vectors` |
| 4, 4b | `p4_rekey_flush/tools/export_rekey_test.go` (it uses the trace generator from `export_trace_test.go`, so copy both) | `EXPORT_REKEY=<phase>/vectors go test -count=1 -run TestExportRekey ./mem/vm/tlb/` | `python3 tools/pack_rekey.py vectors` |

Phase 2 uses the Phase 1 `keys.hex` and `index_vectors.hex`; Phase 4b uses the Phase 4 vectors. The copies are identical.

The trace generators are seeded, so the output is the same on every run. The keys are `keyedMap(splitmix(1234, e))`.

## Phase 5: from the PoC (Python)

**Needs:** Python 3 with `numpy`, `pandas`, `scikit-learn`; a checkout of [PoC-Graduation-Project](https://github.com/sarimurad/PoC-Graduation-Project) (the calibrated version); and the Phase Two result folders (`live-rekey/v1-linear-repeat1`, `live-rekey/v2-affine-repeat8`, `live-rekey-probe`).

```sh
cd p5_detector
python3 tools/make_golden.py <PoC folder> <Phase Two results folder> golden   # runs the PoC detect/ code on every prefix
python3 tools/pack_p5.py golden rom                                          # writes rom/*.hex, expected.json, expected_runs.csv
```

The Phase Two result folders are not part of this repository. Without them you can still rebuild every ROM from `golden/`, which is included:

```sh
cd p5_detector
python3 tools/pack_p5.py golden rom
```

`golden/` holds the outputs of `make_golden.py` that the committed ROMs were built from. Running `python3 tools/pack_p5.py golden rom` on it was checked: every file in `rom/` comes out byte-identical. See [`p5_detector/golden/README.md`](../p5_detector/golden/README.md).

## Phases 6 and 7

These phases need no new export from akita or the PoC.

- **Phase 6** repacks the Phase 2 and 4b vectors and the Phase 5 `golden/` data. The steps are in [`p6_demo/README.md`](../p6_demo/README.md#run).
- **Phase 7** uses the Phase 6 trace and keys. Its golden data comes from a bit-exact model of the loop, whose TLB part is first checked against akita's totals and outcomes:

```sh
cd p7_live_loop
python3 tools/check_tlbmodel.py   # every k ends with "= akita"
python3 tools/pack_p7.py          # writes rom/gold7.hex, rom/tw7.hex, rom/expected.json
```

Both were run: the TLB model equals akita for every k, and `rom/` comes out byte-identical.

## Phase 8: from MGPUSim's own run

Phase 8 records MGPUSim itself. Two patches add a read-only recorder to the last-level TLB (`p8_gemm_replay/tools/akita_eventhook.patch` for akita, `p8_gemm_replay/tools/mgpusim_liverekey_events.patch` for MGPUSim). It writes every hit, fill, round end and re-key with its GPU cycle; the defence code is unchanged. The epoch keys come from `tools/export_keys_p8_test.go` (saved as `vectors/epoch_keys.csv`).

1. Apply both patches and run the 1024³ GEMM once for each k (off, 1, 2, 4, 8, 16, 32, 64). Each run writes an event file and its `k*_matrix.csv`.
2. `python3 tools/pack_p8.py` packs the events into `rom/` and runs the bit-exact replay model, which writes `golden/` and `rom/expected8.json`. The model's matrix equals MGPUSim's for all 8 runs.
3. Builds B, C and D get the k4, k1 and k2 streams in their own `rom/` and `golden/`.

The event files are not part of this repository, so step 2 needs a new MGPUSim run. The packed ROMs and golden data of all four builds are included.

## Phase 9: the attacker from MGPUSim's live re-key probe runs

Phase 9 uses the same recorder. Build 9a reuses Phase 8's k1 recording; 9b and 9c use MGPUSim's live re-key probe runs at k = 16 and 8, recorded the same way. `tools/pack_p9.py` adds the attacker's eviction sets (8 regions per set under key 0, as akita's `BuildAllEvictionSets`), packs the ROMs and runs the bit-exact model with the attacker, which writes `golden/` and `rom/expected9.json`:

```sh
cd p9a_attacker_replay
python3 tools/pack_p9.py --out . timer=<k1 recording .ev>        # 9a
python3 tools/pack_p9.py --out ../p9b_attacker_k16 k16=<k16 .ev>  # 9b (9c: k8=...)
```

It reads the epoch keys from `../vectors/epoch_keys.csv` (copy it from `p8_gemm_replay/vectors/`). The recordings are not part of this repository; MGPUSim's own probe and fill matrices for each k are, in `mgpusim_ref/`, so the board can be compared with MGPUSim without them.

## Phase 10: from the PoC (Python)

Phase 10 needs only the public PoC. `tools/pack_p10.py` takes its 25-site fingerprints and the decoy draws of `demo_phase5.py`, in the PoC's random order, and runs the bit-exact TLB model of every observation:

```sh
git clone https://github.com/sarimurad/PoC-Graduation-Project
cd p10_decoy
python3 tools/pack_p10.py <PoC folder with config.py> --out .   # writes rom/ and golden/
```

This was run: every file in `rom/` and `golden/` comes out byte-identical. It reads key 0 from `vectors/epoch_keys.csv`.

## Phase 11: the whole loop

Phase 11 replays the same MGPUSim recordings as Phases 8 and 9 (benign: Phase 8's runs at each k; attack: Phase 9's), with Phase 9's eviction sets and the decoy footprint of the PoC's decoy site (45 sets, at most 8 entries per set). A bit-exact model of the whole loop (re-key timer, attacker, decoy, two-channel detector) wrote each build's `rom/` and `golden/`. That model and its packer are not part of this repository, so the Phase 11 data can be checked (simulation and board) but not rebuilt here. With the decoy off, the attack probe matrices are identical to Phase 9's board matrices, which ties them to MGPUSim.

## File formats

Each `vectors/` and `rom/` folder has a README with the bit layout of every `.hex` word.
