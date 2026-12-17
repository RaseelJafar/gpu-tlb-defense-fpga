# Phase 4 — Live Re-key + FlushPID on the DE1-SoC (T5)

**Project:** GPU Malware Detection and Prevention for AI Systems
**Board:** Terasic DE1-SoC, Cyclone V 5CSEMA5F31C6, Quartus Prime Lite 25.1std
**Status:** ✅ simulation PASS · ✅ compiled · ✅ uploaded · ✅ board readings confirmed (all match Section 6.3)

---

## 1. Goal of this phase

Phase 3 built the shared TLB. Phase 4 adds the **prevention** part of our defence, exactly as in the Phase Two simulation (`samples/liverekey`):

> Every **k rounds**, the hypervisor gives the protected tenant (victim) a **new secret key** and **flushes all of its TLB entries**.

| Question | Answer from this phase |
|---|---|
| Does the hardware re-key + flush behave **exactly** like the simulator? | Yes: 0 mismatches for k = off, 1, 2, 4, 8, 16 |
| How long does one flush take in hardware? | **514 cycles = 10.3 µs** at 50 MHz (256 sets × 2 cycles) |
| What does rotation cost the victim? | More page walks (cold misses): **+56 %** at k = 16, up to **+235 %** at k = 1 |
| Is the flush really necessary? | Yes. Re-keying **without** flushing leaves stale entries, gives wrong behaviour, and doubles cross-tenant evictions |

---

## 2. Background: why re-key, and why flush

- **Re-key.** A secret key alone can eventually be learned: the attacker collects enough collisions and solves the matrix. Changing the key every k rounds means any eviction set the attacker has found **stops working** after the next rotation.
- **Flush.** After a re-key, the victim's old entries sit in the sets chosen by the **old** key. The new key never looks there, so they're useless. They also still **occupy space**, and they still show the **old mapping** to anyone who probes those sets. FlushPID removes them.
- **Cost.** Right after a flush the victim's entries are gone, so its next accesses miss and need **page walks** (cold start). This is the overhead measured in Phase Two (k = 16 gave +396 % walks there).

### How akita does it (and our hardware copies it)

| Step | Simulator (`samples/liverekey` + `keyed.go`) | Hardware (`top_p4.v` + `tlb_region.v`) |
|---|---|---|
| When | after every k-th full round | before the first access of round r, when r mod k = 0 |
| New key | `RekeyPID(victim, splitmix(1234, epoch))` | epoch register +1 → victim reads `epoch_keys[epoch]` |
| Flush | `FlushPID(victim)`: every way of the victim, way 0→7, `Invalidate` | scan 256 sets; drop ways with `valid && pid == victim` |
| Invalidated way | content cleared, moved to the **LRU end** (`moveToLRU`) | same: new LRU order = dropped ways (descending), then the others in old order |
| Other tenant | stays on the published map | key 0 (published) |

---

## 3. Files

| File | What it does |
|---|---|
| `rtl/tlb_region.v` | Phase 3 TLB **plus a FLUSH operation**: 2 cycles per set (read, drop and write back), counts the ways dropped. |
| `rtl/top_p4.v` | Board top: round counter, re-key decision, epoch key register, flush control, per-access comparison with akita, 12 counters. |
| `rtl/keyed_index.v` | Unchanged since Phase 1. |
| `tools/export_rekey_test.go` | Go test in akita: same trace as Phase 3, run through akita's **real** `RegionSet`, `keyedMap` and `Invalidate` for 6 rotation periods. |
| `tools/pack_rekey.py` | Packs the golden data into `rekey_trace.hex` (64-bit words) and `epoch_keys.hex`. |
| `vectors/epoch_keys.csv/.hex` | 32 keys: epoch 0 = published map, epoch e = `keyedMap(splitmix(1234, e))`. |
| `vectors/rekey_trace.csv/.hex` | Per access: pid, VA, and akita's outcome for each of the 6 modes. |
| `vectors/rekey_totals.csv`, `flush_log.csv` | akita's totals per k, and the size of every flush. |
| `tb/tb_p4.v`, `run_t5.sh` | T5 simulation: 6 modes + 2 fault runs + 1 repeat. |
| `p4_rekey_flush.qpf/.qsf/.sdc`, `compile_p4.bat` | Quartus project (same 67 pins) and compile-only script. |

---

## 4. How the hardware works

```
KEY0 → clear TLB → for each access i = 0 .. 32,767:
  CHK    if rotation on, i is the start of round r (i mod 1024 = 0, i > 0) and r mod k = 0:
             epoch ← epoch + 1            (victim switches to epoch_keys[epoch])
             FLUSH victim: 256 sets × (read → drop victim ways → fix LRU → write)   [skipped if SW9]
  FETCH  read trace word       KEY   victim → epoch key, other → published
  IDX    keyed_index → set     REQ/WAIT  TLB access (Phase 3 logic)
         compare {hit, subfill, evict, cross} with akita's bits for this k → counters
```

