# Phase 4b — Page Walks Timed on Real SDRAM (T6)

**Project:** GPU Malware Detection and Prevention for AI Systems
**Board:** Terasic DE1-SoC, Cyclone V 5CSEMA5F31C6, Quartus Prime Lite 25.1std
**Status:** ✅ simulation PASS · ✅ compiled · ✅ uploaded · ✅ **all 10 board tests PASS (read over JTAG)**

---

## 1. Why this phase

Phase 4 proved that re-key + flush behaves exactly like the simulator. But it only **counted** TLB misses: a miss cost no time, because nothing was fetched from memory. So the board could measure the flush time, but **not the time of the page walks**, which is the real cost of the defence.

The simulator doesn't measure it either. In MGPUSim every walk is a fixed number:

```go
// mgpusim/samples/runner/timingplatform.go
WithPageWalkingLatency(100)   // every page walk is assumed to take 100 cycles
```

**Goal of Phase 4b:** on every TLB miss, do a **real page-table walk in real DRAM** on the board, make the TLB **wait** for it, and **measure the time on the chip**.

| Question | Answer from this phase |
|---|---|
| How long does a real page walk take on hardware? | **Measured on the board: 50 cycles = 1.0 µs** at 50 MHz (4 dependent DRAM reads), max 56 when a refresh gets in the way |
| How much of the run time is page walks? | **74–82 %** of the run on this trace |
| What is the real slowdown from re-key + flush when walks are timed? | **Measured on the board: +10.85 % at k = 16**, +28.5 % at k = 8, +42.0 % at k = 4, +47.0 % at k = 1 (back-to-back trace, see Limitations) |
| Does the TLB still behave exactly like akita? | Yes: 0 mismatches, and walks = misses in every mode |

---

## 2. What was built

```
            ┌──────────── FPGA (Cyclone V) ─────────────────────────────┐
KEY0 ──►    │ trace ROM → key → keyed_index → TLB (Phase 4)             │
            │                                   │ miss                  │
            │                                   ▼                       │
            │                         pt_walker: 4 dependent reads ─────┼──► SDRAM controller ──► 64 MB SDRAM chip
            │                                   │ leaf checked          │        (real DRAM on the board)
            │   cycle counters: walk time, run time, flush time ───────►│ HEX / LEDs
            └───────────────────────────────────────────────────────────┘
```

### 2.1 Files

| File | What it does |
|---|---|
| `rtl/sdram_ctrl.v` | **New.** Controller for the board’s SDRAM chip (ISSI IS42S16320F, 64 MB, 16-bit). Power-up sequence, auto refresh, 32-bit read/write (burst of 2), every access opens and closes its row. |
| `rtl/pt_walker.v` | **New.** Writes the 4-level page tables into SDRAM, then walks them: 4 dependent reads per miss, and checks the final entry. |
| `rtl/top_p4b.v` | Phase 4 top + PLL + SDRAM + walker. The TLB **stalls** on every miss until the walk finishes. Walk and run timing counters, average by hardware division. |
| `rtl/tlb_region.v`, `rtl/keyed_index.v` | Unchanged from Phase 4. |
| `tb/sdram_model.v` | **New.** Behavioural SDRAM model for simulation, with datasheet timing checks and realistic pin delays. |
| `tb/tb_p4b.v`, `run_t6.sh` | T6 simulation: 6 runs, including 2 fault tests. |
| `p4b_walk_timing.qpf/.qsf/.sdc`, `compile_p4b.bat` | Quartus project: 106 pins (67 board + 39 SDRAM). |
| `vectors/` | Same trace, keys and akita totals as Phase 4. |
| `board_tests.tcl`, `board_run.bat` | **New.** Uploads the .sof, then runs all tests over the USB/JTAG cable and saves every counter to `logs/board_results.txt`. |

### 2.2 The SDRAM controller (`sdram_ctrl.v`)

