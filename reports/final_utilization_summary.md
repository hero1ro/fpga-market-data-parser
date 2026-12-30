# Final routed resource utilization

Reproduced from the supplied Vivado 2022.2 hierarchical utilization report
for the routed `parser_benchmark_top` design on `xc7a100tcsg324-2`.
Machine name and local file paths are intentionally omitted.

| Instance | Logic LUTs | LUTRAMs | SRLs | FFs | RAMB36 | RAMB18 | DSP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Parser core (dut) | 736 | 0 | 0 | 1,863 | 0 | 0 | 0 |
| Launch/capture benchmark wrapper | 0 | 0 | 0 | 712 | 0 | 0 | 0 |
| Complete benchmark | 736 | 0 | 0 | 2,575 | 0 | 0 | 0 |

The full benchmark uses 712 additional flip-flops to model synchronous
interfaces. These are not part of the parser core's resource count.
