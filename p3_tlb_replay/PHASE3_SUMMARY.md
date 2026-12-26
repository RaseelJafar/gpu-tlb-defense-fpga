# Phase 3 — Full TLB on the DE1-SoC (T4 Trace Replay)

**Project:** GPU Malware Detection and Prevention for AI Systems
**Board:** Terasic DE1-SoC, Cyclone V 5CSEMA5F31C6, Quartus Prime Lite 25.1std
**Status:** ✅ simulation PASS · ✅ compiled · ✅ uploaded · ✅ board readings confirmed (all match Section 6.3)

---

## 1. Goal of this phase

Phase 2 put only the **set-index block** on the FPGA. Phase 3 builds the **whole shared TLB** around it, exactly like the one in the GPU simulator, and checks it **access by access** against the simulator.

| Question | Answer from this phase |
|---|---|
| Does our hardware TLB behave **exactly** like akita's TLB (hits, misses, LRU evictions)? | Yes: 0 mismatches on 32,768 accesses, in both modes |
| Does the secret key **hurt normal programs** (hit rate)? | No: 19,590 vs 19,583 hits (+0.04 %) |
| Is the LRU really working, and is the checker honest? | Yes: breaking the LRU gives ~21,000 mismatches |

---

## 2. Background: the TLB we copied

The simulator's last-level TLB (`akita/mem/vm/tlb/internal/region_set.go`) is a **region TLB**:

| Property | Value |
|---|---|
| Sets × ways | 256 × 8 = 2,048 entries |
| One way holds | one **1 MB region** of one tenant: `{valid, pid, region = VA[46:20]}` |
| Inside a way | **16 sub-entries** (one valid bit per 64 KB page of the region) |
| Set index | `keyed_index(VA[46:20])`: published map, or the tenant's secret key |
| Replacement | **true LRU** per set; after reset the order is way0 (oldest) … way7 |

Each access has exactly one of three outcomes:

| Outcome | Condition | What changes |
|---|---|---|
| **Hit** | region resident for this pid **and** sub-entry valid | way becomes MRU |
| **Sub-fill** (miss) | region resident, sub-entry empty | set the sub-entry bit, way becomes MRU, **no eviction** |
| **Replace** (miss) | region not resident | evict the **LRU** way, install the region, way becomes MRU |

When a replace evicts a valid way, it's a **valid eviction**. If that way belonged to the **other tenant**, it's a **cross-tenant eviction**. That cross-tenant contention is exactly what the Prime+Probe side channel uses.

---

## 3. Files

| File | What it does |
|---|---|
| `rtl/tlb_region.v` | **New.** The 256×8 region TLB with true LRU. One set (8 ways × 46 bits + 24-bit LRU order = 392 bits) is one word of on-chip RAM. Read-modify-write: 1 cycle read, 1 cycle update + write. |
| `rtl/keyed_index.v` | Unchanged from Phases 1–2. |
| `rtl/top_p3.v` | Board top: trace ROM → key ROM → keyed_index → TLB → compare with akita → counters → HEX/LEDs. |
| `tools/export_trace_test.go` | Go test inside akita: generates the trace and runs **akita's own `RegionSet` and `keyedMap` code** to record the expected outcome of every access. |
| `tools/pack_trace.py` | Packs the trace into `vectors/trace.hex` (48-bit words). |
| `vectors/trace.csv`, `trace.hex`, `trace_totals.csv` | The golden trace and its totals. |
| `vectors/keys.hex` | Same 16 keys as Phase 1/2. |
| `tb/tb_p3.v`, `run_t4.sh` | T4 in simulation (5 runs, like a person pressing buttons). |
| `p3_tlb_replay.qpf/.qsf/.sdc`, `compile_p3.bat` | Quartus project (same 67 DE1-SoC pins) and compile-only script. |

---

## 4. The trace (what the TLB is fed)

Two **benign** tenants share the TLB, **time-sliced**: 1,024 accesses for tenant 1, then 1,024 for tenant 2, and so on, for 32,768 accesses in total. Both use the same virtual layout (base `0x7000_0000_0000`), as GPU processes usually do.

| Tenant | Behaviour | Footprint |
|---|---|---|
| PID 1 — **GEMM-like** | streams matrix A page by page, walks matrix B with an 8 MB stride, reuses a 64-region C tile | ≈ 1,088 regions |
| PID 2 — **graph-like** | 70 % accesses to 400 hot regions, 30 % uniform over 4,096 regions | ≈ 4,096 regions |