- **Pins:** all 39 SDRAM pins (address, bank, command, 16 data, clock) taken from the DE1-SoC pin list and checked against a published DE1-SoC project file. All matched.
- **Clock:** a PLL makes two 50 MHz clocks: one for the logic, and one for the SDRAM chip **3 ns earlier** (306°). This gives the commands about 17 ns setup at the chip and puts the read data in the middle of its valid window.
- **Timing used (cycles of 20 ns, all rounded up):** row-to-column 2, precharge 2, refresh 5, write recovery 2, CAS latency 3, a refresh every 380 cycles (7.6 µs), 200 µs power-up wait.
- **Closed page:** every access opens its row and closes it (auto-precharge). A page walk's reads are scattered, so each one pays the full DRAM row cost, like a real walk.
- **SW8:** captures read data one cycle later, a fallback that can be chosen on the board without recompiling.

### 2.3 The page tables and the walker (`pt_walker.v`)

A 4-level radix page table for each tenant, over the 64 KB pages of the trace:

| Level | VA bits | Entries used | Points to |
|---|---|---|---|
| L0 | VA[46:38] | 1 (index 448) | the L1 table |
| L1 | VA[37:29] | 8 | 8 L2 tables |
| L2 | VA[28:20] | 512 per table | one L3 table per 1 MB region (4,096 per tenant) |
| L3 | VA[19:16] | 16 per table | the leaf for each 64 KB page |

- **Each entry is 32 bits:** `{valid, level tag, next table address or leaf}`.
- **Init** writes **139,282 entries** into SDRAM (both tenants, all regions the trace can reach). It runs once, or again only if SW7 changes. Init takes 1,411,393 cycles = 28.2 ms.
- **Walk:** read L0 → follow the pointer it **read** → L1 → L2 → L3. Each read depends on the previous one, as in a real walker. The leaf found must equal the leaf that belongs to (tenant, VA); otherwise it is a **walk error**.

### 2.4 The board top (`top_p4b.v`)

- Same as Phase 4: trace, keyed index, TLB, re-key every k rounds, FlushPID, and the per-access comparison with akita.
- **New:** on a miss the TLB **stops** and starts a walk. The next access starts only when the walk is done, so every walk adds its real time to the run.
- **New counters (all in 20 ns cycles):** walks, walk errors, average/min/max walk cycles, total walk cycles, run cycles (walks and flushes included), page-table init cycles.

### Controls

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | start / clear |
| SW6:4 | rotation: `000` off · `001` k=1 · `010` k=2 · `011` k=4 · `100` k=8 · `101` k=16 |
| SW9 | fault: re-key without flush (TLB mismatches must appear) |
| SW7 | fault: tenant-2 leaves written wrong (walk errors must appear) |
| SW8 | SDRAM read capture one cycle later (normally down) |
| SW3:0 → HEX | 0 mismatches · 1 hits · 2 misses · 3 victim misses · **4 walks · 5 walk errors · 6 avg walk · 7 min walk · 8 max walk · 9 run cycles · A walk cycles** · B flush cycles · C re-keys · D flushed · E cross-tenant · F page-table init cycles |
| LEDs | LEDR0 PASS · LEDR4 walking · LEDR5 writing page tables · LEDR6 fault on · LEDR9 FAIL |

### 2.5 Reading the results over JTAG

The HEX displays are hard to read for 16 counters × 10 runs, so the design also has an **In-System Sources & Probes** block (`altsource_probe`, instance `P4B`):
- **9 sources:** the host PC sets them over the USB-Blaster cable. They act like the switches and KEY0: remote mode, start, clear, rotation k, no-flush fault, bad-leaf fault, late capture.
- **400 probe bits:** the host PC reads them. They hold all 16 counters (24 bits each), a run counter and the PASS/FAIL flags.
- **`board_run.bat`** programs the board with `quartus_pgm`, then runs `board_tests.tcl` with `quartus_stp`. For each test it sets the sources, presses start, waits for the run to finish and saves the raw probe value. **Every number in Section 4.4 was counted by the FPGA and read back from it**; nothing was typed by hand.
- **Cost:** +298 ALMs and +566 registers (the JTAG hub and the probe registers). Timing still met: +1.20 ns.

---

## 3. How it was verified (before the board)

