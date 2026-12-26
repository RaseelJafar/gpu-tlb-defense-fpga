# Phase 10: the decoy (deception) with real TLB entries

**Proves:** the third part of the defence, **Deceive**, works with real entries in the hardware TLB. Until now it existed only in the behavioural model (BEH, the Python PoC). After an alarm the hypervisor installs decoy entries so that the attacker's fingerprint of the victim looks like a different website. On the board, the PoC's own website classifier, attacking the board's probe matrices, drops from 92.8 % accuracy with no decoy to 9.2 % (near chance, 4 %) at the strongest decoy, and 76 % of its guesses go to the decoy site. These are the PoC's results, now produced by LRU eviction in the 256 × 8 TLB. The board also measures what the PoC could not: how many of the victim's own TLB entries the decoy pushes out.
**Status:** simulation PASS · compiled, timing met · all 9 board settings match the model, with all 4,340 probe rows equal (`ALL MATCH`) · ROMs and golden data rebuild byte for byte from the public PoC. Full write-up: [PHASE10_SUMMARY.md](PHASE10_SUMMARY.md).

## One observation on the board

Three tenants share the TLB. One observation is one website fingerprint of the PoC:

```mermaid
flowchart LR
    CL["clear TLB"] --> PR["attacker primes<br/>8 regions in every set<br/>(pid 2)"]
    PR --> VI["victim installs c[s] regions<br/>in set s: one website<br/>fingerprint (pid 1)"]
    VI --> DE{"decoy<br/>on?"}
    DE -- "yes" --> DI["decoy unit installs d[s]<br/>hypervisor regions<br/>(pid 3)"]
    DE -- "no" --> PB
    DI --> PB["attacker probes<br/>(read-only)"]
    PB --> ROW["one contention row<br/>256 sets"]
```

- **Victim (pid 1).** Installs `c[s]` regions in set `s`, where `c` is one of the PoC's noisy fingerprints of 25 websites (`deceive/websites.py`).
- **Attacker (pid 2).** Prime+Probe with its eviction sets, as in Phase 9. Every victim or decoy entry in a set evicts one attacker entry, so the attacker reads `min(c[s] + d[s], 8)`: the PoC's additive model, produced here by LRU eviction.
- **Decoy (pid 3).** The PoC's injection (`deceive/deception.py`: strength × jitter × decoy-site template × coverage mask + noise), drawn with the PoC's random generator in the PoC's order. On real hardware it can only **add** entries, so a negative injection becomes 0, and a set holds at most 8.
- **Scoring.** `tools/metrics_p10.py` scores the board's matrices with the PoC's own models: the attacker's Random Forest classifier trained on the PoC's clean set, and the audit discriminator that measures how easily deceived fingerprints can be told apart from real ones of the decoy site.

All regions use the published set map: there is no re-keying in this phase, so the decoy is tested on its own.

## Results (board)

| Decoy strength | Attacker accuracy (board / PoC) | Guesses redirected to the decoy site (board / PoC) | Audit AUC (board / PoC) | Victim entries pushed out by the decoy |
|---|---|---|---|---|
| none | 0.928 / 0.928 | — | — | 0 |
| 0.25 | 0.846 / 0.842 | 0.054 / 0.054 | 0.891 / 0.805 | 376 (0.2 %) |
| 0.5 | 0.648 / 0.631 | 0.219 / 0.231 | 0.940 / 0.893 | 1,048 (0.7 %) |
| 1.0 | 0.252 / 0.237 | 0.642 / 0.648 | 0.993 / 0.975 | 4,361 (2.7 %) |
| 2.0 | 0.092 / 0.094 | 0.758 / 0.771 | 1.000 / 1.000 | 23,226 (14.5 %) |

