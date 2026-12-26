# Phase 10 ROMs

Made by `tools/pack_p10.py` from the public PoC repository (`deceive/websites.py`, `deceive/deception.py`, `config.py`); running it again rebuilds every file here byte for byte. `rtl/top_p10.v` loads them with `$readmemh("rom/...")`, so keep this folder name.

| File | Words | Contents |
|---|---|---|
| `vic10.hex` | 128,000 | The victim's 500 test fingerprints, one 4-bit count `c[s]` per set (address `{fingerprint, set}`) |
| `dec10.hex` | 28,469 | The decoy stream, per deceived fingerprint: 5 words with the 4-bit decoy counts of the 45 hot sets (10 per word; word 5 bits [24:20] = number of noise sets), then the noise sets, 5 set numbers of 8 bits per word, each getting one decoy entry |
| `dhs10.hex` | 45 | The 45 hot sets of the decoy-site template |
| `rga10.hex`, `rgv10.hex`, `rgd10.hex` | 2,048 each | 27-bit region numbers of the attacker, victim and decoy: 8 per set, set 0 first, all under the published map |
| `st10.hex` | 16 | One entry per `cfg`: `{fingerprints 9, first fingerprint 9, decoy stream base 17, decoy on 1}`; 0 fingerprints = unused setting |
| `gold10.hex` | 16 | Expected `{probe total, victim installs, decoy installs, victim evicted by decoy, attacker evicted by victim, attacker evicted by decoy}` (24 bits each) and signature (32 bits) for each `cfg` |
| `expected10.json` | 9 settings | The same totals with the fingerprint count, decoy strength and draw |
