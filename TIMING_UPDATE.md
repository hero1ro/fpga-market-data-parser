# Parser timing update

## Installation

Extract this archive into the existing fpga-market-data-parser project root,
merging the rtl and vivado folders. Back up rtl/market_data_parser.sv before
overwriting it. The original project and its reports can be retained.

Only one existing source file is replaced. Three new Vivado benchmark files are
added. The original Vivado implement.tcl and parser.xdc remain unchanged.

## Why change the RTL?

The original routed setup worst path was status3_reg[0]/Q through the backward
ready chain to the CE on frame_q_reg[275]. The path was 3.649 ns plus clock and
setup overhead, with 75% of the data delay from routing and a final enable net
with fanout 369. Setup WNS was -0.051 ns at 4 ns. The original design stalled the
collector whenever stage 1 was blocked, even for nonfinal beats.

The revised design allows the collector to accept a non-EOP beat independently
of the downstream pipeline. A final beat still requires available stage 1
storage. Thus the wide frame_q register enable is independent of downstream
readiness. A registered one-bit pass3 flag also removes the need to decode the
two-bit disposition in the backward ready chain. A new assertion verifies
pass3 and status3 agree. With backpressure, readiness can differ from the
original implementation; the normalized data, message order and unstalled
latency remain unchanged.

## Verification

Verilator regression: 80,263 total frames, 60,044 bit-exact emitted events,
every disposition matched; 256 strict passes at exactly three cycles;
1,152 consecutive full-rate accepted beats. Python unit suite and RTL lint
passed. The timing wrapper also passed Verilator lint with a simulation-only
BUFG stub; the actual Vivado flow must be run on the user's computer.

## Registered-interface timing benchmark

The previous worst hold path originated at an external input port without a
physical pin location and with zero assumed minimum delay. Its reported clock
skew dominated the violation. For a core intended to connect to synchronous
logic inside an FPGA, a registered interface benchmark provides a better-defined
timing test.

vivado/parser_benchmark_top.sv is a timing-only harness. It contains launch
registers for every parser input, capture registers for every parser output,
and an explicit BUFG global clock buffer. All register-to-register paths are
timed at 4 ns, including paths between the launch/capture registers and the
parser. No paths between clocked registers are false-pathed. The external
benchmark ports lack board-level I/O constraints by design and the tool's
unconstrained-path warnings must be interpreted accordingly. This harness is
not a functional streaming adapter and the extra registers are not part of the
parser's three-cycle EOP-to-output latency.

From a PowerShell terminal at the project root:

    wsl -d Ubuntu -- make test

Then:

    & "C:\Xilinx\Vivado\2022.2\bin\vivado.bat" -mode batch -source vivado/benchmark.tcl -tclargs xc7a100tcsg324-2

Read the output:

    Get-Content build/vivado_benchmark/timing_result.txt

If the benchmark achieves nonnegative setup and hold slack and completed
routing, inspect timing_summary.rpt for clock coverage, timing exceptions,
unconstrained internal paths and check_timing results before claiming
250 MHz registered-interface core timing. Do not claim board-level timing
closure or hardware throughput on that basis. The benchmark is still
unverified in Vivado until run on the target device.
