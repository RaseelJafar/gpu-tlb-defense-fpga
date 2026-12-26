# Phase 2 — Keyed Index on the DE1-SoC (T2 Board Test + T3 Cost Table)

**Project:** GPU Malware Detection and Prevention for AI Systems
**Board:** Terasic DE1-SoC, Cyclone V 5CSEMA5F31C6 (28 nm), Quartus Prime Lite 25.1std
**Status:** ✅ PASSED in simulation and on the real board

---

## 1. Goal of this phase

Phase 1 proved the defence block (`keyed_index.v`, the secret-key TLB set index) correct **in simulation only**.
Phase 2 answers two questions:

| Question | Test |
|---|---|
| Does the block give the right answer on **real silicon**, bit for bit like the GPU simulator? | **T2** board test |
| What does the defence **cost** in hardware compared with an undefended TLB? | **T3** cost table |

---

## 2. Background: what the block computes

The TLB has 256 sets. The set of an address is an 8-bit number built from VA[46:20] (the 1 MB region number):

```
set[r] = parity( VA[46:20] AND row[r] )     for r = 0..7     (8 rows of 27 bits = secret matrix)
set    = set XOR offset                                       (8-bit secret offset, "affine")
```

- **Published map (key 0):** row r takes bits 20+r, 28+r, 36+r, 44+r → anyone can compute the set (attack is easy).
- **Keyed map:** rows and offset come from a secret key → the attacker doesn't know which addresses collide.

---

## 3. Files

| File | What it does |
|---|---|
| `rtl/keyed_index.v` | The defence block. **Unchanged** from Phase 1 (so what passed T1 is what runs on the chip). |
| `rtl/top_de1soc.v` | Board wrapper: test-vector ROM, key ROM, checker pipeline, HEX/LED display, buttons. |
| `vectors/index_vectors.hex` | 9,496 golden vectors `{key_id, VA[46:20], expected_set}` exported from akita (the simulator). |
| `vectors/keys.hex` | 16 keys `{offset, row7..row0}` (key 0 = published map). |
| `p2_board_test.qpf/.qsf/.sdc` | Quartus project; all 67 pins assigned from the DE1-SoC manual; 50 MHz clock. |
| `tb/tb_top.v`, `run_t2.sh` | T2 in simulation: presses KEY0 like a person and reads the displays. |
| `cost/cost_top.v` + `cost/{fixed,linear,affine}/` | T3: three hash variants, virtual pins, compile-report only (never programmed). |
| `tb/tb_cost.v` | Functional check of the 3 variants. |
| `compile_all.bat` | Compiles all 4 projects (no programming). |

---

## 4. How the board design works (`top_de1soc.v`)

```
KEY0 ──► debounce ──► FSM: IDLE → RUN (9,496 addresses) → DRAIN (5 cycles) → DONE
                                │
   vector ROM (M10K) ──► key ROM ──► keyed_index ──► compare with expected ──► counters ──► HEX / LEDs
      s0 address        s1 vector     s2 key word     s3 set index (registered)
```

1. **Golden data in ROM.** `$readmemh` loads the vectors and keys into on-chip memory (M10K blocks) at configuration time.
2. **4-stage pipeline.** One vector enters per clock: read vector → read its key → compute the set → compare. 9,496 vectors take **9,501 cycles = 190 µs** at 50 MHz.
3. **Counters.** errors, vectors checked, cycles, a 16-bit **signature** (rotate-XOR of every produced set index — a fingerprint of all answers), and the key id of the first failure.
4. **Fault injection (SW9).** Clears bit 0 of row 0 of every key, so the hardware *should* make mistakes. This proves the checker is not just showing zero.
5. **Buttons are synchronised and debounced** (10.5 ms), so one press = one run.

### Controls

| Control | Meaning |
|---|---|
| KEY0 / KEY1 | start a run / clear |
| SW9 | fault injection on/off |
| SW1:0 → HEX3..0 | `00` errors · `01` vectors checked · `10` cycles · `11` signature |
| HEX5:4 | key id of first mismatch (`FF` = none) |
| LEDR0 / LEDR9 | PASS / FAIL (LEDR1 running, LEDR2 done, LEDR7 heartbeat, LEDR8 fault on) |

---

## 5. Results

### 5.1 T2 in simulation (Icarus Verilog)

| Run | Errors | Checked | Cycles | Signature | First bad key |
|---|---|---|---|---|---|
| Normal | **0** | 9,496 | 9,501 | **4F6B** | FF (none) |
| SW9 fault | **2,450** (`0992`) | 9,496 | 9,501 | F438 | 00 |
| Normal again | 0 | 9,496 | 9,501 | 4F6B | FF |

An **independent Python model** gave the same 2,450 and 4F6B.

### 5.2 Compile (Quartus, board design)