- **One round** = one 1,024-access time slice (the two tenants alternate), so the trace has 32 rounds.
- **k is a power of two**, so "r mod k = 0" is just an AND with k−1 on the round number.
- **Fault injection (SW9):** re-key **without** flush. The checker must report mismatches.

### Controls

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | start (clears TLB first) / clear results |
| SW6:4 | rotation period: `000` off · `001` k=1 · `010` k=2 · `011` k=4 · `100` k=8 · `101` k=16 |
| SW9 | fault: re-key without flush (LEDR6 on) |
| SW3:0 → HEX5..0 | 0 mismatches · 1 hits · 2 misses · 3 **victim misses (walks)** · 4 other misses · 5 valid evictions · 6 cross-tenant evictions · 7 **flushed entries** · 8 **re-keys** · 9 cycles · A **flush cycles** · B accesses checked · C epoch |
| LEDs | LEDR0 PASS · LEDR1 running · LEDR2 done · LEDR3 flushing · LEDR8 rotation on · LEDR9 FAIL |

---

## 5. Golden check: same as the simulator?

The first row (k off) reproduces Phase 3 exactly (19,583 hits, 108 cross-tenant evictions). Each flush in `flush_log.csv` matches the hardware's flushed count. Flushes after the *other* tenant's slice drop 0 entries, because the victim was already flushed and didn't run in between.

---

## 6. Results

### 6.1 T5 in simulation (Icarus Verilog): hardware = akita in every mode

| k | Mismatches | Hits | Hit rate | Victim misses (walks) | Walks vs no rotation | Re-keys | Flushed entries | Flush cycles | Cross-tenant evictions |
|---|---|---|---|---|---|---|---|---|---|
| off | **0** | 19,583 | 59.8 % | 3,409 | — | 0 | 0 | 0 | 108 |
| 16 | **0** | 17,674 | 53.9 % | 5,305 | **+56 %** | 1 | 150 | 514 | 125 |
| 8 | **0** | 14,554 | 44.4 % | 8,446 | +148 % | 3 | 446 | 1,542 | 151 |
| 4 | **0** | 12,215 | 37.3 % | 10,784 | +216 % | 7 | 974 | 3,598 | 322 |
| 2 | **0** | 11,543 | 35.2 % | 11,435 | +235 % | 15 | 1,998 | 7,710 | 565 |
| 1 | **0** | 11,573 | 35.3 % | 11,435 | +235 % | 31 | 2,133 | 15,934 | 807 |

The **other tenant's misses stay ≈ 9,770 in every mode**: rotation only costs the tenant being protected.

**Fault runs (re-key without flush):**

| Run | Mismatches | Valid evictions | Cross-tenant evictions |
|---|---|---|---|
| k = 16, no flush | **289** | 1,824 (vs 1,638) | 291 (vs 125) |
| k = 1, no flush | **2,954** | 3,834 (vs 1,563) | 1,848 (vs 807) |

Without the flush, the victim's stale entries **waste TLB space**: they push out the other tenant and more than double the cross-tenant evictions. They also keep exposing the **old** key's mapping. So the flush is a required part of the defence, not an optional one.

### 6.2 Compile (Quartus)

| Item | Value |
|---|---|
| Errors | **0** |
| Logic | 1,581 / 32,070 ALMs (**5 %**), 2,314 LUTs, 818 registers |
| On-chip memory | 2,197,504 bits (54 %), 266 / 397 M10K: trace 32,768 × 57 bits + TLB 256 × 392 + epoch keys |
| Pins | 67 / 457: **all checked against the .pin file, 0 mismatches** |
| Timing @ 50 MHz | setup slack **+0.81 ns** worst corner, hold +0.122 ns → Fmax **52.8 MHz** |
| Compile time | 3 min 09 s |

The flush logic made the TLB's update path longer (64.7 → 52.8 MHz). It still meets 50 MHz at every corner. If later phases need more margin, the next step is to pipeline the 8-way compare.

### 6.3 Expected values on the board (HEX5..HEX0, hex)

Set **SW9 = 0**, choose k with **SW6:4**, press **KEY0** (≈ 4.6–4.9 ms), then read with **SW3:0**:

| SW3:0 | Value | k off (`000`) | k=1 (`001`) | k=2 (`010`) | k=4 (`011`) | k=8 (`100`) | k=16 (`101`) |
|---|---|---|---|---|---|---|---|
| 0 | mismatches | `000000` | `000000` | `000000` | `000000` | `000000` | `000000` |
| 1 | hits | `004C7F` | `002D35` | `002D17` | `002FB7` | `0038DA` | `00450A` |
| 3 | victim misses | `000D51` | `002CAB` | `002CAB` | `002A20` | `0020FE` | `0014B9` |
| 7 | flushed | `000000` | `000855` | `0007CE` | `0003CE` | `0001BE` | `000096` |
| 8 | re-keys | `000000` | `00001F` | `00000F` | `000007` | `000003` | `000001` |
| A | flush cycles | `000000` | `003E3E` | `001E1E` | `000E0E` | `000606` | `000202` |
| 9 | total cycles | `038102` | `03BF40` | `039F20` | `038F10` | `038708` | `038304` |

