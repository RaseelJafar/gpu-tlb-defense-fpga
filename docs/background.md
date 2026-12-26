# Background: the attack, the defence, and why an FPGA

This page is for readers who are new to the project. It explains the ideas you need to follow the rest of the documentation. No hardware knowledge is assumed beyond "a processor translates addresses".

## 1. The TLB and why it leaks

A GPU, like a CPU, translates every **virtual address** a program uses into a **physical address**. The translations live in page tables in memory, and reading them (a **page walk**) is slow. So the GPU keeps recent translations in a small cache called the **TLB** (translation lookaside buffer).

The last-level TLB studied here has **256 sets × 8 ways**. An address is hashed to one set; inside the set, up to 8 translations can live. When a 9th one arrives, the **least recently used (LRU)** one is evicted.

When a GPU is shared by several virtual machines (time-sliced vGPU), they all use **the same** last-level TLB. That makes the TLB a shared resource, and shared resources leak.

> **Analogy:** the TLB is a cabinet with 256 drawers, and each drawer holds 8 files. Each file is one 1 MB region of memory of one program, and holds 16 sheets (64 KB pages). If a file is there: hit. If it is missing and the drawer is full, the file nobody opened for the longest time is thrown out (LRU).

## 2. The attack: Prime+Probe on the TLB

The reference attack (Jin, Guo and Zhang, NDSS 2026) works like this:

1. **Prime:** the attacker fills chosen TLB sets with its own translations.
2. **Wait:** the victim (another VM) runs for its time slice.
3. **Probe:** the attacker checks which of its translations were evicted. A set where it lost entries is a set the victim used.

Repeating this every time slice gives the attacker a picture of the victim's memory activity, enough to recognise which website or model the victim is running (about 91 % accuracy in the paper).

The attack depends on one thing: **the attacker knows which addresses map to which set**. On the real GPU that mapping is a fixed, published hash.

## 3. Our defence: Detect → Deceive → Prevent

| Pillar | Idea | Where it is on the FPGA |
|---|---|---|
| **Detect** | Score each round with four layers and fuse them: A provenance, B macro anomaly (IsolationForest), C time-slice rhythm (a DFT at the slice frequency), H honeypot "dark" sets that no benign program touches. Alarm if the fused score ≥ 0.3906 | Phase 5 (C, H and fusion on chip; A and B from host data); live in Phases 7 to 9, and on both tenants in Phase 11 |
| **Deceive** | After an alarm, feed the attacker a decoy footprint | Phase 10 (the PoC's decoy as real TLB entries), armed by the live alarm in Phase 11 |
| **Prevent** | Replace the published set hash with a **keyed** one, and change the key every k rounds (**re-key**), flushing the victim's old entries | Phases 1 to 4b, and live with the detector and real workloads in Phases 7 to 9 and 11 |

### The keyed set index

The set of an address comes from its 1 MB region number, VA[46:20] (27 bits):

```
set[r] = parity( VA[46:20] AND row[r] )    for r = 0..7    (8 secret rows of 27 bits)
set    = set XOR offset                                    (8-bit secret offset)
```

With the published rows (key 0) anyone can compute the set. With secret rows and offset, the attacker does not know which of its addresses collide with the victim's, so it cannot build eviction sets.

### Re-key and flush

A fixed secret key can still be learned by collecting collisions. So every **k rounds** the hypervisor gives the victim a **new key** and runs **FlushPID** to drop all the victim's entries. Without the flush, old entries would sit in the sets chosen by the old key, waste space, and keep showing the old mapping. The price is that the victim's next accesses miss and need page walks. Smaller k gives stronger protection and more walks.

## 4. The three evaluation vehicles

The same design is evaluated on three vehicles of increasing fidelity. Each one is checked against the one before it.

| Vehicle | What it is | What it can and cannot show |
|---|---|---|
| Behavioural model (BEH), Python | A calibrated software model of the A10 TLB with the full defence | All three pillars end to end; no real hardware timing |
| Architectural model (ARCH), MGPUSim / Akita | A cycle-level GPU simulator with a faithful last-level TLB, a translation-level attacker and live re-keying | Architectural behaviour in a real GPU model; page walks are a fixed 100 cycles |
| FPGA prototype (FPGA), this repository | The TLB, keyed index, re-key, flush, page walker and detector as real digital logic | That the mechanisms are buildable, their exact cost in logic and memory, and real timing of flushes, walks and detector decisions |

## 5. Why build it on an FPGA

A simulator can only assume what hardware costs. The FPGA answers questions a simulator cannot:

- **Is it buildable?** The keyed index, the TLB with true LRU, the flush and the detector all fit and meet timing at 50 MHz.
- **What does it cost?** Exact LUTs, registers, memory blocks and clock speed for fixed vs keyed index.
- **How long does it take?** A flush measured at 10.3 µs, a page walk on real DRAM at 1.0 µs, a detector decision at 7.3 µs on average.
- **Is the model faithful?** Because every phase is checked access by access against akita, the hardware and the simulator are known to agree.

## Where to go next

- The words used across the docs: [glossary.md](glossary.md)
- How the hardware is put together: [architecture.md](architecture.md)
- All results: [results.md](results.md)