Simulation (Icarus Verilog) with a **behavioural model of the SDRAM chip** (`tb/sdram_model.v`):
- **Pin delays like the board:** clock and commands arrive 4 ns late, read data 1 ns late.
- **Read data only valid in its real window:** from 5.4 ns after one clock edge to 2.7 ns after the next, and X (unknown) outside it. A wrong capture cycle shows up as walk errors.
- **Every command checked against the timing rules:** row open before read/write, row-to-column delay, precharge time, refresh interval, mode register.

**A bug the model caught:** the walker's request could arrive in the same cycle a refresh became due, and the controller served the refresh and **dropped** the request. Page-table init stopped after one write. **Fix:** the controller now holds a request until it is served (`pend` register).

---

## 4. Results

### 4.1 T6 simulation: PASS

| Run | TLB mismatches | Misses | Walks | Walk errors | Walk avg / min / max (cycles) | Run cycles | Walk cycles | Flush cycles |
|---|---|---|---|---|---|---|---|---|
| k off | **0** | 13,185 | 13,185 | **0** | 50 / 50 / 56 | 895,908 | 666,532 | 0 |
| k = 16 | **0** | 15,094 | 15,094 | **0** | 50 / 50 / 56 | 993,141 | 763,251 | 514 |
| k = 4 | **0** | 20,553 | 20,553 | **0** | 50 / 50 / 56 | 1,272,510 | 1,039,536 | 3,598 |
| k = 1 | **0** | 21,195 | 21,195 | **0** | 50 / 50 / 56 | 1,317,204 | 1,071,894 | 15,934 |
| k = 16, no flush (SW9) | **289** | 15,095 | 15,095 | 0 | 50 / 50 / 56 | 992,720 | 763,344 | 0 |
| wrong leaves (SW7) | 0 | 13,185 | 13,185 | **9,776** | 50 / 50 / 56 | 896,108 | 666,732 | 0 |

- Hits, misses, victim misses, flushed entries, re-keys and cross-tenant evictions all equal **akita's totals** (same as Phase 4).
- **Walks = misses** in every run: every miss triggered exactly one walk.
- **SW7 gives exactly 9,776 walk errors**, which is exactly tenant 2's miss count. Every bad leaf was caught, and no good one was flagged.
- **SDRAM model:** 671,792 activates, 393,228 reads, 278,564 writes, 24,200 refreshes, **0 timing violations**.

### 4.2 What the timing shows

| k | Run time | Slowdown vs off | Share of run spent in walks |
|---|---|---|---|
| off | 17.92 ms | — | 74.4 % |
| 16 | 19.86 ms | **+10.9 %** | 76.9 % |
| 4 | 25.45 ms | +42.0 % | 81.7 % |
| 1 | 26.34 ms | +47.0 % | 81.4 % |

- **One walk = 50 cycles = 1.0 µs.** That's 4 DRAM reads of about 12.5 cycles each (open the row, read, receive 2 words, close the row). A refresh in the middle adds up to 6 cycles (max 56).
- **The flush is still small:** 514 cycles (10.3 µs) at k = 16, about 0.05 % of the run. Almost all of the slowdown comes from the **extra walks** after each flush, not from the flush itself.

### 4.4 Board results (DE1-SoC): measured on the chip ✅

10 tests run over JTAG, raw values in `logs/board_results.txt`:

