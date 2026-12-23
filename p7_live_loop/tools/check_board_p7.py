"""Turn logs/board_results_p7.txt (JTAG probe words) into RESULT lines and compare with the model."""
import sys, subprocess
names = ["mism", "rounds", "alarms", "rekeys", "frekeys", "first", "react", "misses", "vmiss", "cycles",
         "flushed", "werr", "dmax", "hits", "dcyc", "sig24"]
lines = []
for l in open(sys.argv[1]):
    if l.startswith('#') or not l.strip(): continue
    lab, src, h = l.split(); v = int(h, 16)
    c = {n: (v >> (24*i)) & 0xFFFFFF for i, n in enumerate(names)}
    c["pass"] = (v >> 393) & 1; c["cfg"] = (v >> 395) & 63; c["sig"] = (v >> 401) & 0xFFFFFFFF
    lines.append("RESULT " + " ".join(f"{k}={c[k]}" for k in ["cfg"] + names[:-1] + ["sig", "pass"]))
open("logs/board_results_p7_parsed.txt", "w").write("\n".join(lines) + "\n")
subprocess.run([sys.executable, "tools/check_sim_p7.py", "logs/board_results_p7_parsed.txt"])
