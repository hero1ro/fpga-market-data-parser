"""Independent byte-oriented reference model (no third-party dependencies)."""
from dataclasses import dataclass, fields
from enum import IntEnum
import struct

LENGTHS = dict(A=36, F=40, E=31, C=36, X=23, D=19, U=35, P=44)
WIDTHS = (8, 16, 16, 48, 64, 64, 32, 32, 8, 64, 8, 64, 32)
EVENT_BITS = sum(WIDTHS)

class Status(IntEnum):
    PASS = 0
    FILTERED = 1
    UNSUPPORTED = 2
    MALFORMED = 3

@dataclass(frozen=True)
class Event:
    msg_type: int
    stock_locate: int
    tracking: int
    timestamp: int
    order_ref: int
    new_order_ref: int = 0
    quantity: int = 0
    price: int = 0
    side: int = 0
    match_number: int = 0
    printable: int = 0
    stock: int = 0
    attribution: int = 0

    def packed(self) -> int:
        """Flatten to the SV packed struct's MSB-to-LSB field order."""
        result = 0
        for field, width in zip(fields(self), WIDTHS):
            value = getattr(self, field.name)
            if not 0 <= value < 1 << width:
                raise ValueError(f"{field.name}: {value} exceeds {width} bits")
            result = (result << width) | value
        return result

def decode(payload: bytes, enable=False, locate=0) -> tuple[Status, Event | None]:
    if not payload:
        return Status.MALFORMED, None
    kind = chr(payload[0])
    if kind not in LENGTHS:
        return Status.UNSUPPORTED, None
    if len(payload) != LENGTHS[kind]:
        return Status.MALFORMED, None
    t, instrument, tracking = struct.unpack_from(">BHH", payload)
    timestamp = int.from_bytes(payload[5:11], "big")
    order_ref, = struct.unpack_from(">Q", payload, 11)
    if enable and instrument != locate:
        return Status.FILTERED, None
    extra = {}
    if kind in "AFP":
        side, quantity, stock, price = struct.unpack_from(">BIQI", payload, 19)
        extra.update(side=side, quantity=quantity, stock=stock, price=price)
        if kind == "F":
            extra["attribution"], = struct.unpack_from(">I", payload, 36)
        if kind == "P":
            extra["match_number"], = struct.unpack_from(">Q", payload, 36)
    elif kind in "EC":
        extra["quantity"], extra["match_number"] = struct.unpack_from(">IQ", payload, 19)
        if kind == "C":
            extra["printable"], extra["price"] = struct.unpack_from(">BI", payload, 31)
    elif kind == "X":
        extra["quantity"], = struct.unpack_from(">I", payload, 19)
    elif kind == "U":
        extra["new_order_ref"], extra["quantity"], extra["price"] = struct.unpack_from(">QII", payload, 19)
    return Status.PASS, Event(t, instrument, tracking, timestamp, order_ref, **extra)

@dataclass(frozen=True)
class Beat:
    data: int
    keep: int
    sop: bool
    eop: bool
    enable: bool = False
    locate: int = 0

def frame(payload: bytes, enable=False, locate=0) -> list[Beat]:
    if not payload:
        return [Beat(0, 0, True, True, enable, locate)]
    return [
        Beat(int.from_bytes(payload[i:i+8].ljust(8, b"\x00"), "little"),
             (1 << len(payload[i:i+8])) - 1,
             i == 0, i + 8 >= len(payload), enable, locate)
        for i in range(0, len(payload), 8)
    ]

class FrameModel:
    """Framing oracle: consume accepted beats only, return result on EOP."""
    def __init__(self):
        self.reset()

    def reset(self):
        self.active = False
        self.bad = False
        self.data = bytearray()
        self.enable = False
        self.locate = 0

    def accept(self, beat: Beat):
        if not self.active:
            self.enable, self.locate = beat.enable, beat.locate
        if beat.sop == self.active:
            self.bad = True
        count = beat.keep.bit_count()
        if not count or beat.keep != (1 << count) - 1 or (not beat.eop and count != 8):
            self.bad = True
        self.data.extend(beat.data.to_bytes(8, "little")[:count])
        self.active = True
        if not beat.eop:
            return None
        result = (Status.MALFORMED, None) if self.bad else decode(bytes(self.data), self.enable, self.locate)
        self.reset()
        return result
