# Interview preparation

## Explain the project in 45 seconds

I built a SystemVerilog market data parser for a subset of Nasdaq ITCH 5.0.
It receives a framed message on a 64-bit ready/valid interface, accumulates
its words, converts the big-endian fields into a normalized packed event,
and filters using the stock-locate identifier. Three elastic registers provide
three-cycle EOP-to-transfer latency without backpressure, while preserving
events if the consumer stalls. I verified it with a Python reference decoder,
SystemVerilog assertions, directed tests and reproducible random transactions.
The registered-interface benchmark met 250 MHz after routing; 16 Gbps is the corresponding gross bus capacity, not a measured network rate.

## Questions to prepare

- **Why an elastic pipeline?** Each stage has valid plus a backward readiness
  signal. When the next stage cannot accept a valid event, the current register
  retains its payload. Empty stages can still accept an event.
- **What is a handshake?** Both valid and ready are sampled high at a rising
  edge. Neither input data nor output data is consumed merely because valid
  is high.
- **How do the files connect?** The top module imports types and decoding
  functions from itch_pkg; the testbench instantiates the top and drives its
  ports. The Python program generates the expected outputs, not RTL behavior.
- **Why not interpret s_data as a big-endian integer directly?** The first
  wire byte is on the low byte lane, but ITCH numeric fields are big-endian.
  Explicit byte reversal converts the wire representation to numeric values.
- **Why are some fields zero?** ITCH message types have different layouts;
  normalized fixed-width events simplify downstream handling. The type tells
  the consumer what fields are meaningful.
- **What happens on backpressure?** A stalled valid PASS holds its event.
  As earlier stages fill, final-beat acceptance stalls; nonfinal beats can still enter the collector. No overwrite, reorder or duplicate
  output is allowed.
- **What is the actual latency definition?** From the rising edge accepting
  EOP to the edge accepting output, three clocks when unstalled. Not from Ethernet
  arrival, not latency during stalls.
- **How was 16 Gbps obtained?** 64 bits/clock × 250 MHz. It is a gross capacity
  formula, not a hardware measurement. A short final beat is partially filled.
- **Why Verilator plus a Python model?** The reference model consumes bytes
  with Python struct unpacking, independent of RTL field placement and timing.
  The scoreboard checks every accepted event and expected disposition counts.
- **What is left before deploying?** Implement transport framing, sequence
  recovery, CDC, a real allowlist and stock-directory updates; close timing on
  the actual target board and verify in hardware.

## Make this your own

1. Run the test suite and read the independent reference model.
2. Trace an A message manually: data lanes, EOP, R1/R2/R3, output handshake.
3. Reproduce the FPGA implementation and inspect the worst timing path.
4. Make an extension (e.g. multiple allowed stock locates or MoldUDP64 framing),
   add verification and benchmark the effect. Show your own modifications
   in your portfolio and explain them in interviews.

Be clear that the 250 MHz result is an out-of-context registered-interface physical timing benchmark, not measured board or network throughput. Explain your own contribution and be prepared to reproduce and modify the RTL.
