# Phase 11: the full defence on one chip

**Proves:** Detect, Deceive and Prevent run together on the FPGA, on MGPUSim's real GEMM run with the Prime+Probe attacker of Phase 9 as a second tenant. The victim is re-keyed every k rounds by a fixed count (Prevent), a two-channel live detector watches both tenants (Detect), and its alarm arms the decoy of Phase 10 (Deceive). At the operating point k = 16 with the decoy at strength 1, the attacker is detected in round 1, keeps only 23.7 % of the victim's real signal, and 96.2 % of the contention it measures is fake.
**Status:** simulation PASS (all 36 runs equal the model) · 5 builds compiled, timing met · all 36 board runs match the model, with every counter, both detector channels' signature and all 24 attack probe matrices (`ALL MATCH`). Full write-up: [PHASE11_SUMMARY.md](PHASE11_SUMMARY.md).

One FPGA holds about 61,000 events, so the six re-key periods in the two scenarios need five builds with the same RTL. This folder is build 11a and holds the description of the whole phase:

| Build | Folder | Runs | Streams |
|---|---|---|---|
| 11a | this folder | 20 | Attack at k = off, 64, 32 and 1 (Phase 9a's stream, the board's own re-key timer); benign at k = off and 64 |
| 11b | [`../p11b_rekey_k16/`](../p11b_rekey_k16/) | 6 | Attack and benign at k = 16, the operating point |
| 11c | [`../p11c_rekey_k8/`](../p11c_rekey_k8/) | 6 | Attack at k = 8, benign at k = 32 |
| 11d | [`../p11d_rekey_k1_benign/`](../p11d_rekey_k1_benign/) | 2 | Benign at k = 1 |
| 11e | [`../p11e_rekey_k8_benign/`](../p11e_rekey_k8_benign/) | 2 | Benign at k = 8 |

