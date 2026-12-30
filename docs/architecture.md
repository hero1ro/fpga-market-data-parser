# Architecture and interface

## Datapath

```text
  Upstream framed ITCH message                         Downstream order-book consumer
   64-bit data + keep/sop/eop                           event + valid/ready
          |                                                        ^
          v                                                        |
  +------------------+   +--------------+   +--------------+   +----------------+
  | 6-word collector |-->| R1: snapshot |-->| R2: decode   |-->| R3: filter     |
  | assemble payload |   | at EOP       |   | + validate   |   | + output       |
  +------------------+   +--------------+   +--------------+   +----------------+
      ^                       ^                      ^                   |
      +--------- ready -------+------- ready -------+------ ready -------+
```

This is a streaming **message-level** parser. One message begins on lane 0 of a
word and ends at a word boundary or on a low-contiguous byte mask. A separate
MoldUDP64/TCP/packet framer would be responsible for network headers, message
length prefixes, sequence tracking and repacking messages to this interface.

## Inputs

| Port | Width | Contract |
|---|---:|---|
| clk | 1 | Target 250 MHz |
| rst_n | 1 | Synchronous active-low reset |
| s_data | 64 | First wire byte is bits 7:0 |
| s_keep | 8 | Bit i qualifies byte lane i; nonfinal words must be FF |
| s_sop | 1 | Start of message |
| s_eop | 1 | End of message |
| s_valid / s_ready | 1 each | Word transfers only at rising edge with both high |
| filter_enable | 1 | Enable one stock-locate allowlist entry |
| filter_locate | 16 | Allowed stock-locate code, sampled with first accepted beat |

The producer keeps data, keep, SOP, EOP and valid stable while stalled. Filtering
configuration must be valid at the first accepted beat; it may change later.
Reset discards all in-flight words/events and counters. After reset, send SOP.

## Outputs

`m_event` is a packed 456-bit structure; use the `event_t` definition in
`rtl/itch_pkg.sv` to access fields. Only valid transfers carry meaningful
events. Absent fields are zero; prices are unsigned integers in units of $0.0001
(as in ITCH Price(4)), not floating-point numbers. ASCII fields are packed
most-significant byte first. Tracking and timestamp use unsigned wire values.
Stock locate is a per-session exchange identifier, not a ticker string.

| Field | Bits | Meaning |
|---|---:|---|
| msg_type | 8 | ASCII message-type code |
| stock_locate | 16 | Instrument identifier |
| tracking | 16 | Exchange tracking value |
| timestamp | 48 | Exchange timestamp, ns since midnight |
| order_ref | 64 | Order reference (for P, wire value is retained) |
| new_order_ref | 64 | Replacement reference (U only) |
| quantity | 32 | Shares (meaning depends on type) |
| price | 32 | Price (4 decimal places) when present |
| side | 8 | Raw ASCII B/S when present; P uses the wire field, not inferred side |
| match_number | 64 | Execution/trade identifier when present |
| printable | 8 | C message raw printable flag |
| stock | 64 | 8 raw ASCII bytes, space padded when applicable |
| attribution | 32 | F message MPID |
 
The five 32-bit counters count accepted EOPs and retired events by disposition.
They wrap modulo 2^32. When drained,
`received = emitted + filtered + unsupported + malformed` (modulo 2^32).

## Supported ITCH messages

| Type | Bytes | Specific decoded fields beyond header and order ref |
|---|---:|---|
| A | 36 | Side, shares, stock, price |
| F | 40 | A fields, attribution |
| E | 31 | Executed shares, match number |
| C | 36 | Executed shares, match number, printable, execution price |
| X | 23 | Canceled shares |
| D | 19 | No extra fields |
| U | 35 | New order ref, shares, price |
| P | 44 | Side, shares, stock, price, match number |

Reference: [Nasdaq TotalView-ITCH 5.0 interface specification](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHSpecification_5.0.pdf).
Other message codes are ignored and counted as unsupported, even when their
length exceeds the collector capacity. This is not a complete implementation
of every ITCH type or a feed handler.

### Validation and recovery

1. Missing SOP, nested SOP, invalid keep, or a partial nonfinal beat -> malformed.
2. Structurally framed unknown message -> unsupported.
3. Supported type with a noncanonical byte length -> malformed.
4. Valid supported type whose locate differs from enabled filter -> filtered.
5. Otherwise emit event.

Dispositions have the above precedence. An invalid message is drained through
EOP; no event is emitted. The collector saturates length and beat index to
prevent overlong messages corrupting its buffer. An upstream message with no
EOP will not automatically time out; reset or EOP is the recovery boundary.
The parser checks framing and lengths, not trading semantics or stock directory.
 
## Cycle timing (no stalls)

A transfer is defined on a rising edge. If the last input word is accepted on
edge N:

| Rising edge | Action |
|---|---|
| N | Accept EOP and capture assembled frame into R1 |
| N+1 | R2 captures decoded fields and length status |
| N+2 | R3 captures filtered disposition and event; output valid after edge |
| N+3 | Consumer accepts output (valid and ready sampled high) |

The no-stall EOP-to-output-transfer latency is **3 clock periods**. At the 250 MHz registered-interface timing benchmark, that equals a calculated 12 ns. Time from SOP transfer to output
transfer for a B-beat message is B+2 periods if beats are continuous
(e.g. 5-beat A: 7 periods). Output backpressure can extend latency;
there is no fixed wall-clock guarantee under stalls.

Each elastic register accepts replacement when empty or its successor is
ready. Stage 3 drops non-passing messages internally; a stalled PASS retains
data/valid until accepted. Backpressure propagates through registers to the collector's EOP acceptance.
Nonfinal words can be accepted independently while the collector has its
partial message, and a final word must wait for stage 1. No messages overtake
each other.

At 250 MHz, 64 bits × 250 MHz = 16 Gbit/s gross interface capacity, not observed
physical Ethernet throughput. Partial final-word padding lowers useful payload
bandwidth; backpressure lowers both. For D (19 bytes/3 beats), the no-stall
message capacity would be 250/3 million per second at that clock.