- **The attacker is misled as much as in the PoC.** The small differences come only from the physical decoy, which cannot remove entries.
- **The decoy is a little easier to spot at low strength** (audit AUC 0.891 against the PoC's 0.805), for the same reason: it can only add. At strength 1 and 2 the decoy is detectable in both, as the PoC already reports.
- **Cost to the victim, measured only here:** the percentages are of the victim's 160,067 installs over the 480 deceived fingerprints; each pushed-out entry is a page walk the victim would have to repeat. Installing the decoy takes 154,000 to 512,000 cycles over 480 fingerprints, about 320 to 1,070 cycles (6 to 21 µs) per fingerprint.

## Controls

| Switch | Meaning |
|---|---|
| SW7:4 | `cfg`: 0 no decoy (all 500 test fingerprints); 1 to 4 decoy strength 0.25 / 0.5 / 1 / 2 with the PoC's first draw (used for the classifier); 5 to 8 the same strengths with the PoC's second draw (used for the audit); 480 fingerprints each. 9 to 15 end at once |
| SW3:0 | Counter on HEX: 0 mismatches, 1 fingerprints, 2 probe total, 3 victim installs, 4 decoy installs, 5 victim entries evicted by the decoy, 6 attacker entries evicted by the victim, 7 attacker entries evicted by the decoy, 8 run cycles, 9 decoy cycles, A signature |

**KEY0** runs (switches latched here), **KEY1** clears. **LEDs:** R0 PASS, R1 running, R2 done, R5 decoy unit busy, R6 attacker busy, R7 heartbeat, R9 FAIL. The SDRAM is not used.

**Built-in check:** at the end, 6 totals (probe total, victim and decoy installs, the three eviction counts) and the signature of all probe rows are compared with the golden ROM; any difference counts as a mismatch.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p10.v` | One TLB-operation loop shared by prime, victim and decoy installs and probe; the decoy unit; probe RAM (512 fingerprints × 256 sets × 4 bits); counters; JTAG instance `P10` |
| `rtl/tlb_region.v` | Phase 9's TLB with one more output, `evict_pid`: which tenant lost the evicted way, used to count the decoy's cost |
| `tb/tb_p10.v`, `run_sim.sh` | Testbench through KEY0, the switches and HEX; writes `sim_probe_<cfg>.csv` |
| `rom/` | Fingerprints, decoy stream, region tables and golden data. See [rom/README.md](rom/README.md) |
| `golden/` | `probe_<cfg>.csv`: the model's probe matrix for each setting (one row per fingerprint, 256 columns) |
| `vectors/epoch_keys.csv` | The key table of Phases 8 and 9; `pack_p10.py` reads key 0 (the published map) from it |
| `tools/pack_p10.py` | Builds `rom/` and `golden/` from the PoC: fingerprints, the PoC's decoy draws, eviction sets, and the bit-exact TLB model of every observation |
| `tools/tlbmodel.py`, `tools/p8model.py`, `tools/p9model.py` | TLB, key and attacker models from Phases 8 and 9 |
| `tools/check_sim_p10.py`, `tools/check_board_p10.py` | Compare the simulation or the board readout with the model |
| `tools/metrics_p10.py` | Scores probe matrices with the PoC's classifier and audit (needs the PoC repository and scikit-learn) |
| `p10_decoy.qpf/.qsf/.sdc`, `compile_p10.bat` | Quartus project, compile-only script |
| `run_tests_p10.bat`, `board_tests_p10.tcl` | Run all 9 settings over JTAG and read back every probe row. They do not program the board |
| `logs/` | Board readout, its checks and metrics, compile and test logs. See [logs/README.md](logs/README.md) |

## Run

**Rebuild the data from the PoC** (optional, about 20 s; needs NumPy):

```sh
git clone https://github.com/sarimurad/PoC-Graduation-Project
python3 tools/pack_p10.py <path to the PoC folder with config.py> --out .   # rom/ and golden/ come out byte-identical
```

**Simulate** (Icarus Verilog 12, from this folder, about 5 minutes per setting):

```sh
sh run_sim.sh +cfgs=0,4                  # no decoy, and the strongest decoy (about 10 min)
python3 tools/check_sim_p10.py sim.log   # "ALL OK"
```

**On the board:** compile, upload `output_files/p10_decoy.sof`, press KEY0 with all switches down: mismatches `000000`, fingerprints `0001F4` (500), probe total `028B2B` (166,699), LEDR0 on.

**Scripted:** with the design on the board, `run_tests_p10.bat`, then

```sh
python3 tools/check_board_p10.py logs/board_results_p10.txt          # "ALL MATCH"
python3 tools/metrics_p10.py <PoC folder> logs board_probe_          # the table above
```

## Build

1,631 ALMs (5 %), 292 of 397 M10K blocks (74 %), setup slack +1.67 ns at 50 MHz, 0 critical warnings, pins identical to Phase 8.

## Limits

- The victim's fingerprints and the website classifier are the PoC's synthetic 25-site set, not traces of real websites.
- The decoy is applied to every deceived fingerprint; triggering it from the live detector, as in Phase 7, is not part of this phase.
- No re-keying: the decoy is measured on its own, not combined with prevention.
- The attacker reads residency, as in Phase 9; it does not time its probes.