**Fault check:** with SW6:4 = `101` and **SW9 = 1**, mismatches should be `000121` (289) and LEDR9 should light. With `001` and SW9 = 1, it should be `000B8A` (2,954).

---

## 7. What Phase 4 shows

1. **The full prevention mechanism works in hardware.** Key rotation and FlushPID give **exactly** the same TLB behaviour as the Phase Two simulator, access by access, for every rotation period.
2. **The flush is cheap in time:** 10.3 µs per rotation at 50 MHz. At k = 16 that adds only **0.22 %** to the total run (flush cycles only).
3. **The real cost is page walks.** The victim's TLB misses rise by 56 % at k = 16 and up to 235 % at k ≤ 2. This is the same security-versus-performance trade-off that Phase Two found (+396 % walks at k = 16 with the real benchmark). Smaller k means stronger protection but more walks.
4. **The flush is required.** Without it, stale entries cause wrong behaviour, more cross-tenant evictions, and leak the old mapping.

## 8. Limitations

- **Page walks are counted, not timed.** A miss doesn't stall the FPGA pipeline, so "total cycles" only includes flush time. Real slowdown = walks × walk latency; Phase Two measured +1.07 % simulated time at k = 16.
- **Precomputed keys.** The epoch keys come from a ROM. In a real system the hypervisor (or the ARM core, Phase 7) would generate a new full-rank matrix and write it into the key register.
- **Short benign trace.** 32 rounds, so k = 16 rotates only once. Phase Two used much longer runs.
- **Rounds are 1,024-access slices**, not 177,984-cycle rounds, so the absolute overhead numbers differ from Phase Two. The **trend** is what matters.
- **No attacker traffic** in this phase. The attack/defence comparison stays in the simulator.
- **Timing margin is +0.81 ns.** It's fine at 50 MHz, but there's little room for adding logic to this path.

## 9. How to repeat

1. Golden data (optional): in akita, `EXPORT_REKEY=vectors go test -count=1 -run TestExportRekey ./mem/vm/tlb/`, then `python3 tools/pack_rekey.py vectors`.
2. Simulation: `sh run_t5.sh` (≈ 2 min).
3. Compile: double-click `compile_p4.bat` (≈ 3 min).
4. Upload: Tools → Programmer → Auto Detect → **5CSEMA5** → Change File → `output_files/p4_rekey_flush.sof` → tick Program/Configure → Start.
5. Choose k with SW6:4, press KEY0, read HEX with SW3:0 (Section 6.3).

---

## 10. ملخص بالعربي

**شو عملنا؟** بالمرحلة الثالثة بنينا الـ TLB. بهاي المرحلة ضفنا **جزء المنع** من الحماية تبعتنا: كل k جولات بنعطي البرنامج المحمي (الضحية) **مفتاح سري جديد**، وبنمسح كل مداخله من الـ TLB (**flush**).

**تشبيه:** تخيّل خزانة الملفات من المرحلة الماضية. المهاجم بيحاول يعرف أي أدراج بيستخدمها الضحية. إحنا كل فترة **بنغيّر نظام ترتيب الأدراج** (مفتاح جديد)، فاللي تعلّمه المهاجم بيصير بلا فايدة. بس الملفات القديمة بتضل بالأدراج القديمة، ونظام الترتيب الجديد ما رح يدوّر عليها أبدًا. هيك بتضيّع مكان، وبتفضح الترتيب القديم. عشان هيك بنفرّغها (flush).

**النتائج:**
- **صفر اختلاف** عن المحاكي بكل القيم: بدون تغيير مفتاح، و k = 1، 2، 4، 8، 16.
- **المسح سريع:** 10 ميكروثانية بس لكل مرة.
- **الكلفة الحقيقية** إنه الضحية بيخسر مداخله فبيحتاج يرجع يجيبها (page walks): +56% لما k = 16، ولحد +235% لما k صغيرة. يعني كل ما زادت الحماية زادت الكلفة، ونفس الشي طلع بمحاكاة المرحلة الثانية.
- **البرنامج الثاني ما بيتأثر:** عدد الـ miss عنده ثابت تقريبًا (≈ 9,770) بكل الحالات.
- **لما شلنا المسح (SW9)** طلع اختلاف (289 لحد 2,954)، وتضاعفت الـ evictions بين البرنامجين. يعني **المسح ضروري**، مش اختياري.

**الخطوة الجاية (المرحلة 5):** بنضيف عدّادات بالهاردوير بتغذّي **الكاشف** (detector)، عشان يكتشف الهجوم وقت ما يصير.