| Item | Value |
|---|---|
| Errors | **0** |
| Logic | 352 / 32,070 ALMs (**1 %**) |
| Registers | 469 |
| On-chip memory | 52 / 397 M10K (408,328 bits = 9,496 × 43 used bits) |
| Pins | 67 / 457 — **all 67 checked against the .pin file, 0 mismatches** |
| Timing @ 50 MHz | setup slack **+13.08 ns**, hold slack +0.161 ns (all corners) → Fmax 144.5 MHz |
| Compile time | 66 s |

Warnings were all expected (unused KEY2/3 and SW2–8, LEDR6:3 tied to 0, default drive strength, ROM has no write port).

### 5.3 T2 on the real board — ✅ PASSED

| Check | Board showed |
|---|---|
| Normal run | `0000` errors, LEDR0 (PASS) on |
| SW1:0 = 01 / 10 / 11 | `2518` (9,496) / `251D` (9,501) / `4F6B` |
| SW9 fault | `0992` (2,450) errors, first bad key `00`, LEDR9 (FAIL) on |
| Back to normal | `0000` again |

**Board = Verilog simulation = Python model = akita simulator** (same signature 4F6B).

### 5.4 T3 cost table (Quartus, slow 85 °C corner, register-to-register)

| Variant | LUTs | Registers | Fmax | Margin over 50 MHz |
|---|---|---|---|---|
| Fixed / published map (no defence) | 9 | 35 | 665 MHz* | 13× |
| Keyed **linear** (secret matrix) | 97 | 251 | 322 MHz | 6.4× |
| Keyed **affine** (matrix + offset, **ours**) | 97 | 259 | 319 MHz | 6.4× |

\* limited by the clock-network minimum pulse width, not by logic.
All three variants were also checked functionally against the golden vectors (0 errors each).

**Findings**
- **The offset is almost free:** +8 registers, 0 extra LUTs, −1 % Fmax.
- **The secret key costs** +88 LUTs and a 216-bit key register (< 1 % of this FPGA).
- **Why slower:** each set bit is now the parity of up to 27 address bits (2 LUT levels) instead of 3–4 bits (1 LUT level). It still runs **6.4× faster than needed**.

---

## 6. What Phase 2 proves

> The keyed set index is **real, buildable hardware** that produces **exactly** the results the GPU simulation assumed, and it is **small and fast** enough to sit in a TLB lookup path.

## 7. Limitations

- The FPGA cost is not an ASIC/GPU cost; it shows **relative** overhead (fixed vs keyed) and that the logic depth is small.
- Fmax of the cost projects is measured with virtual pins (core logic only), not a full TLB pipeline — that comes in Phase 3.
- The design is loaded as `.sof` (lost at power-off); the flash image (`.jic`) comes in Phase 12.

## 8. How to repeat

1. Simulation: `sh run_t2.sh` (needs Icarus Verilog).
2. Compile: double-click `compile_all.bat` (≈ 4 min for all 4 projects).
3. Upload: Quartus → Tools → Programmer → Auto Detect → choose **5CSEMA5** → Change File → `output_files/p2_board_test.sof` → tick Program/Configure → Start.
4. Press KEY0, read the HEX displays (Section 4).

---

## 9. ملخص بالعربي

**شو كان الهدف؟** بالمرحلة الأولى جرّبنا قطعة الحماية (اللي بتحسب رقم الـ set بالـ TLB بمفتاح سري) على اللابتوب بس. بهاي المرحلة بدنا نعرف: هل بتشتغل صح على شريحة حقيقية؟ وقديش بتكلّف؟

**شو بنينا؟**
- حطّينا 9,496 سؤال مع أجوبتهم الصح (من محاكي الـ GPU) جوّا ذاكرة الـ FPGA.
- لما تكبس KEY0، البورد بيحل كل الأسئلة بـ 0.19 ميلي ثانية، وبيقارن كل جواب بالصح، وبيعرض عدد الأخطاء.
- **SW9** بيخرّب بت واحد عن قصد، عشان نتأكد إنه الفاحص بيلقط الأخطاء فعلًا. زي ما تعطي المصحّح ورقة فيها غلط مقصود لتتأكد إنه بيصحّح ومش بيكتب "100" على كل ورقة.

**النتائج:**
- **صفر أخطاء** على البورد الحقيقي، والبصمة `4F6B` نفسها بالبورد والمحاكاة وبايثون.
- مع SW9 لقط **2,450 خطأ**، يعني الفاحص صادق.
- كل الأرجل الـ 67 بمكانها الصح، والتوقيت ناجح بفرق كبير (+13 نانو ثانية).

**الكلفة:** الحماية زي قفل على باب. بتاخد أقل من 1% من الشريحة، وبتضل أسرع بـ 6 مرات من اللازم. والـ offset تقريبًا ببلاش: 8 مسجلات بس.

**الخلاصة:** الحماية تبعتنا مش بس فكرة على الكمبيوتر. هي هاردوير حقيقي، صغير وسريع، وبيطلّع نفس النتائج اللي افترضناها بالمحاكاة.