There is **no attack pattern** in this trace; Phase 3 checks the TLB itself. Each 48-bit word holds `{pid, published outcome (4 bits), keyed outcome (4 bits), VA[46:16]}`. Keyed mode uses **key 3 for PID 1** and **key 7 for PID 2**.

**Golden model:** the expected outcomes come from akita's real `RegionSet` code, with each miss filled immediately (no MSHR overlap, see Limitations).

---

## 5. How the hardware works

```
KEY0 → clear TLB (256 cycles) → for each of 32,768 accesses:
  FETCH  read trace word (pid, VA)
  KEY    read the tenant's key   (key 0 in published mode)
  IDX    keyed_index → set number (registered)
  REQ    send access to tlb_region
  WAIT   tlb_region: read set → compare 8 ways → hit / sub-fill / replace + LRU update → write set
         compare {hit, subfill, evict, cross} with akita's 4 bits → update counters
```

- **6 cycles per access**, so 196,866 cycles = **3.94 ms** for the whole trace.
- **The LRU** is stored as an ordered list of the 8 way numbers (position 0 = least recently used). "Visit" removes the way from the list and appends it at the end, which is the same algorithm as akita's `Visit()`.
- **Fault injection (SW9):** the TLB always evicts **way 0** instead of the LRU way. The checker must then report mismatches.

### Controls

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | start (clears TLB first) / clear results |
| SW8 | 0 = published map · 1 = secret key per tenant (LEDR8 on) |
| SW9 | fault: LRU replaced by "always way 0" (LEDR6 on) |
| SW2:0 → HEX5..0 (24-bit hex) | 0 mismatches · 1 hits · 2 misses · 3 sub-fills · 4 valid evictions · 5 cross-tenant evictions · 6 cycles · 7 accesses checked |
| LEDR0 / LEDR9 | PASS / FAIL (LEDR1 running, LEDR2 done, LEDR7 heartbeat) |

SW8 and SW9 are read when KEY0 is pressed.

---

## 6. Results

### 6.1 T4 in simulation (Icarus Verilog), 5 runs

| Run | Mismatches | Hits | Misses | Sub-fills | Valid evictions | Cross-tenant | Cycles |
|---|---|---|---|---|---|---|---|
| Published | **0** | 19,583 | 13,185 | 9,489 | 1,651 | 108 | 196,866 |
| Keyed | **0** | 19,590 | 13,178 | 9,495 | 1,637 | 84 | 196,866 |
| Published + fault | 21,178 | 5,201 | 27,567 | 12,363 | 14,948 | 3,423 | 196,866 |
| Keyed + fault | 21,507 | 4,853 | 27,915 | 12,369 | 15,290 | 2,994 | 196,866 |
| Published (repeat) | **0** | 19,583 | 13,185 | 9,489 | 1,651 | 108 | 196,866 |

The hits, sub-fills, evictions and cross-tenant counts in the non-fault runs are **identical to akita's totals** (`vectors/trace_totals.csv`), and every single access matched.

### 6.2 Compile (Quartus)

| Item | Value |
|---|---|
| Errors | **0** |
| Logic | 850 / 32,070 ALMs (**3 %**), 1,318 LUTs, 431 registers |
| On-chip memory | 1,443,840 bits = trace 32,768 × 41 + TLB 256 × 392 (**exact**), 174 / 397 M10K (44 %) |
| Pins | 67 / 457: **all checked against the .pin file, 0 mismatches** |
| Timing @ 50 MHz | setup slack **+4.53 ns**, hold +0.139 ns (all corners) → Fmax **64.7 MHz** |
| Compile time | 3 min 50 s |

The critical path is the TLB update: RAM read → compare 8 ways → choose victim → update LRU → write. It fits in one 50 MHz cycle with 4.5 ns to spare.

### 6.3 Expected values on the board (HEX5..HEX0, hexadecimal)

| SW2:0 | Value | Published (SW8 = 0) | Keyed (SW8 = 1) |
|---|---|---|---|
| 0 | mismatches | **`000000`** | **`000000`** |
| 1 | hits | `004C7F` | `004C86` |
| 2 | misses | `003381` | `00337A` |
| 3 | sub-fills | `002511` | `002517` |
| 4 | valid evictions | `000673` | `000665` |
| 5 | cross-tenant evictions | `00006C` | `000054` |
| 6 | cycles | `030102` | `030102` |
| 7 | accesses checked | `008000` | `008000` |

