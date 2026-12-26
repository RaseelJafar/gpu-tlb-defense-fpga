# Future work and limitations

Phases 0 to 11 are complete and confirmed on the board, and Phase 12 holds the flash image of the final design. This page lists what could come next and the limits of the current results.

## Possible next steps

| Step | What | Why |
|---|---|---|
| Layer C policy | Choose how the rhythm layer behaves when the detector runs after every round. Phase 6 offers both rules on a switch; Phase 7 uses the 60-round warm-up | Evaluated after every round, the PoC detector alarms on every non-idle benign trace at round 8 (see [results.md § 5](results.md#5-detector-on-chip-phase-5) and [§ 6](results.md#6-one-design-for-all-tests-phase-6)) |
| Test the flash boot | Write Phase 12's `p12_demo.jic` to the board's EPCS128 flash, power-cycle, and run the demo script without a host PC | Confirms on the board that the final design starts on its own |
| Honeypot window | Decide between the PoC mean over all rounds and the current-round honeypot | In Phase 7 the PoC mean never detects an attack that starts at round 41 or 81; the current-round window catches it in its first round with no false alarms |
| Adaptive attacker on chip | Let the Phase 9 attacker rebuild its eviction sets after each re-key, or use a timing-based probe | Phase 9's attacker keeps its sets on the published key, as in MGPUSim |
| Late-starting attack | Record an MGPUSim run where the attacker starts after the victim, and replay it in Phase 11 | In Phase 11 the attacker is present from round 1, so detection in round 1 is by construction |
| Subtractive decoy | Model the PoC's negative injections, for example by evicting victim entries on purpose | An add-only decoy is easier to detect at low strength (audit AUC 0.891 against the PoC's 0.805) |
| k = 4 and k = 2 with the attacker | Record MGPUSim's live re-key probe runs at k = 4 and 2 and add them as two more Phase 9 builds | Completes the recoverable-share curve on the board (each recording takes about 6 hours) |
| Compute model in the replay | Let Phase 8 overlap page walks with the recorded compute gaps instead of stalling on every walk, as a GPU does | Brings the board's time cost closer to a GPU's; today it is an upper bound (+61.1 % against MGPUSim's +1.06 % at k = 16) |
| What-if with walks in flight | Model several requests to one page in flight after a flush (`tools/cl_experiment.py` studies this), so the board can re-key a single stream itself and still match MGPUSim | Removes the need to record one MGPUSim run per value of k |
| Pipelined TLB compare | Split the 8-way compare over two cycles | More timing margin: the merged Phase 6 design meets 50 MHz with only +0.20 ns setup slack |
| Detector in software | Run the detector in software on the board's ARM cores (Linux, lightweight bridge at `0xFF200000`) and generate keys at run time | Software in charge of the loop, as a hypervisor would be |

### Memory

On-chip memory is the limit. Phase 6 fits Phases 2, 4b and a trimmed Phase 5 in 374 of the 397 M10K blocks by packing the ROM words narrower and keeping 13 of the 42 detector traces ([p6_demo/README.md](../p6_demo/README.md#making-it-fit)). Running the full detector set next to the other tests would need the fill rows in SDRAM, loaded at start-up.

## Limitations of the current results

- **Back-to-back trace:** in Phases 3 to 7 there is no compute between translations, so the measured slowdown is an upper bound. Phase 8 keeps MGPUSim's gaps, but still stalls on every walk, so its slowdown is an upper bound too.
- **What-if mode in Phase 8:** with k on it is a lower bound on walks; the exact recordings are the reference.
- **MGPUSim recordings not included:** Phase 8 ships the packed ROMs and golden data, not MGPUSim's raw event files, so `tools/pack_p8.py` needs a new MGPUSim run with the two patches.
- **Synthetic tenants (Phases 3 to 7):** the two tenants are GEMM-like and graph-like generators, not dumps of real benchmarks.
- **Translation-level attacker:** as in MGPUSim, the attacker reads residency; there is no timing-based probe and no adaptive attacker on the FPGA. The adaptive attacker is studied only in the Python PoC.
- **Short runs:** 32 rounds in Phases 4 and 4b, so k = 16 rotates only once. Phase 7 runs 96 rounds (the same trace replayed 3 times).
- **Precomputed keys:** epoch keys come from ROM; a real hypervisor would generate them.
- **Layers A and B** of the detector come from host data, not from the chip. In Phase 7 they are fixed (A = 0, B = 0.530), so an attack round scores 0.406 against the 0.3906 threshold, a small margin.
- **Attacker in Phases 7 and 8:** the attacker footprint is fed into the detector; it does not make real TLB accesses. Phase 9 adds MGPUSim's attacker with real TLB accesses, but with fixed eviction sets and residency (not timing) probes. Phase 11 also scores that attacker's real accesses in the detector.
- **Phase 11 tools:** the bit-exact model and the packer of Phase 11 are not included, so its ROMs and golden data can be checked against the simulation and the board but not rebuilt from the recordings.
- **Re-keying is not triggered by the alarm, on purpose:** a tenant that could cause re-keys could trip them on purpose and slow its neighbour down, so Phase 11 re-keys on a fixed round count and pays that cost in every run, attack or not.
- **Phase 9 inputs:** the MGPUSim recordings are not included, so `pack_p9.py` needs a new MGPUSim run; MGPUSim's reference matrices are included in each build's `mgpusim_ref/`.
- **Key reuse in Phase 7:** with small k the run needs more than 31 new keys, so the 32 epoch keys are reused in turn.
- **Volatile configuration:** Phases 0 to 11 are loaded as `.sof` files and are lost at power-off. The Phase 12 flash image has been made but not yet written to the flash and tested.
- **Trimmed detector set in Phase 6:** the merged design runs 13 of the 42 detector traces; the full set runs in Phase 5.
- **Phase 5 golden data:** `tools/make_golden.py` needs the Phase Two simulation result folders, which are not part of this repository. The packed ROMs can be rebuilt from `p5_detector/golden/`, which is included.