| Test | TLB mismatches | Hits | Misses | Walks | Walk errors | Walk avg / min / max | Run cycles | Walk cycles | Flush cycles | Re-keys | Flushed | Cross-tenant | Result |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| k off | **0** | 19,583 | 13,185 | 13,185 | **0** | 50 / 50 / 56 | 896,078 | 666,702 | 0 | 0 | 0 | 108 | PASS |
| k = 16 | **0** | 17,674 | 15,094 | 15,094 | **0** | 50 / 50 / 56 | 993,265 | 763,375 | 514 | 1 | 150 | 125 | PASS |
| k = 8 | **0** | 14,554 | 18,214 | 18,214 | **0** | 50 / 50 / 56 | 1,151,860 | 920,942 | 1,542 | 3 | 446 | 151 | PASS |
| k = 4 | **0** | 12,215 | 20,553 | 20,553 | **0** | 50 / 50 / 56 | 1,272,729 | 1,039,755 | 3,598 | 7 | 974 | 322 | PASS |
| k = 2 | **0** | 11,543 | 21,225 | 21,225 | **0** | 50 / 50 / 56 | 1,310,716 | 1,073,630 | 7,710 | 15 | 1,998 | 565 | PASS |
| k = 1 | **0** | 11,573 | 21,195 | 21,195 | **0** | 50 / 50 / 56 | 1,317,249 | 1,071,939 | 15,934 | 31 | 2,133 | 807 | PASS |
| k = 16, no flush (fault) | **289** | 17,673 | 15,095 | 15,095 | 0 | 50 / 50 / 56 | 992,590 | 763,214 | 0 | 1 | 0 | 291 | caught ✓ |
| late capture (fault) | 0 | 19,583 | 13,185 | 13,185 | **13,185** | 28 / 28 / 34 | 601,821 | 372,445 | 0 | 0 | 0 | 108 | caught ✓ |
| wrong leaves (fault) | 0 | 19,583 | 13,185 | 13,185 | **9,776** | 50 / 50 / 56 | 896,038 | 666,662 | 0 | 0 | 0 | 108 | caught ✓ |
| k off again | **0** | 19,583 | 13,185 | 13,185 | **0** | 50 / 50 / 56 | 895,954 | 666,578 | 0 | 0 | 0 | 108 | PASS |

Page-table init (first run, and again after the wrong-leaf test): **1,411,389 cycles = 28.2 ms** on the board.

**What the board proves:**
- **The TLB on the chip equals akita** for every k: hits, misses, flushed entries, re-keys and cross-tenant evictions all match `rekey_totals.csv` exactly. Every miss caused exactly one walk, with **0 walk errors**.
- **A real page walk on this board takes 50 cycles = 1.0 µs**, at most 56 cycles (1.12 µs) when it meets a DRAM refresh. Measured on the chip, not assumed.
- **The SDRAM read timing is right, and the checker would catch it if it weren't.** Capturing the data one cycle late (SW8) breaks **every** walk (13,185 errors), and each walk stops at its first, wrong pointer (28 cycles). The normal setting gives 0 errors.
- **Every bad page-table entry is caught:** 9,776 walk errors = exactly tenant 2's misses. The next run rewrote the tables and was back to 0.
- **Removing the flush is caught:** 289 TLB mismatches, cross-tenant evictions 125 → 291.

**Board vs simulation:**

| k | Run cycles, simulation | Run cycles, board | Difference |
|---|---|---|---|
| off | 895,908 | 896,078 | +170 (0.02 %) |
| 16 | 993,141 | 993,265 | +124 (0.01 %) |
| 4 | 1,272,510 | 1,272,729 | +219 (0.02 %) |
| 1 | 1,317,204 | 1,317,249 | +45 (0.003 %) |

All the TLB and walk **counts** are identical. The cycle totals differ by at most 0.02 %, because the SDRAM refresh timer starts at power-up, so refreshes land on slightly different walks than in simulation. **The board numbers are the measurement.**

**Measured slowdown from re-key + flush (board):**

| k | Run time | Slowdown vs off | Extra walks vs off | Flush time |
|---|---|---|---|---|
| off | 17.92 ms | — | — | 0 |
| 16 | 19.87 ms | **+10.85 %** | +1,909 (+14.5 %) | 10.3 µs |
| 8 | 23.04 ms | +28.5 % | +5,029 (+38.1 %) | 30.8 µs |
| 4 | 25.45 ms | +42.0 % | +7,368 (+55.9 %) | 72.0 µs |
| 2 | 26.21 ms | +46.3 % | +8,040 (+61.0 %) | 154 µs |
| 1 | 26.34 ms | +47.0 % | +8,010 (+60.8 %) | 319 µs |

### 4.3 Compile (Quartus)

| Item | Value |
|---|---|
| Errors | **0** |
| Logic | 2,202 / 32,070 ALMs (7 %), 1,976 registers, with the JTAG readout (1,904 ALMs without it) |
| On-chip memory | 2,197,504 bits (54 %), 266 / 397 M10K (unchanged from Phase 4) |
| Pins | **106 / 457**: all checked against the .pin report, **0 mismatches** |
| PLL | logic clock 50 MHz at 0°; SDRAM clock 50 MHz at **306° (= 3 ns earlier)** |
| Timing @ 50 MHz | setup slack **+1.20 ns** worst corner, hold +0.119 ns: met at all corners (JTAG clock also met) |
| Compile time | 4 min 25 s |