With **SW9 = 1** (fault), mismatches should be `0052BA` (published) or `005403` (keyed), and LEDR9 should light.

---

## 7. What Phase 3 shows

1. **Faithful hardware model.** Our FPGA TLB reproduces akita's TLB **access by access** (hit/miss, LRU victim, evictions), so later phases build on a TLB we can trust.
2. **The key doesn't hurt normal workloads.** The hit rate is 59.76 % (published) vs 59.78 % (keyed). Benign programs see no slowdown from the keyed index alone; the cost of the defence comes from the **flushes** in Phase 4.
3. **Cross-tenant evictions are counted in hardware.** This is the contention signal the detector will use in Phase 5.
4. **LRU matters.** Without it the hit rate collapses from 60 % to about 15 %, and the checker catches every difference.

## 8. Limitations

- **Atomic fills.** Each miss is filled immediately. The simulator overlaps misses with an MSHR, so its exact hit counts in a full GPU run can differ slightly. The *TLB logic* (what one access does to a set) is identical.
- **Synthetic benign trace.** The two tenants are GEMM-like and graph-like generators, not dumps of the Phase Two benchmarks. The attacker workload is not part of this phase.
- **Region TLB only.** There are no L1 TLBs and no page walker; a miss is just counted.
- **No re-key or flush yet.** That's Phase 4.
- **Volatile `.sof`.** The design is lost at power-off; the flash image (`.jic`) comes in Phase 12.

## 9. How to repeat

1. Regenerate the trace (optional): `EXPORT_TRACE=vectors go test -count=1 -run TestExportTrace ./mem/vm/tlb/` in akita, then `python3 tools/pack_trace.py vectors`.
2. Simulation: `sh run_t4.sh` (≈ 40 s).
3. Compile: double-click `compile_p3.bat` (≈ 4 min).
4. Upload: Tools → Programmer → Auto Detect → choose **5CSEMA5** → Change File → `output_files/p3_tlb_replay.sof` → tick Program/Configure → Start.
5. Set SW8/SW9, press KEY0, read HEX with SW2:0 (Section 6.3).

---

## 10. ملخص بالعربي

**شو عملنا؟** بالمرحلة الثانية حطّينا على البورد بس القطعة اللي بتحسب رقم الـ set. بهاي المرحلة بنينا **الـ TLB كامل** (256 set × 8 ways) بنفس طريقة المحاكي بالزبط، وفحصناه **عملية عملية** مقابل المحاكي.

**تشبيه:** الـ TLB زي خزانة فيها 256 درج، وكل درج بيوخذ 8 ملفات. كل ملف بيمثّل منطقة 1 ميغا من الذاكرة لبرنامج معيّن، وجوّاه 16 ورقة (صفحات 64 KB). لما ييجي طلب:
- إذا الملف موجود والورقة موجودة: **hit**.
- إذا الملف موجود بس الورقة ناقصة: بنضيف الورقة (**sub-fill**).
- إذا الملف مش موجود والدرج مليان: بنطلّع **أقدم ملف ما حدا فتحه من زمان** (LRU) وبنحط الجديد.
- إذا الملف اللي طلع كان لبرنامج ثاني، هاد **cross-tenant eviction**. هاد بالضبط اللي المهاجم بيستغلّه، والكاشف رح يستخدمه بالمرحلة الخامسة.

**التجربة:** برنامجين عاديين (واحد زي ضرب مصفوفات، وواحد زي graph) بيتناوبوا على الـ TLB، والمجموع 32,768 طلب. أخدنا الجواب الصح لكل طلب من كود المحاكي نفسه (akita).

**النتائج:**
- **صفر اختلاف** بكل الـ 32,768 طلب، بالوضع العادي وبوضع المفتاح السري.
- نسبة الـ hit تقريبًا نفسها (19,583 مقابل 19,590). يعني **المفتاح السري ما بيبطّئ البرامج العادية**.
- لما خرّبنا الـ LRU عن قصد (SW9)، صار في حوالي 21,000 اختلاف، ونسبة الـ hit نزلت من 60% لحوالي 15%. هيك بنتأكد إنه الفاحص صادق، وإنه الـ LRU شغّال صح.
- التصميم بياخذ 3% من الشريحة وبيشتغل على 50 MHz مع هامش أمان، وكل الأرجل بمكانها الصح.

**الخطوة الجاية (المرحلة 4):** بنضيف تغيير المفتاح كل k جولة + مسح مداخل الضحية (flush)، وبنقيس كلفتها على البورد.
