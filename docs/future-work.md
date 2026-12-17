# Future work and limitations

Phases 0 to 5 are complete and confirmed on the board. This page lists what could come next and the limits of the current results.

## Possible next steps

| Step | What | Why |
|---|---|---|
| Layer C policy | Choose how the rhythm layer behaves when the detector runs after every round, for example a 60-round warm-up | Evaluated after every round, the PoC detector alarms on every non-idle benign trace at round 8 (see [results.md § 5](results.md#5-detector-on-chip-phase-5)) |
| Phase 6 | Merge Phases 2, 4b and a trimmed Phase 5 into one design; store it in the board's EPCQ flash (`.sof` → `.jic`) so it boots on power-up | A standalone design that runs without a host PC |
| Live loop | Count per-set TLB fills each round, feed them to the detector, and on an alarm trigger re-key + flush | Phase 5 scores recorded traces; this would close Detect → Prevent on one chip |
| Timed GEMM trace | Export the victim's real GEMM translations, with the compute gaps between them, from MGPUSim and replay them on the Phase 4b design | Makes the board's +10.85 % directly comparable with MGPUSim's +1.07 % |
| Pipelined TLB compare | Split the 8-way compare over two cycles | More timing margin for a merged design (Phase 4 setup slack is +0.81 ns) |
| Phase 7 | Run the detector in software on the board's ARM cores (Linux, lightweight bridge at `0xFF200000`) and generate keys at run time | Software in charge of the loop, as a hypervisor would be |

### Memory for a merged design

On-chip memory is the limit: Phase 4b uses 266 and Phase 5 uses 364 of the 397 M10K blocks, about 160 % together. Phase 4b already covers Phases 3 and 4 (k = off is the Phase 3 published case), so a merged design could hold Phase 2 + Phase 4b + a trimmed Phase 5 (one benign and one attack set per class, about 100 M10K), or load the fill rows into SDRAM at start-up.

## Limitations of the current results

- **Back-to-back trace:** there is no compute between translations, so the measured slowdown is an upper bound.
- **Synthetic tenants:** the two tenants are GEMM-like and graph-like generators, not dumps of real benchmarks.
- **Translation-level attacker:** as in MGPUSim, the attacker reads residency; there is no timing-based probe and no adaptive attacker on the FPGA. The adaptive attacker is studied only in the Python PoC.
- **Short runs:** 32 rounds, so k = 16 rotates only once.
- **Precomputed keys:** epoch keys come from ROM; a real hypervisor would generate them.
- **Layers A and B** of the detector come from host data, not from the chip.
- **Volatile configuration:** designs are loaded as `.sof` files and are lost at power-off.
- **Phase 5 golden data:** `tools/make_golden.py` needs the Phase Two simulation result folders, which are not part of this repository. The packed ROMs can be rebuilt from `p5_detector/golden/`, which is included.