The warnings are expected: PLL reset pin not used, KEY2/3 unused, CKE/DQM tied to constants, and one ignored fast-register setting on DRAM_CS_N (that pin is a constant 0).

---

## 5. Values to read on the HEX displays (manual check)

Set **SW9 = 0, SW7 = 0, SW8 = 0**, choose k with SW6:4, press **KEY0**. The first run also writes the page tables (LEDR5, about 28 ms).

| SW3:0 | Value | k off | k = 16 | k = 4 | k = 1 |
|---|---|---|---|---|---|
| 0 | mismatches | `000000` | `000000` | `000000` | `000000` |
| 4 | walks | `003381` | `003AF6` | `005049` | `0052CB` |
| 5 | walk errors | `000000` | `000000` | `000000` | `000000` |
| 6 | avg walk cycles | `000032` (50) | `000032` | `000032` | `000032` |
| 8 | max walk cycles | `000038` (56) | `000038` | `000038` | `000038` |
| 9 | run cycles | ≈ `0DABA4` | ≈ `0F2775` | ≈ `136ABE` | ≈ `141954` |
| A | walk cycles | ≈ `0A2BA4` | ≈ `0BA573` | ≈ `0FDCB0` | ≈ `105B16` |

**Fault checks:** SW7 up should give walk errors `002630` (9,776). SW9 up with k = 16 should give mismatches `000121` (289).

**"≈" means:** the TLB counts (mismatches, walks, errors) must match exactly. Run and walk cycles can differ by a few hundred cycles on the board, because the SDRAM refresh timer starts at power-up, so refreshes fall at different moments than in simulation. **Those board numbers are the real measurement.**

**If walk errors are not 0** with SW7 down: try **SW8 up** (read data captured one cycle later) and press KEY0 again. This adjusts for the real delays on the board's wires without recompiling.

### How to upload when the board is connected
1. Connect USB-Blaster II and 12 V power, switch the board on.
2. Quartus → open `p4b_walk_timing.qpf` → Tools → Programmer → Hardware Setup = **DE-SoC [USB-1]**.
3. Auto Detect → choose **5CSEMA5** → select that row → Change File → `output_files/p4b_walk_timing.sof` → tick Program/Configure → Start.

---

## 6. Comparison with MGPUSim

| | MGPUSim (Phase Two) | FPGA (Phase 4b) |
|---|---|---|
| Page walk | **assumed**: fixed 100 GPU cycles | **measured**: 4 real DRAM reads, 50 FPGA cycles (1.0 µs) |
| Walk-time variation | none | yes: 50–56 cycles (refresh collisions) |
| Slowdown at k = 16 | +1.07 % simulated time (+396 % walks) | +10.9 % run time (+14.5 % walks) |

**Why the slowdowns differ:**
- **No compute between accesses.** The FPGA trace runs translations back to back. A real GPU spends most of its time computing between translations, so the same extra walks are a much smaller share of the total. That's why MGPUSim shows +1.07 % while the board shows +10.9 %.
- **Different workloads.** Phase Two used a 1024³ GEMM victim over long rounds; this trace has 32 short rounds.
- **Different hardware.** A GPU runs at about 1.4 GHz with HBM memory. The board runs at 50 MHz with SDRAM. Compare cycles and percentages, not microseconds.

**Next step to close the gap:** export the victim's real translation stream **with its time gaps** from MGPUSim and replay it on this design. The board then measures a slowdown that can be compared directly with +1.07 %.

---

## 7. Limitations

- **SDRAM pin timing** is set up by design (PLL shift, registers in the I/O cells) and checked in simulation with modelled delays. Quartus doesn't time those pins (they are declared false paths). SW8 is the fallback if the board's real delays differ.
- **Fixed page tables:** the tables are written once and never change during a run; a real OS would change them over time.
- **No page-walk cache:** each walk always does all 4 reads. Real GPUs cache upper levels, which makes some walks shorter.
- **Back-to-back trace:** see Section 6. The overhead % is an upper bound until the timed MGPUSim trace is added.

