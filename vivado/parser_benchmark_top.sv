`timescale 1ns/1ps
// Timing-only shell: launch and capture registers model a synchronous
// neighboring FPGA block. This is NOT a deployable ready/valid interface.
// External interfaces below are left unconstrained on purpose; the benchmark
// measures all internal register-to-register paths including the boundaries.
module parser_benchmark_top (
  input logic clk,
  input logic rst_n,
  input logic [63:0] s_data,
  input logic [7:0] s_keep,
  input logic s_sop, s_eop, s_valid,
  input logic filter_enable,
  input logic [15:0] filter_locate,
  input logic m_ready,
  output logic s_ready,
  output logic m_valid,
  output itch_pkg::event_t m_event,
  output logic [31:0] count_received, count_emitted, count_filtered,
                       count_unsupported, count_malformed
);
  import itch_pkg::*;

  // Explicit global clock network for the physical timing experiment.
  wire core_clk;
  BUFG clock_buffer (.I(clk), .O(core_clk));

  // Retain all launch/capture registers to define a repeatable benchmark.
  (* DONT_TOUCH = "true" *) logic rst_launch;
  (* DONT_TOUCH = "true" *) logic [63:0] data_launch;
  (* DONT_TOUCH = "true" *) logic [7:0] keep_launch;
  (* DONT_TOUCH = "true" *) logic sop_launch, eop_launch, valid_launch;
  (* DONT_TOUCH = "true" *) logic filter_enable_launch;
  (* DONT_TOUCH = "true" *) logic [15:0] filter_locate_launch;
  (* DONT_TOUCH = "true" *) logic ready_launch;

  logic ready_core, valid_core;
  event_t event_core;
  logic [31:0] received_core, emitted_core, filtered_core,
               unsupported_core, malformed_core;

  always_ff @(posedge core_clk) begin
    rst_launch <= rst_n;
    data_launch <= s_data;
    keep_launch <= s_keep;
    sop_launch <= s_sop;
    eop_launch <= s_eop;
    valid_launch <= s_valid;
    filter_enable_launch <= filter_enable;
    filter_locate_launch <= filter_locate;
    ready_launch <= m_ready;
  end

  market_data_parser dut (
    .clk(core_clk), .rst_n(rst_launch),
    .s_data(data_launch), .s_keep(keep_launch),
    .s_sop(sop_launch), .s_eop(eop_launch), .s_valid(valid_launch),
    .s_ready(ready_core),
    .filter_enable(filter_enable_launch), .filter_locate(filter_locate_launch),
    .m_ready(ready_launch), .m_valid(valid_core), .m_event(event_core),
    .count_received(received_core), .count_emitted(emitted_core),
    .count_filtered(filtered_core), .count_unsupported(unsupported_core),
    .count_malformed(malformed_core)
  );

  (* DONT_TOUCH = "true" *) logic ready_capture, valid_capture;
  (* DONT_TOUCH = "true" *) event_t event_capture;
  (* DONT_TOUCH = "true" *) logic [31:0] received_capture, emitted_capture,
      filtered_capture, unsupported_capture, malformed_capture;

  always_ff @(posedge core_clk) begin
    ready_capture <= ready_core;
    valid_capture <= valid_core;
    event_capture <= event_core;
    received_capture <= received_core;
    emitted_capture <= emitted_core;
    filtered_capture <= filtered_core;
    unsupported_capture <= unsupported_core;
    malformed_capture <= malformed_core;
  end

  assign s_ready = ready_capture;
  assign m_valid = valid_capture;
  assign m_event = event_capture;
  assign count_received = received_capture;
  assign count_emitted = emitted_capture;
  assign count_filtered = filtered_capture;
  assign count_unsupported = unsupported_capture;
  assign count_malformed = malformed_capture;
endmodule
