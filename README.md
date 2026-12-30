# storey-ddr3

Hardware-timed DDR3-1600 ECC bandwidth, random-access latency, data-integrity, and thermal/power characterisation suite for the **Microsoft Catapult v2 / Azure X930613-001 ("Storey Peak")** Stratix V FPGA accelerator card.

Measures real on-fabric memory performance directly on the 512-bit Avalon-MM EMIF port (`200 MHz` AFI clock, `12,800 MB/s` theoretical peak across 64 data bits + 8-bit ECC = 4 GiB usable) using two hardware traffic masters controlled over JTAG System Console — no Nios II CPU and no PCIe link required.

## Measured Silicon Results

All measurements taken on physical Storey Peak hardware (`5SGSMD5K2F40I3L`, 9x DDR3L ECC at 800 MHz / DDR3-1600, Quartus Prime Standard 25.1):

### Sequential bandwidth & full-capacity integrity (`MemChecker`, 4 GiB)

| Metric | Measured | Share of 12,800 MB/s peak |
|---|---|---|
| Sequential write | **7,816 MB/s** | 61% |
| Sequential read | **8,353 MB/s** *(8,010 MB/s with `rand_reader` co-resident)* | 65% |
| Full-range integrity | **8 / 8 patterns PASS** (`67,108,860 / 67,108,860` beats per pattern) | 0 errors |

Patterns verified across the full 4 GiB address space: all-0s, all-1s, walking-1, walking-0, alternating, and 8-/32-/128-bit counters.

### Random-access throughput & latency (`rand_reader`, 4 GiB, 256 bursts in flight)

| Burst size | Random reads/s | Throughput | Share of 12,800 MB/s peak |
|---|---|---|---|
| 64 B (1 beat) | 45.5 M/s | 2,914 MB/s | 23% |
| 128 B (2 beats) | 34.1 M/s | 4,359 MB/s | 34% |
| **192 B (3 beats)** | **26.6 M/s** | **5,108 MB/s** | **40%** |
| 256 B (4 beats) | 23.9 M/s | 6,121 MB/s | 48% |
| 512 B (8 beats) | 15.6 M/s | 7,998 MB/s | 62% |
| 1 KB (16 beats) | 9.2 M/s | 9,402 MB/s | 73% |
| 4 KB (64 beats) | 2.6 M/s | **10,827 MB/s** | **85%** |
| 192 B within 64 KB (row-local) | 32.0 M/s | 6,138 MB/s | 48% |

- **Single-outstanding round-trip latency:** **174 ns** (64 B) / **182 ns** (192 B) average; rare refresh/bank outliers to ~10 µs.
- **Sparse 192 B fetch benchmark (112 random reads/round):** **4.33 µs** average (4.94 µs worst); 6 rounds = **26 µs**. 256 B alignment did not change throughput (26.7 M/s); 64 KB locality improved it by ~20%.
- **Bottleneck insight:** Random 4 KB reads (`10,827 MB/s`) outpace `MemChecker`'s sequential read (`8,353 MB/s`), proving the `MemChecker` master — not the DDR3 EMIF — bounds the sequential test.

### Timing closure, thermals, and power

- **Timing closure:** Closed across all four Stratix V STA corners at 800 MHz DDR3 / 200 MHz AFI clock (worst-case setup slack **+0.045 ns**).
- **Die temperature under sustained load:** Stratix V on-chip temperature sensor (TSD, sampled every 10 s over 10 minutes alternating 4 GiB full writes and 256-in-flight random reads) held flat at **38–39 °C** inside a standard 2U server chassis.
- **Wall power delta:** Host server power rose from 223 W idle to 242 W under continuous DDR3 load (~**+19 W ± 5 W** incremental load).

## Architecture

```text
System Console (host JTAG)
        │  FT232H (libjtag_hw_otma.so)
        ▼
  jtag_master (Avalon-MM, 125 MHz)
   ├── 0x8000_0000  sysid (0x0DD30001)
   ├── 0x8000_1000  cal_status + Stratix V TSD die-temp PIO
   └── mm_clock_crossing_bridge (125 MHz -> 200 MHz AFI)
        ├── 0x0000_0000  MemChecker CSR (Jan Marjanovic, MIT) ──┐
        └── 0x0000_2000  rand_reader CSR (xorshift32 engine) ───┼──> Pipelined 512-bit Avalon Arbiter ──> DDR3 EMIF (4 GiB ECC)
```

- **`ip_cores/rand_reader/rand_reader.sv`:** Custom Avalon-MM read master issuing configurable bursts (1–64 beats x 64 B) to xorshift32-random addresses masked over 4 GiB, tracking up to 256 bursts in flight, cycle-accurate start-to-last-beat counters, worst-case single-burst latency, and a 32-bit XOR fold of all returned data.
- **`ip_cores/mem_checker/`:** Jan Marjanovic's hardware sequential traffic generator and integrity checker (MIT).
- **`hdl/ddr3_test_top.sv`:** Top-level wrapper integrating the EMIF, status LEDs, and Stratix V temperature-sensing diode (TSD) readout at `< 1 MHz` (`deg C = code - 128`).

## Quick Start

### 1. Run the RTL simulation (open-source, no Quartus needed)