---

## 8. ملخص بالعربي

**ليش هاي المرحلة؟** بالمرحلة الرابعة البورد كان **يعدّ** الـ miss بس، بدون ما يروح يجيب الترجمة من الذاكرة، فما كان في وقت للـ page walk. والمحاكي MGPUSim نفسه **بيفترض** إنه كل walk بياخذ 100 دورة، ما بيقيسها. فبهاي المرحلة خلّينا البورد يعمل walk **حقيقي** بالذاكرة ويقيس وقته.

**شو بنينا؟**
- **متحكّم (controller)** لذاكرة SDRAM اللي على البورد (64 ميغا). بيشغّلها، وبيعملها refresh، وبيقرأ ويكتب فيها.
- **جدول صفحات (page table) من 4 مستويات** بنكتبه بالذاكرة: 139,282 مدخل.
- **Walker** بيقرأ المستويات الأربعة ورا بعض. كل قراءة بتعتمد على اللي قبلها، زي الـ GPU الحقيقي. وبالآخر بيتأكد إنه الجواب صح.
- **الـ TLB بيوقف ويستنى** لحد ما يخلص الـ walk. فوقت الـ walk الحقيقي بينضاف لوقت التشغيل، والشريحة نفسها بتعدّ الدورات.

**تشبيه:** قبل كنا نقول "إذا الملف مش بالدرج، بنجيبه"، بس ما كنا نروح فعلًا. هلّق صرنا نروح على **الأرشيف** (الـ SDRAM)، نفتح 4 خزائن ورا بعض لحد ما نلاقي الورقة، ونحسب قديش أخدت الرحلة.

**النتائج بالمحاكاة:**
- **كل walk بياخذ 50 دورة = 1 ميكروثانية** (4 قراءات من الذاكرة). وبيوصل لـ 56 دورة إذا صادف refresh.
- **صفر أخطاء**، وعدد الـ walks = عدد الـ misses بكل الحالات.
- لما خرّبنا المداخل عن قصد (SW7)، طلع **9,776 خطأ بالزبط**، وهو نفس عدد الـ misses تبع البرنامج الثاني. يعني الفاحص لقط كل غلط.
- **التأخير الحقيقي من تغيير المفتاح:** +10.9% لما k = 16، ولحد +47% لما k = 1. ومعظمه من الـ walks الزيادة بعد المسح، مش من المسح نفسه.

**ليش الرقم أكبر من +1.07% تبع المحاكي؟** لأنه طلباتنا ورا بعض بدون حسابات بالنص. الـ GPU الحقيقي بيقضي معظم وقته بالحسابات، فنفس الـ walks الزيادة بتكون نسبة أصغر من الوقت الكلي. الخطوة الجاية: نصدّر من MGPUSim الطلبات الحقيقية مع الأوقات اللي بينها، ونشغّلها على البورد.

**النتائج على البورد الحقيقي (19 نوفمبر):** نزّلنا التصميم وشغّلنا 10 اختبارات، وقرأنا كل العدّادات من الشريحة مباشرة عن طريق كيبل الـ USB (JTAG)، بدون ما حدا يقرأ الشاشات.
- **كل walk على البورد أخد 50 دورة = 1 ميكروثانية** (والأقصى 56)، نفس المحاكاة بالزبط.
- **صفر أخطاء** و**صفر اختلاف** عن المحاكي MGPUSim بكل قيم k.
- **التأخير المقاس على البورد:** +10.85% لما k = 16، و +47% لما k = 1.
- **اختبارات الأعطال كلها انمسكت:** بدون مسح طلع 289 اختلاف، والمداخل الغلط طلعت 9,776 خطأ بالزبط. ولما خلّينا القراءة من الذاكرة تتأخر دورة واحدة، كل الـ walks فشلت (13,185). هاد بيثبت إنه التوقيت الطبيعي هو الصح، وإنه الفاحص بيلقط أي غلط.
- **الفرق بين البورد والمحاكاة بعدد الدورات الكلي ≤ 0.02%**، والسبب توقيت الـ refresh بالذاكرة. أرقام البورد هي القياس الحقيقي.
