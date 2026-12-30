# Verification evidence

The files beginning with `final_` contain the final optimized RTL results from
the supplied local Verilator 5.032/Vivado 2022.2 run. Earlier seed reports
retain the original baseline implementation's regression results; they
should not be combined with the final run to claim additional distinct
randomized transactions for the optimized RTL.

- [Final simulation](final_simulation_result.txt)
- [Final post-route timing result](final_timing_result.txt)
- [Final routed utilization summary](final_utilization_summary.md)

The timing result is for a 4 ns register-to-register benchmark, not external
board I/O timing; reproduce the full reports and constraint checks with
`vivado/benchmark.tcl`. The resource summary is transcribed from the
hierarchical report. The benchmark wrapper adds 712 FFs to the parser's
1,863 FFs. Build checkpoints and detailed machine-specific logs are generated
locally and not included in source control.
