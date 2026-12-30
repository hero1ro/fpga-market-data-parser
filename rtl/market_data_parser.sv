`timescale 1ns/1ps
module market_data_parser (
  input  logic         clk,
  input  logic         rst_n, // synchronous, active low
  input  logic [63:0]  s_data,
  input  logic [7:0]   s_keep, // contiguous valid bytes starting at lane 0
  input  logic         s_sop,
  input  logic         s_eop,
  input  logic         s_valid,
  output logic         s_ready,
  input  logic         filter_enable,
  input  logic [15:0]  filter_locate,
  output logic         m_valid,
  input  logic         m_ready,
  output itch_pkg::event_t m_event,
  output logic [31:0]  count_received,
  output logic [31:0]  count_emitted,
  output logic [31:0]  count_filtered,
  output logic [31:0]  count_unsupported,
  output logic [31:0]  count_malformed
);
  import itch_pkg::*;

  // Streaming frame collector: fixed 6-word storage; long frames are drained
  // without wrapping the buffer. Filter configuration is latched on first beat.
  logic in_frame, bad_q, filter_q;
  logic [15:0] locate_q;
  logic [2:0] beat_q;
  logic [5:0] length_q;
  logic [FRAME_BITS-1:0] frame_q, frame_next;
  logic [2:0] beat_base;
  logic [5:0] length_next;
  logic [6:0] length_sum;
  logic [3:0] nbytes;
  logic bad_next, filter_next;
  logic [15:0] locate_next;

  // Three independently stallable registers: assembled frame, decoded event,
  // and filtered event. A drop retires at stage 3 without requiring m_ready.
  logic v1, v2, v3, r1, r2, r3;
  logic [FRAME_BITS-1:0] frame1;
  logic [5:0] len1;
  logic bad1, filter1, filter2;
  logic [15:0] locate1, locate2;
  event_t event2, event3;
  status_t status2, status3;
  logic pass3;

  // A registered one-bit pass flag avoids a two-bit status decoder on
  // the backward ready path.

  assign r3 = !v3 || !pass3 || m_ready;
  assign r2 = !v2 || r3;
  assign r1 = !v1 || r2;
  // The collector itself has storage for partial messages. Only a final
  // beat needs a free stage-1 slot. Non-EOP acceptance is independent of
  // downstream readiness, eliminating the long feedback path to frame_q.
  assign s_ready = rst_n && (!s_eop || r1);
  assign m_valid = rst_n && v3 && pass3;
  assign m_event = event3;

  always_comb begin
    frame_next = in_frame ? frame_q : '0;
    beat_base = in_frame ? beat_q : 3'd0;
    // Fixed slices avoid a large variable barrel shifter.
    case (beat_base)
      3'd0: frame_next[0   +: 64] = s_data;
      3'd1: frame_next[64  +: 64] = s_data;
      3'd2: frame_next[128 +: 64] = s_data;
      3'd3: frame_next[192 +: 64] = s_data;
      3'd4: frame_next[256 +: 64] = s_data;
      3'd5: frame_next[320 +: 64] = s_data;
      default: ;
    endcase
    nbytes = keep_count(s_keep);
    length_sum = {1'b0, (in_frame ? length_q : 6'd0)} + {3'b0,nbytes};
    length_next = (length_sum > 7'd48) ? 6'd49 : length_sum[5:0];
    bad_next = (in_frame && bad_q) || (s_sop == in_frame)
               || (nbytes == 0) || (!s_eop && s_keep != 8'hff);
    filter_next = in_frame ? filter_q : filter_enable;
    locate_next = in_frame ? locate_q : filter_locate;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      in_frame <= 0; bad_q <= 0; filter_q <= 0; locate_q <= '0;
      beat_q <= '0; length_q <= '0; frame_q <= '0;
    end else begin
      // A nonfinal beat is always accepted outside reset. Its wide frame
      // registers never depend on the downstream ready chain.
      if (s_valid && !s_eop) begin
        in_frame <= 1; bad_q <= bad_next;
        beat_q <= (beat_base < 3'd6) ? beat_base + 3'd1 : 3'd6;
        length_q <= length_next;
        frame_q <= frame_next;
        filter_q <= filter_next; locate_q <= locate_next;
      end else if (s_valid && s_eop && r1) begin
        // Final beat accepted into stage 1: release the collector.
        in_frame <= 0; bad_q <= 0; beat_q <= '0; length_q <= '0;
      end
    end
  end

  // Stage 1: capture the complete frame on accepted EOP, including final word.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      v1 <= 0; frame1 <= '0; len1 <= '0; bad1 <= 0;
      filter1 <= 0; locate1 <= '0;
    end else if (r1) begin
      v1 <= s_valid && s_ready && s_eop;
      if (s_valid && s_ready && s_eop) begin
        frame1 <= frame_next; len1 <= length_next; bad1 <= bad_next;
        filter1 <= filter_next; locate1 <= locate_next;
      end
    end
  end

  // Stage 2: byte-order conversion, field extraction, and structural validation.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      v2 <= 0; event2 <= '0; status2 <= MALFORMED;
      filter2 <= 0; locate2 <= '0;
    end else if (r2) begin
      v2 <= v1;
      if (v1) begin
        event2 <= decode(frame1[351:0]);
        status2 <= classify(frame1[7:0], len1, bad1);
        filter2 <= filter1; locate2 <= locate1;
      end
    end
  end

  // Stage 3: apply filter; upstream cannot overwrite a stalled output.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      v3 <= 0; event3 <= '0; status3 <= MALFORMED; pass3 <= 0;
    end else if (r3) begin
      v3 <= v2;
      if (v2) begin
        event3 <= event2;
        pass3 <= status2 == PASS &&
                 (!filter2 || event2.stock_locate == locate2);
        status3 <= (status2 == PASS && filter2 &&
                    event2.stock_locate != locate2) ? FILTERED : status2;
      end
    end
  end

  // Received = accepted EOPs. All other counters increment at retirement.
  // Counters wrap modulo 2^32; reset discards frames and resets all counters.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      count_received <= '0; count_emitted <= '0; count_filtered <= '0;
      count_unsupported <= '0; count_malformed <= '0;
    end else begin
      if (s_valid && s_ready && s_eop) count_received <= count_received + 32'd1;
      if (v3 && r3) begin
        case (status3)
          PASS: count_emitted <= count_emitted + 32'd1;
          FILTERED: count_filtered <= count_filtered + 32'd1;
          UNSUPPORTED: count_unsupported <= count_unsupported + 32'd1;
          MALFORMED: count_malformed <= count_malformed + 32'd1;
        endcase
      end
    end
  end

`ifdef ASSERTIONS
  // Input stability is a producer obligation; output stability is ours.
  assert property (@(posedge clk) disable iff (!rst_n)
    s_valid && !s_ready |=> s_valid &&
      $stable({s_data,s_keep,s_sop,s_eop}));
  assert property (@(posedge clk) disable iff (!rst_n)
    v3 |-> pass3 == (status3 == PASS));
  assert property (@(posedge clk) disable iff (!rst_n)
    m_valid && !m_ready |=> m_valid && $stable(m_event));
  assert property (@(posedge clk) disable iff (!rst_n)
    v1 && !r1 |=> v1 && $stable({frame1,len1,bad1,filter1,locate1}));
  assert property (@(posedge clk) disable iff (!rst_n)
    v2 && !r2 |=> v2 && $stable({event2,status2,filter2,locate2}));
`endif
endmodule
