# Glossary

| Term | Meaning |
|---|---|
| **ALM** | Adaptive Logic Module, the basic logic cell of Cyclone V. The 5CSEMA5 has 32,070 |
| **Akita** | The simulation engine under MGPUSim. Our TLB changes live in `akita/mem/vm/tlb` |
| **BEH / ARCH / FPGA** | The three evaluation vehicles: the behavioural model in Python (BEH, the PoC), the architectural model in MGPUSim and Akita (ARCH), and the FPGA prototype in this repository (FPGA) |
| **Affine key** | Key rows **plus** an 8-bit offset XORed onto the set. Without the offset (linear key), region 0 always maps to set 0 |
| **Cross-tenant eviction** | A miss that evicts a valid entry of the *other* tenant. This contention is what Prime+Probe observes |
| **Two-channel detector** | Phase 11's `live_det2`: one detector shared in time by two channels, channel 0 scoring the victim's fills and channel 1 the other tenant's TLB accesses; the alarm is either channel |
| **Decoy share** | In Phase 11, the part of the attacker's probe contention made by decoy entries: (contention − contention without the decoy) / contention |
| **Re-keying storm** | An attack on an alarm-driven re-key: a tenant trips the alarm on purpose to force re-keys and slow its neighbour down. Phase 11 avoids it by re-keying on a fixed round count only |
| **Decoy** | Hypervisor-owned TLB entries (Phase 10, pid 3) installed after an alarm so that the attacker's fingerprint looks like another website, the decoy site |
| **Audit AUC** | How well the PoC's discriminator separates deceived fingerprints from real ones of the decoy site: 0.5 = indistinguishable, 1 = always spotted |
| **Dark sets / honeypot** | 8 TLB sets (26, 43, 66, 95, 234, 243, 244, 247) that benign programs are steered away from. Activity there points to an attacker |
| **DE1-SoC** | Terasic development board with an Intel Cyclone V SoC FPGA |
| **Fill matrix** | Victim fills per round and per set (rounds × 256). MGPUSim writes it as `k*_matrix.csv`; Phases 7 and 8 count it on the board |
| **Epoch** | The period between two re-keys. Epoch e uses key `keyedMap(splitmix(1234, e))`; epoch 0 is the published map |
| **FlushPID** | Drop every TLB entry of one tenant (process id) |
| **Fused score** | 0.15·A + 0.20·B + 0.35·C + 0.30·H; alarm at ≥ 0.3906 |
| **Golden data** | Expected results produced by the simulator or the PoC, used to check the hardware |
| **GF(2)** | Arithmetic with bits, where addition is XOR. The set index is a GF(2) matrix-vector product |
| **JTAG Sources & Probes** | Intel IP that lets a host PC set signals and read signals inside the FPGA over the USB-Blaster cable |
| **k** | Re-key period in rounds. k = 16 means a new victim key every 16 rounds |
| **Layer A / B / C / H** | Detector layers: provenance, macro anomaly (IsolationForest), slice rhythm (DFT), honeypot |
| **LRU** | Least recently used: the replacement policy that evicts the entry unused for the longest time |
| **M10K** | 10-kbit on-chip memory block. The 5CSEMA5 has 397 |
| **MGPUSim** | Cycle-level GPU simulator (AMD GCN3) used for the architectural evaluation |
| **Negative control** | A test that must fail, used to show the checker is honest (here: fault switches) |
| **Page walk** | Reading the page tables to translate an address after a TLB miss |
| **PoC** | The Python proof of concept (`PoC-Graduation-Project`), which is the behavioural model, BEH |
| **Probe contention matrix** | The attacker's view in Phase 9 and MGPUSim: per round and per set, how many of its 8 primed regions the victim evicted |
| **Recoverable share** | The part of the attacker's probe contention that still falls in the sets it linked to the victim with no re-keying, relative to that no-re-key value (MGPUSim's measure, Phase 9) |
| **Prime+Probe** | Side-channel attack: fill a set, let the victim run, check what was evicted |
| **Published map** | The fixed, public set hash (key 0); row r takes VA bits 20+r, 28+r, 36+r, 44+r |
| **Q24** | Fixed-point format with 24 fraction bits (value × 2²⁴) |
| **Region TLB** | A TLB whose ways each hold a 1 MB region with 16 sub-entries for its 64 KB pages |
| **Replay (Phase 8)** | Playing back MGPUSim's recorded TLB events on the board, in GPU time. *Exact* replays MGPUSim's run for that k; *what-if* replays the static run and lets the board re-key |
| **Round** | One time slice. In Phases 4 and 4b, 1,024 trace accesses; in Phase 8, 177,984 GPU cycles of the GEMM |
| **`.sof` / `.jic`** | Quartus bitstreams: `.sof` loads over JTAG and is lost at power-off; `.jic` programs the configuration flash (EPCS128 on the DE1-SoC), so the design starts at power-on (Phase 12) |
| **Sub-fill** | A miss where the region is already resident and only the 64 KB sub-entry is filled; nothing is evicted |
| **Signature** | A rotate-XOR of every output of a run, a fingerprint used to compare runs |
| **Steered view** | A benign trace with the dark sets zeroed, as the deception/steering layer would leave it |
| **TLB** | Translation lookaside buffer, the cache of address translations |
| **Victim** | The protected tenant, PID 1 in Phases 4 and 4b |
