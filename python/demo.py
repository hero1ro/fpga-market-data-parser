"""Print a simple hand-readable Add Order message using the software model."""
from dataclasses import asdict
import json
from itch import decode, frame

wire = bytes.fromhex(
    "41 1234 5678 010203040506 1122334455667788 42 "
    "00000064 4141504c20202020 0001e240"
)
status, event = decode(wire, enable=True, locate=0x1234)
print(f"Wire bytes: {wire.hex(' ')}")
print("Stream beats (lane 0 contains the earliest byte):")
for i, b in enumerate(frame(wire)):
    print(f"  {i}: data={b.data:016x} keep={b.keep:02x} sop={int(b.sop)} eop={int(b.eop)}")
print(f"Disposition: {status.name}")
if event:
    printable = asdict(event)
    printable["msg_type"] = chr(event.msg_type)
    printable["side"] = chr(event.side)
    printable["stock"] = event.stock.to_bytes(8, 'big').decode().strip()
    printable["price_dollars"] = f"{event.price // 10000}.{event.price % 10000:04d}"
    print(json.dumps(printable, indent=2))