The benign scenario is MGPUSim's GEMM alone (Phase 8's recordings at each k). The attack scenario adds the attacker tenant on the board, as in Phase 9. Every k uses MGPUSim's own recording for that k, except attack at off, 64, 32 and 1, which share Phase 9a's stream (Phase 9 showed that this gives MGPUSim's matrices).

## One round on the board

```mermaid
flowchart LR
    PR["prime<br/>attacker refills<br/>its eviction sets"] --> V["victim events<br/>(MGPUSim recording)"]
    V --> DA{"alarm in an<br/>earlier round?"}
    DA -- "yes" --> DC["decoy installs<br/>hypervisor entries<br/>(45 sets, pid 3)"] --> PB
    DA -- "no" --> PB["probe<br/>attacker counts<br/>its lost entries"]
    PB --> DT["detector<br/>ch 0: victim fills<br/>ch 1: other tenant's accesses"]
    DT --> RK{"k rounds<br/>since last re-key?"}
    RK -- "yes" --> FL["new victim key<br/>+ FlushPID"] --> PR
    RK -- "no" --> PR
```

- **Prevent, always on.** The victim's key changes every k rounds, counted by the chip, and its old entries are flushed. The alarm never triggers a re-key: if a tenant could cause re-keys, an attacker could trip them on purpose ("re-keying storms") and slow its neighbour down.
- **Detect, always on.** One detector datapath (`rtl/live_det2.v`), shared in time between two channels, each with its own history: channel 0 scores the victim's per-set fills, channel 1 scores the other tenant's per-set TLB accesses, counted from its real prime and probe operations. Same rule as before: 0.15A + 0.20B + 0.35C + 0.30H ≥ 0.3906, with a 60-round warm-up for layer C. The alarm is channel 0 or channel 1.
- **Deceive, on alarm.** After the first alarm, the decoy unit of Phase 10 installs hypervisor entries (pid 3) in the 45 sets of the PoC's decoy site, at most 8 per set, before the attacker's probe in every following round. The attacker's prime evicts them again, so they are reinstalled each round.

## Results (board)

**Benign: no alarm, so the decoy never fires.** With the decoy off or at strength 1, every counter is the same and 0 decoy entries are installed. Re-keying is paid in every run, attack or not.

| k | Re-keys | Flushed | Victim walks | Run cycles | vs no re-key |
|---|---|---|---|---|---|
| off | 0 | 0 | 2,104 | 829,517 | — |
| 64 | 1 | 10 | 4,185 | 956,346 | +15.3 % |
| 32 | 2 | 20 | 6,266 | 1,082,585 | +30.5 % |
| **16** | 4 | 40 | 10,426 | 1,336,883 | **+61.2 %** |
| 8 | 9 | 89 | 18,738 | 1,851,666 | +123.2 % |
| 1 | 77 | 427 | 50,009 | 3,810,269 | +359.3 % |

Walks, re-keys and flushes equal MGPUSim's runs (as on the board in Phase 8).

**Attack: detected in round 1 at every k.**

| k | Re-keys | Alarms (victim ch / other ch) | Recoverable share (no decoy) | Decoy share ×0.5 / ×1 / ×2 | Victim entries lost to the decoy ×0.5 / ×1 / ×2 |
|---|---|---|---|---|---|
| off | 0 | 0 / 79 | 1 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 24 |
| 64 | 1 | 0 / 79 | 0.8244 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 38 |
| 32 | 2 | 0 / 79 | 0.3958 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 56 |
| **16** | 4 | 0 / 80 | **0.2365** | 93.3 / **96.2** / 98.1 % | 0 / 0 / 35 |
| 8 | 9 | 0 / 81 | 0.1529 | 93.2 / 96.2 / 98.0 % | 0 / 0 / 32 |
| 1 | 77 | 0 / 79 | 0.0562 | 93.2 / 96.2 / 98.1 % | 0 / 0 / 42 |

- **Detection does not depend on k.** The victim's own channel never alarms (0 in all 36 runs). The attacker's channel alarms in every round from round 1. No benign run alarms.
- **Prevention follows k.** With the decoy off, the board's probe matrices are identical to Phase 9's board matrices (and so to MGPUSim's), so the recoverable share is the same: from 1 with no re-keying down to 0.0562 at k = 1.
- **Deception on top, at every k.** Decoy share = (probe contention − probe contention without the decoy) / probe contention. For example at k = 16: 428 real gaps, and 11,330 in total with the decoy at strength 1. The decoy costs the victim no entries at strengths 0.5 and 1, and 24 to 56 at strength 2. Its work is 8 to 24 µs per round.
- **With the decoy, the recoverable share is not a protection measure.** 2 of the decoy's 45 sets (9 and 10) lie in the victim's home sets, so the attacker sees more contention there, all of it fake. That is why the share is given without the decoy.
- **Under attack the run time hardly changes with k** (3.74 to 3.85 million cycles): the attacker already evicts the victim every round, so the victim misses anyway.

## Controls

The switches are latched at KEY0. SW9..SW4 form the setting number `cfg` (the scripted tests set it over JTAG instead).

| Switch | Meaning |
|---|---|
| SW4 | Scenario: 0 benign (victim alone), 1 attack (attacker tenant on the board) |
| SW7:5 | k: 000 off · 001 k1 · 100 k8 · 101 k16 · 110 k32 · 111 k64. A setting that is not in this build ends at once with 0 rounds and LEDR9 on |
| SW9:8 | Decoy on alarm: 00 off · 01 strength 0.5 · 10 strength 1 · 11 strength 2 |
| SW3:0 | Counter on HEX: 0 mismatches, 1 rounds, 2 victim walks, 3 probe contention total, 4 re-keys, 5 flushed entries, 6 alarm rounds, 7 victim-channel alarms, 8 first alarm round, 9 attacker-channel alarms, A run cycles, B decoy entries installed, C victim entries evicted by the decoy, D cross-tenant evictions, E decoy-caused walks, F signature (low 24 bits) |

**KEY0** runs, **KEY1** clears. **LEDs:** R0 PASS, R1 running, R2 done, R3 alarm, R4 re-key + flush, R5 decoy armed, R6 attacker busy, R7 heartbeat, R8 decoy unit busy, R9 FAIL.

Each build's settings are listed in its `rom/cfgs.txt`.

**Built-in checks:** every recorded hit must hit (with the decoy armed, a recorded hit that misses counts as a decoy-caused walk instead); for the benign streams every set must also equal akita's; at the end 11 totals (walks, flushes, rounds, signature, probe total, cross-tenant evictions, decoy entries, victim entries evicted by the decoy, decoy-caused walks, and the alarms of both channels) must equal the model's.

## Files

| Path | What it is |
|---|---|
| `rtl/top_p11.v` | Phase 9's replay and attacker unit, plus the decoy unit, per-tenant access counters, the two-channel detector and the re-key timer; JTAG instance `P11` |
| `rtl/live_det2.v` | The live detector of Phases 7 to 9, time-shared between two channels with separate histories |
| `rtl/tlb_region.v` | Phase 10's TLB (with `evict_pid`) |
| `rtl/keyed_index.v`, `rtl/pt_walker.v`, `rtl/sdram_ctrl.v` | Byte-identical copies from Phase 9 |
| `tb/tb_p11.v`, `tb/sdram_model.v`, `run_sim.sh` | Testbench through KEY0, the switches and HEX; it writes `sim_probe_<cfg>.csv` |
| `rom/` | Event ROM, eviction sets, decoy tables and golden data. See [rom/README.md](rom/README.md) |
| `golden/` | The model's probe matrix and round records for every setting. See [golden/README.md](golden/README.md) |
| `tools/check_sim_p11.py`, `tools/check_board_p11.py` | Compare the simulation or the board readout with the model |
| `p11_response.qpf/.qsf/.sdc`, `compile_p11.bat` | Quartus project (named `p11_response` in every build), compile-only script |
| `run_tests_p11.bat`, `board_tests_p11.tcl`, `check_board_p11.bat` | Run this build's settings over JTAG, read back all counters, round records and probe matrices, then check them. They do not program the board |
| `logs/` | Simulation, compile and board logs. See [logs/README.md](logs/README.md) |

## Run

**Simulate** (Icarus Verilog 12, from a build folder, about 30 seconds per benign run and 2 to 3 minutes per attack run):

```sh
sh run_sim.sh +cfgs=0,1                      # no re-key: benign and attack, decoy off
python3 tools/check_sim_p11.py . sim.log     # "ALL OK (2 runs)"
```

**On the board:** compile, upload `output_files/p11_response.sof`, set the switches and press KEY0. With SW4 up and the other switches down (attack, no re-key, no decoy): mismatches `000000`, rounds `00004F` (79), victim walks `00C359` (50,009), probe contention `0001AB` (427), attacker-channel alarms (SW3:0 = 9) `00004F`, LEDR0 on.

**Scripted:** with the design on the board, run `run_tests_p11.bat`, then `check_board_p11.bat` (or `python3 tools/check_board_p11.py logs/board_results_p11.txt`), which ends with `ALL MATCH`.

## Builds

| Build | Events (NEV) | ALMs | RAM blocks | Setup slack | Hold slack |
|---|---|---|---|---|---|
| 11a | 57,886 (58,368) | 4,075 (13 %) | 374 / 397 | +1.274 ns | +0.121 ns |
| 11b | 59,948 (60,416) | 4,015 (13 %) | 390 / 397 | +1.372 ns | +0.118 ns |
| 11c | 57,260 (57,344) | 4,008 (12 %) | 370 / 397 | +1.074 ns | +0.118 ns |
| 11d | 50,165 (50,176) | 4,106 (13 %) | 334 / 397 | +0.675 ns | +0.117 ns |
| 11e | 18,823 (19,456) | 3,969 (12 %) | 190 / 397 | +0.453 ns | +0.117 ns |

All five: 0 critical warnings, 23 DSP blocks, 106 pins with the same assignments as Phases 8 to 10, 50 MHz met.

## Limits

- The attacker is present from round 1, as in MGPUSim's run, so detection in round 1 is by construction. A late-starting attack would need a recording made that way.
- With the decoy armed, the victim's replay is self-consistent but no longer MGPUSim's exact run, because the decoy changes the TLB the victim sees. Recorded hits that miss are counted as decoy-caused walks (1 in the k = 8 attack runs with the decoy).
- A and B of the detector stay host constants (A = 0, B = 0.530), as in Phases 7 to 10.
- The bit-exact model and the packer that made `rom/` and `golden/` are not in this folder, so the ROMs can be checked against the simulation and the board but not rebuilt here.
