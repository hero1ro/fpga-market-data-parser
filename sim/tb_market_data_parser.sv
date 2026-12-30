`timescale 1ns/1ps
module tb_market_data_parser;
  import itch_pkg::*;
  localparam int EVENT_BITS = $bits(event_t);
  logic clk;
  initial clk = 0;
  always #2 clk = ~clk;
  logic rst_n = 0;
  logic [63:0] s_data = 0;
  logic [7:0] s_keep = 0;
  logic s_sop = 0, s_eop = 0, s_valid = 0, s_ready;
  logic filter_enable = 0;
  logic [15:0] filter_locate = 0;
  logic m_valid, m_ready = 0;
  event_t m_event;
  logic [31:0] count_received, count_emitted, count_filtered,
               count_unsupported, count_malformed;
  market_data_parser dut (.*);

  int cycle;
  initial cycle = 0;
  int head, tail, frames, beats;
  int strict_beats, strict_passes, input_stalls, output_stalls;
  int min_latency, max_latency;
  int expected_count[4];
  event_t expected_event;
  int expected_status = 0;
  bit strict_input = 0, checking = 0, random_mode = 0;
  event_t event_queue[$];
  int arrival_queue[$];
  bit strict_queue[$];
  int status_queue[$];
  int retired, last_strict_cycle;

  // Independent scoreboard: expected event from Python is enqueued only on
  // actual accepted EOP. All outputs must be ordered and bit-for-bit correct.
  always @(posedge clk) begin : scoreboard
    event_t want;
    int arrival, latency;
    bit strict;
    cycle = cycle + 1;
    if (!rst_n) begin
      head = 0; tail = 0; frames = 0; beats = 0;
      strict_beats = 0; strict_passes = 0; input_stalls = 0; output_stalls = 0;
      min_latency = 2147483647; max_latency = 0;
      foreach (expected_count[i]) expected_count[i] = 0;
      event_queue.delete(); arrival_queue.delete(); strict_queue.delete();
      status_queue.delete(); retired = 0; last_strict_cycle = -1;
    end else if (checking) begin
      if (s_valid && !s_ready) input_stalls++;
      if (m_valid && !m_ready) output_stalls++;
      if (s_valid && strict_input && !s_ready)
        $fatal(1, "No-stall phase introduced an input bubble at cycle %0d", cycle);
      if (s_valid && s_ready) begin
        beats++;
        if (strict_input) begin
          if (last_strict_cycle >= 0 && cycle != last_strict_cycle + 1)
            $fatal(1, "Strict phase was not consecutive");
          last_strict_cycle = cycle;
          strict_beats++;
        end
        if (s_eop) begin
          frames++;
          expected_count[expected_status]++;
          status_queue.push_back(expected_status);
          if (expected_status == int'(PASS)) begin
            event_queue.push_back(expected_event);
            arrival_queue.push_back(cycle);
            strict_queue.push_back(strict_input);
            tail++;
          end
        end
      end
      // White-box disposition check complements the external event
      // scoreboard: every frame, including drops, retires exactly once.
      if (dut.v3 && dut.r3) begin
        if (status_queue.size() == 0) $fatal(1, "Unexpected frame retirement");
        if (int'(dut.status3) != status_queue.pop_front())
          $fatal(1, "Wrong frame disposition at retirement %0d", retired);
        retired++;
      end
      if (m_valid && m_ready) begin
        if (event_queue.size() == 0) $fatal(1, "Unexpected output at cycle %0d", cycle);
        want = event_queue.pop_front();
        arrival = arrival_queue.pop_front();
        strict = strict_queue.pop_front();
        if (m_event !== want)
          $fatal(1, "Mismatch cycle %0d output %0d\nexpected=%h\nactual  =%h",
                 cycle, head, want, m_event);
        latency = cycle - arrival;
        if (latency < 3) $fatal(1, "Output earlier than three-cycle pipeline");
        if (strict) begin
          if (latency != 3) $fatal(1, "Expected 3 cycles, got %0d", latency);
          strict_passes++;
          if (latency < min_latency) min_latency = latency;
          if (latency > max_latency) max_latency = latency;
        end
        head++;
      end
      if (strict_queue.size() != 0 && strict_queue[0] &&
          cycle >= arrival_queue[0] + 3)
        $fatal(1, "Missing output at deterministic due cycle");
    end
  end

  task automatic choose_ready;
    if (!random_mode) m_ready = 1;
    else m_ready = (cycle % 211 >= 18) && ($urandom_range(0,99) < 65);
  endtask

  task automatic idle_cycles(input int n);
    repeat (n) begin
      @(negedge clk);
      s_valid = 0;
      strict_input = 0;
      choose_ready();
      @(posedge clk);
    end
  endtask

  task automatic reset_test;
    // Complete a D frame while the consumer is blocked, then start a partial
    // message. Reset must flush BOTH without leaking an output later.
    @(negedge clk); rst_n = 1; m_ready = 0;
    s_valid = 1; s_sop = 1; s_eop = 0; s_keep = 8'hff; s_data = 64'h44;
    @(posedge clk); if (!s_ready) $fatal(1,"reset setup first beat");
    @(negedge clk); s_sop = 0; s_data = 0;
    @(posedge clk); if (!s_ready) $fatal(1,"reset setup second beat");
    @(negedge clk); s_eop = 1; s_keep = 8'h07;
    @(posedge clk); if (!s_ready) $fatal(1,"reset setup final beat");
    @(negedge clk); s_eop = 0; s_sop = 1; s_keep = 8'hff; s_data = 64'h41;
    @(posedge clk); if (!s_ready) $fatal(1,"reset setup partial frame");
    @(negedge clk); s_valid = 0;
    repeat (5) @(negedge clk);
    if (!m_valid) $fatal(1, "Expected blocked event before reset");
    rst_n = 0;
    repeat (3) @(negedge clk);
    if (m_valid || count_received != 0 || count_emitted != 0 ||
        count_filtered != 0 || count_malformed != 0 || count_unsupported != 0)
      $fatal(1, "Reset did not clear pipeline/counters");
    rst_n = 1; m_ready = 1;
    repeat (5) @(negedge clk);
    if (m_valid) $fatal(1, "Stale output after reset");
    checking = 1;
  endtask

  initial begin : stimulus
    int fd, rc, sop_i, eop_i, enable_i, strict_i, status_i;
    logic [63:0] data_i;
    logic [7:0] keep_i;
    logic [15:0] locate_i;
    logic [EVENT_BITS-1:0] event_i;
    string vector_path;
    repeat (4) @(negedge clk);
    reset_test();
    if (!$value$plusargs("VECTORS=%s", vector_path)) vector_path = "build/stimulus.txt";
    fd = $fopen(vector_path, "r");
    if (fd == 0) $fatal(1, "Cannot open %s", vector_path);
    while (!$feof(fd)) begin
      rc = $fscanf(fd, "%h %h %d %d %d %h %d %d %h\n",
                   data_i, keep_i, sop_i, eop_i, enable_i, locate_i,
                   strict_i, status_i, event_i);
      if (rc != 9) $fatal(1, "Bad vector row (%0d fields)", rc);
      if (strict_i == 0 && !random_mode) begin
        idle_cycles(8); // drain deterministic phase before stalling
        random_mode = 1;
      end
      if (random_mode && $urandom_range(0,99) < 20)
        idle_cycles(int'($urandom_range(1,3)));
      @(negedge clk);
      s_data = data_i; s_keep = keep_i;
      s_sop = (sop_i != 0); s_eop = (eop_i != 0);
      filter_enable = (enable_i != 0); filter_locate = locate_i;
      s_valid = 1; strict_input = (strict_i != 0);
      expected_status = status_i; expected_event = event_t'(event_i);
      choose_ready();
      @(posedge clk);
      while (!s_ready) begin
        @(negedge clk);
        choose_ready();
        @(posedge clk);
      end
    end
    $fclose(fd);
    random_mode = 0;
    idle_cycles(20);
    @(negedge clk);
    if (event_queue.size() != 0 || head != tail || status_queue.size() != 0 || retired != frames) $fatal(1, "Undelivered events");
    if (count_received != 32'(frames) ||
        count_emitted != 32'(expected_count[0]) ||
        count_filtered != 32'(expected_count[1]) ||
        count_unsupported != 32'(expected_count[2]) ||
        count_malformed != 32'(expected_count[3]))
      $fatal(1, "Counter mismatch: received=%0d emitted=%0d filtered=%0d unsupported=%0d malformed=%0d",
             count_received, count_emitted, count_filtered, count_unsupported, count_malformed);
    if (strict_passes != 256 || strict_beats == 0 || input_stalls == 0 || output_stalls == 0)
      $fatal(1, "Coverage missing");
    $display("PASS: %0d frames, %0d accepted 64-bit beats, %0d bit-exact output events",
             frames, beats, head);
    $display("DISPOSITIONS: %0d frame dispositions verified in order", retired);
    $display("COUNTS: received=%0d emitted=%0d filtered=%0d unsupported=%0d malformed=%0d",
             count_received, count_emitted, count_filtered, count_unsupported, count_malformed);
    $display("LATENCY: %0d strict passes, min=%0d cycles max=%0d cycles",
             strict_passes, min_latency, max_latency);
    $display("THROUGHPUT: %0d consecutive no-stall accepted beats (one per cycle)", strict_beats);
    $display("BACKPRESSURE: %0d input stall cycles, %0d output stall cycles",
             input_stalls, output_stalls);
    $display("RESET: stalled output and partial frame flushed successfully");
    $finish;
  end

  initial begin
    #20000000;
    $fatal(1,"Simulation watchdog expired");
  end
endmodule
