# Documentation

Start with the page that matches what you want to know.

| Page | What it covers |
|---|---|
| [background.md](background.md) | The problem and the idea in plain words: TLBs, the Prime+Probe attack, our Detect → Deceive → Prevent defence, the three evaluation vehicles (BEH, ARCH, FPGA), and why we used an FPGA |
| [glossary.md](glossary.md) | Every term and abbreviation used here |
| [results.md](results.md) | All results, and how they compare with the Python model and the GPU simulator |
| [verification.md](verification.md) | Why the results can be trusted: golden data, negative controls, signatures, the count of checks |
| [de1-soc/](de1-soc/) | The board: what it is, why we chose it, and how to compile, upload and run each design |
| [architecture.md](architecture.md) | How the hardware is built: blocks, data paths of every phase, clocking, resource use |
| [modules/](modules/) | One page per Verilog module: ports, parameters, timing, verification |
| [golden-data.md](golden-data.md) | How to regenerate the test data from the simulator and the Python model |
| [bugs-and-lessons.md](bugs-and-lessons.md) | Bugs found and fixed during the work, and what they taught us |
| [future-work.md](future-work.md) | Possible next steps and the limits of the current results |

Each phase folder also has its own `README.md` (what it shows, how to run it, what to expect) and a `PHASE*_SUMMARY.md` with the full record of that phase.
