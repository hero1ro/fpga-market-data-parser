`timescale 1ns/1ps
package itch_pkg;
  // Public TotalView-ITCH 5.0 wire format. Byte zero is in frame[7:0].
  localparam int FRAME_BYTES = 48;
  localparam int FRAME_BITS = FRAME_BYTES * 8;
  typedef enum logic [1:0] {
    PASS = 2'd0, FILTERED = 2'd1, UNSUPPORTED = 2'd2, MALFORMED = 2'd3
  } status_t;

  // Fixed-width normalized message. Fields absent on the wire are zero.
  // Packed ordering is MSB to LSB, matching python/itch.py.
  typedef struct packed {
    logic [7:0]  msg_type;
    logic [15:0] stock_locate;
    logic [15:0] tracking;
    logic [47:0] timestamp;
    logic [63:0] order_ref;
    logic [63:0] new_order_ref;
    logic [31:0] quantity;
    logic [31:0] price;
    logic [7:0]  side;
    logic [63:0] match_number;
    logic [7:0]  printable;
    logic [63:0] stock;
    logic [31:0] attribution;
  } event_t;

  function automatic logic [5:0] expected_length(input logic [7:0] t);
    case (t)
      8'h41: expected_length = 6'd36; // A
      8'h46: expected_length = 6'd40; // F
      8'h45: expected_length = 6'd31; // E
      8'h43: expected_length = 6'd36; // C
      8'h58: expected_length = 6'd23; // X
      8'h44: expected_length = 6'd19; // D
      8'h55: expected_length = 6'd35; // U
      8'h50: expected_length = 6'd44; // P
      default: expected_length = 6'd0;
    endcase
  endfunction

  // Reverse byte-lane ordering, not the bits within each byte.
  function automatic logic [63:0] be64(input logic [63:0] lanes);
    for (int i = 0; i < 8; i++) be64[63-i*8 -: 8] = lanes[i*8 +: 8];
  endfunction
  function automatic logic [47:0] be48(input logic [47:0] lanes);
    for (int i = 0; i < 6; i++) be48[47-i*8 -: 8] = lanes[i*8 +: 8];
  endfunction
  function automatic logic [31:0] be32(input logic [31:0] lanes);
    for (int i = 0; i < 4; i++) be32[31-i*8 -: 8] = lanes[i*8 +: 8];
  endfunction
  function automatic logic [15:0] be16(input logic [15:0] lanes);
    be16 = {lanes[7:0], lanes[15:8]};
  endfunction

  function automatic event_t decode(input logic [351:0] f);
    event_t e;
    e = '0;
    e.msg_type     = f[0 +: 8];
    e.stock_locate = be16(f[8 +: 16]);
    e.tracking     = be16(f[24 +: 16]);
    e.timestamp    = be48(f[40 +: 48]);
    e.order_ref    = be64(f[88 +: 64]);
    case (e.msg_type)
      8'h41, 8'h46, 8'h50: begin
        e.side     = f[152 +: 8];
        e.quantity = be32(f[160 +: 32]);
        e.stock    = be64(f[192 +: 64]);
        e.price    = be32(f[256 +: 32]);
        if (e.msg_type == 8'h46) e.attribution = be32(f[288 +: 32]);
        if (e.msg_type == 8'h50) e.match_number = be64(f[288 +: 64]);
      end
      8'h45, 8'h43: begin
        e.quantity     = be32(f[152 +: 32]);
        e.match_number = be64(f[184 +: 64]);
        if (e.msg_type == 8'h43) begin
          e.printable = f[248 +: 8];
          e.price     = be32(f[256 +: 32]);
        end
      end
      8'h58: e.quantity = be32(f[152 +: 32]);
      8'h55: begin
        e.new_order_ref = be64(f[152 +: 64]);
        e.quantity      = be32(f[216 +: 32]);
        e.price         = be32(f[248 +: 32]);
      end
      default: ; // D carries only common fields + order reference
    endcase
    return e;
  endfunction

  function automatic status_t classify(
    input logic [7:0] t, input logic [5:0] length, input logic bad
  );
    if (bad) return MALFORMED;
    if (expected_length(t) == 0) return UNSUPPORTED;
    if (length != expected_length(t)) return MALFORMED;
    return PASS;
  endfunction

  function automatic logic [3:0] keep_count(input logic [7:0] keep);
    case (keep)
      8'h01: keep_count = 4'd1;
      8'h03: keep_count = 4'd2;
      8'h07: keep_count = 4'd3;
      8'h0f: keep_count = 4'd4;
      8'h1f: keep_count = 4'd5;
      8'h3f: keep_count = 4'd6;
      8'h7f: keep_count = 4'd7;
      8'hff: keep_count = 4'd8;
      default: keep_count = 4'd0;
    endcase
  endfunction
endpackage
