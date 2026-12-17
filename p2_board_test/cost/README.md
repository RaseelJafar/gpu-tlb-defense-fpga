# T3: cost of the set-index hash

Three variants of the same set index, compiled only to read their size and speed. **Never program these onto the board**: their data pins are virtual (kept inside the chip), only the clock is a real pin.

| Folder | `VARIANT` | What it is |
|---|---|---|
| `fixed/` | 0 | Published GF(2) map hard-wired: today's TLB, no defence |
| `linear/` | 1 | Secret 8 × 27 matrix in a key register, no offset |
| `affine/` | 2 | Secret matrix + 8-bit XOR offset: **our design** |

All three use `cost_top.v` (this folder) and `../rtl/keyed_index.v`. Inputs and outputs are registered, so the timing analyser measures the register-to-register path through the hash. `key_we` loads a new key, as a re-key would.

## Results (Quartus 25.1std, slow 85 °C corner)

| Variant | LUTs | Registers | Fmax | Margin over 50 MHz |
|---|---|---|---|---|
| Fixed | 9 | 35 | 665 MHz* | 13× |
| Linear | 97 | 251 | 322 MHz | 6.4× |
| Affine | 97 | 259 | 319 MHz | 6.4× |

\* limited by the clock network's minimum pulse width, not by logic.

- The offset is almost free: +8 registers, 0 LUTs, −1 % Fmax.
- The secret key costs +88 LUTs and a 216-bit key register.
- The ALM counts in the compile logs (135 / 207 / 207) include the 260 virtual pins, so LUTs and registers are the fair comparison.

Compile logs: `../logs/cost_fixed.log`, `cost_linear.log`, `cost_affine.log`. Functional check of all three: `../run_t3.sh`.
