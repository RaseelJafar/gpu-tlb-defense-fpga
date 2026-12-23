# Future work and limitations

Phases 0 to 7 are complete and confirmed on the board. This page lists what could come next and the limits of the current results.

## Possible next steps

| Step | What | Why |
|---|---|---|
| Layer C policy | Choose how the rhythm layer behaves when the detector runs after every round. Phase 6 offers both rules on a switch; Phase 7 uses the 60-round warm-up | Evaluated after every round, the PoC detector alarms on every non-idle benign trace at round 8 (see [results.md § 5](results.md#5-detector-on-chip-phase-5) and [§ 6](results.md#6-one-design-for-all-tests-phase-6)) |
| Boot from flash | Store the Phase 6 design in the board's EPCQ flash (`.sof` → `.jic`), with the MSEL switches set for flash boot, and check that it starts on power-up | A standalone demo that runs without a host PC |
| Honeypot window | Decide between the PoC mean over all rounds and the current-round honeypot | In Phase 7 the PoC mean never detects an attack that starts at round 41 or 81; the current-round window catches it in its first round with no false alarms |
| Real attacker on chip | Let the attacker make real TLB accesses in the Phase 7 loop instead of feeding its footprint to the detector | Measures the attacker's leak under each k on the chip, not only in the PoC and MGPUSim |
| Alarm-driven re-key | Add an option to re-key on an alarm as well as on the timer | Phase 7 re-keys on a fixed timer only; the alarm is reported |
| Timed GEMM trace | Export the victim's real GEMM translations, with the compute gaps between them, from MGPUSim and replay them on the Phase 4b design | Makes the board's +10.85 % directly comparable with MGPUSim's +1.07 % |
| Pipelined TLB compare | Split the 8-way compare over two cycles | More timing margin: the merged Phase 6 design meets 50 MHz with only +0.20 ns setup slack |
| Detector in software | Run the detector in software on the board's ARM cores (Linux, lightweight bridge at `0xFF200000`) and generate keys at run time | Software in charge of the loop, as a hypervisor would be |

### Memory

On-chip memory is the limit. Phase 6 fits Phases 2, 4b and a trimmed Phase 5 in 374 of the 397 M10K blocks by packing the ROM words narrower and keeping 13 of the 42 detector traces ([p6_demo/README.md](../p6_demo/README.md#making-it-fit)). Running the full detector set next to the other tests would need the fill rows in SDRAM, loaded at start-up.

## Limitations of the current results

- **Back-to-back trace:** there is no compute between translations, so the measured slowdown is an upper bound.
- **Synthetic tenants:** the two tenants are GEMM-like and graph-like generators, not dumps of real benchmarks.
- **Translation-level attacker:** as in MGPUSim, the attacker reads residency; there is no timing-based probe and no adaptive attacker on the FPGA. The adaptive attacker is studied only in the Python PoC.
- **Short runs:** 32 rounds in Phases 4 and 4b, so k = 16 rotates only once. Phase 7 runs 96 rounds (the same trace replayed 3 times).
- **Precomputed keys:** epoch keys come from ROM; a real hypervisor would generate them.
- **Layers A and B** of the detector come from host data, not from the chip. In Phase 7 they are fixed (A = 0, B = 0.530), so an attack round scores 0.406 against the 0.3906 threshold, a small margin.
- **Attacker in Phase 7:** the attacker footprint is fed into the detector; it does not make real TLB accesses.
- **Key reuse in Phase 7:** with small k the run needs more than 31 new keys, so the 32 epoch keys are reused in turn.
- **Volatile configuration:** designs are loaded as `.sof` files and are lost at power-off.
- **Trimmed detector set in Phase 6:** the merged design runs 13 of the 42 detector traces; the full set runs in Phase 5.
- **Phase 5 golden data:** `tools/make_golden.py` needs the Phase Two simulation result folders, which are not part of this repository. The packed ROMs can be rebuilt from `p5_detector/golden/`, which is included.
