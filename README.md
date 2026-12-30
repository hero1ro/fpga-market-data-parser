# Ultra-Low-Latency FPGA Market Data Parser

A SystemVerilog streaming parser for eight Nasdaq TotalView-ITCH 5.0 message
types. The core accepts 64-bit framed binary words, decodes big-endian fields
into a normalized market-data event, filters by stock-locate code, and supports
ready/valid backpressure. The project includes an independent Python oracle,
assertion-enabled Verilator verification, and a Vivado physical timing benchmark.

## Results

| Metric | Verified result |
|---|---:|
| FPGA / speed grade | Artix-7 XC7A100T-2 (`xc7a100tcsg324-2`) |
| Register-to-register post-route clock | **250 MHz (4.000 ns)** |
| Worst setup slack (WNS) | **+0.259 ns** |
| Worst hold slack (WHS) | **+0.064 ns** |
| Total negative setup slack (router estimate) | 0.000 ns |
| Unrouted nets | 0 |
| Unstalled EOP-to-output transfer latency | **3 cycles (12 ns at 250 MHz)** |
| Peak gross input bus capacity | **16 Gbit/s (64 bits × 250 MHz)** |
| Randomized transactions (final RTL run) | **80,000** |
| Total verified frames including directed tests | 80,263 |
| Bit-exact output events | 60,044 |
| Ordered frame dispositions checked | 80,263 |
| Consecutive accepted input beats without stalls | 1,152 |
| Parser core LUTs / flip-flops | **736 / 1,863** |
| Benchmark total LUTs / flip-flops | 736 / 2,575 |
| Block RAM / DSP blocks | 0 / 0 |

**Measurement scope:** Functional, latency and throughput-in-words-per-cycle
results are from Verilator simulation. The 4 ns physical timing result is
from Vivado 2022.2 after routing a registered-interface out-of-context
benchmark on the stated Artix-7 device. Launch/capture registers and an explicit
global clock buffer model neighboring synchronous on-chip logic. The measured
slacks are for register-to-register paths, including launch/capture boundaries,
not external board I/O. The 12 ns and 16 Gbit/s values are calculated from
the 250 MHz clock and verified cycle behavior; they are not hardware or
Ethernet measurements. Useful payload throughput falls with partially filled
last words or stalls.

See [verification evidence](reports/) for the final-run outputs and resource
utilization. No physical FPGA board is needed to reproduce the RTL tests or
the out-of-context implementation.

## Architecture

```mermaid
flowchart LR
    A["Framed ITCH payload<br/>64-bit ready/valid"] --> B["Frame collector<br/>SOP / EOP / keep"]
    B --> C["Stage 1<br/>Capture frame at EOP"]
    C --> D["Stage 2<br/>Decode and validate"]
    D --> E["Stage 3<br/>Filter and retire"]
    E --> F["Normalized<br/>456-bit event"]
```

Each stage is an elastic register. The receiver may stall, and valid events
remain stable until accepted. Nonfinal input beats can enter the collector
independently of downstream pipeline occupancy; the final beat waits for
available stage-1 storage. The three-cycle latency is measured from the
rising edge accepting the last input word to the edge accepting the output.

Supported messages follow the public
[Nasdaq TotalView-ITCH 5.0 specification](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHSpecification_5.0.pdf):
A/F (add order), E/C (execute), X (cancel), D (delete), U (replace), and P (trade).
The parser accepts one already-framed payload per message; transport framing,
MoldUDP64, a stock directory, and an order book are outside this core's scope.

## Timing optimization

The initial standalone out-of-context implementation missed the 4 ns setup
target by 51 ps. Its worst setup path ran from a stage-3 status register
through the backward ready chain to a high-fanout enable on frame-buffer
registers (369 loads). The revised RTL separates nonfinal-beat collection
from downstream readiness, preserves storage for final-beat capture, and
uses a registered one-bit pass flag for the output ready path.

An initial hold violation on an external input path was also affected by
assumed input delay and an unspecified clock-source location. The final
benchmark uses synchronous launch/capture registers and an explicit BUFG,
measuring internal and interface register-to-register paths instead of
claiming board I/O timing. All benchmark register-to-register paths covered
by the timing checks met the 4 ns constraint.

Functional regression passed unchanged, including all 256 strict latency
tests. See [timing update notes](TIMING_UPDATE.md) for details.

## Reproduce the verification

Prerequisites: Python 3.10+, Make, a C++20 compiler (e.g. GCC 11+), and a recent
Verilator 5.x with timing and assertions support.

On Ubuntu / WSL:

```bash
sudo apt update
sudo apt install -y python3 make g++ verilator
make test
```

The test runs Python unit tests, warning-fatal RTL lint, reproducible
randomized vector generation and the assertion-enabled HDL scoreboard.
Change seed/transaction count as needed:

```bash
make sim FRAMES=80000 SEED=20261230
```

## Reproduce the Vivado timing benchmark

Install AMD Vivado with Artix-7 device support. Vivado ML Standard Edition
supports the selected device; no physical board is required.

From a Vivado-enabled terminal at the project root:

```bash
vivado -mode batch -source vivado/benchmark.tcl -tclargs xc7a100tcsg324-2
```

On Windows PowerShell with Vivado 2022.2 installed at the standard Xilinx path:

```powershell
& "C:\Xilinx\Vivado\2022.2\bin\vivado.bat" -mode batch -source vivado/benchmark.tcl -tclargs xc7a100tcsg324-2
Get-Content build/vivado_benchmark/timing_result.txt
```

The script synthesizes, places, routes and generates route, utilization,
timing summary, setup and hold reports under `build/vivado_benchmark/`.
Inspect the complete timing summary for constraints, unconstrained internal
paths and clock coverage; inspect route status for completeness. The
benchmark top is timing-only: it is not a functional streaming adapter and
its extra launch/capture registers do not count toward parser latency.

## Repository layout

| Path | Description |
|---|---|
| `rtl/itch_pkg.sv` | ITCH field layouts, event type and decode functions |
| `rtl/market_data_parser.sv` | Synthesizable collector and three-stage parser |
| `sim/tb_market_data_parser.sv` | Assertions and event/disposition scoreboard |
| `python/itch.py` | Independent byte-oriented reference parser |
| `python/generate_vectors.py` | Randomized and directed binary test generator |
| `tests/test_reference.py` | Python reference unit tests |
| `vivado/benchmark.tcl` | 250 MHz registered-interface implementation flow |
| `vivado/parser_benchmark_top.sv` | Timing-only synchronous launch/capture wrapper |
| `vivado/benchmark.xdc` | 4 ns clock constraint |
| `reports/` | Simulation, timing and utilization evidence |
| `docs/` | Architecture and interview preparation |

The original standalone Vivado script is retained as an alternative
experiment. Use the registered-interface benchmark for the reported
250 MHz result.