```sh
iverilog -g2012 -o /tmp/tb_rand_reader sim/tb_rand_reader.sv ip_cores/rand_reader/rand_reader.sv
vvp /tmp/tb_rand_reader
```

Verifies `rand_reader` address stability under random `waitrequest` stalls, burst-count tracking, `MAXOUT` concurrency limits (`1`, `4`, `16`, `256`), and full 512-bit XOR data integrity across randomized latency responses.

### 2. Build the bitstream (Quartus Prime Standard 25.1+)

Clone [ruurdk/pp-sp-reference-design](https://github.com/ruurdk/pp-sp-reference-design) locally for the board-tuned DDR3 EMIF Platform Designer reference (`system.qsys` is not redistributed here — see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)):

```sh
git clone https://github.com/ruurdk/pp-sp-reference-design /path/to/pp-sp-reference-design
QUARTUS_ROOTDIR=/path/to/quartus \
  REF_QSYS=/path/to/pp-sp-reference-design/qsys/system.qsys \
  ./scripts/build.sh
```

Produces `project/output_files/ddr3_test.sof`.

### 3. Program over JTAG and run benchmarks

On the host connected to the card's FT232H JTAG interface (with `libjtag_hw_otma.so` built from [j-marjanovic/jtag-quartus-ft232h](https://github.com/j-marjanovic/jtag-quartus-ft232h)):

```sh
# Program SRAM (volatile; power cycle restores factory image) + run sequential & random tests
QUARTUS_ROOTDIR=/path/to/quartus ./scripts/bs_run.sh project/output_files/ddr3_test.sof

# Re-run a single benchmark without reloading the FPGA
QUARTUS_ROOTDIR=/path/to/quartus SKIP_PGM=1 TESTS=random ./scripts/bs_run.sh
QUARTUS_ROOTDIR=/path/to/quartus SKIP_PGM=1 TESTS=heat HEAT_MINS=10 ./scripts/bs_run.sh
```

## Hardware Bring-Up Pitfalls

Hard-won gotchas encountered on Quartus 25.1 and server hosts:

- **Quartus 25.1 `jtagd` silently rejects `libjtag_hw_otma.so`:** If compiled against a newer system `libstdc++` than Quartus bundles (`GLIBCXX_3.4.32 not found`, only visible with `LD_DEBUG=files`), `jtagd` skips the plugin with no error. Build `jtag-quartus-ft232h` with:
  `cmake -DCMAKE_SHARED_LINKER_FLAGS="-static-libstdc++ -static-libgcc" ..`
- **PCIe NMI on JTAG reload:** Because this benchmark image omits the PCIe hard IP, loading it drops the PCIe link. On servers with firmware AER/SERR escalation (e.g. HP ProLiant DL380 Gen9), a surprise-down triggers a fatal NMI. Install `host/catapult-mask-aer` and `host/catapult-mask-aer.service` (configured with your card's `PCIE_ROOT_PORT`) to mask error reporting cleanly at boot.
- **Dual-master 512-bit Avalon timing failure:** Adding a second master (`rand_reader`) alongside `MemChecker` on the 512-bit EMIF port misses 200 MHz by ~1 ns unless the interconnect is configured with `qsys_mm.maxAdditionalLatency = 4` and `qsys_mm.burstAdapterImplementation = PER_BURST_TYPE_CONVERTER` (applied in `scripts/make_qsys.tcl`).
- **System Console non-interactive quirks:** Requires `-cli -disable_readline`, stdin redirected from `/dev/null`, and absolute `--script=` paths — otherwise System Console exits silently with empty output. Because `exit` is undefined in System Console's Tcl shell, the scripts define a helper that raises a benign trailing `java.lang.Exception: exit 0`.
- **OpenOCD PATH shadowing:** Quartus ships its own `openocd` under `sopc_builder/bin` without FTDI configs; `scripts/bs_run.sh` explicitly invokes `/usr/bin/openocd`.
- **Multiple JTAG masters:** The EMIF sequencer exposes `phy_0`/`phy_1` debug masters alongside the user master; the Tcl scripts probe for `SYSID = 0x0DD30001` rather than hardcoding a master index.

## Known Limits

- Volatile JTAG SRAM configuration only (does not touch on-board flash; power cycle restores the factory bitstream).
- Random-read benchmark expects ECC-initialized DDR3 (run `MemChecker` first, which `ddr3_random.tcl` does automatically).
- Tested on Stratix V `5SGSMD5K2F40I3L` (Storey Peak); pinout and EMIF settings are board-specific.

## Credits & License

- Original RTL (`rand_reader`, `ddr3_test_top`), simulation testbench, build/benchmark scripts, and AER helper: **MIT License** — see [LICENSE](LICENSE).
- `ip_cores/mem_checker/`: **Jan Marjanovic** (MIT License) — see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
- Board pinout and external Qsys reference: **Jan Marjanovic** (OTMA bring-up) and **ruurdk** ([pp-sp-reference-design](https://github.com/ruurdk/pp-sp-reference-design)).
- External FT232H JTAG driver: **Jan Marjanovic** ([jtag-quartus-ft232h](https://github.com/j-marjanovic/jtag-quartus-ft232h), GPL-3.0, not redistributed here).
