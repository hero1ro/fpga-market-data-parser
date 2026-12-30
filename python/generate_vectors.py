#!/usr/bin/env python3
"""Generate reproducible synthetic ITCH messages and an independent scoreboard."""
import argparse
from collections import Counter
from dataclasses import replace
import json
from pathlib import Path
import random
import struct
from itch import Beat, FrameModel, LENGTHS, Status, EVENT_BITS, frame

def message(kind, rng, locate=None):
    locate = rng.getrandbits(16) if locate is None else locate
    order_ref = 0 if kind == "P" else rng.getrandbits(64)
    common = struct.pack(">cHH", kind.encode(), locate, rng.getrandbits(16))
    common += rng.getrandbits(48).to_bytes(6, "big") + struct.pack(">Q", order_ref)
    quantity, price = rng.getrandbits(32), rng.getrandbits(32)
    if kind in "AFP":
        symbol = rng.choice([b"AAPL    ", b"MSFT    ", b"NVDA    ", b"SPY     "])
        side = b"B" if kind == "P" else rng.choice([b"B", b"S"])
        extra = struct.pack(">cI8sI", side, quantity, symbol, price)
        if kind == "F": extra += b"ABCD"
        if kind == "P": extra += struct.pack(">Q", rng.getrandbits(64))
    elif kind in "EC":
        extra = struct.pack(">IQ", quantity, rng.getrandbits(64))
        if kind == "C": extra += struct.pack(">cI", rng.choice([b"Y", b"N"]), price)
    elif kind == "X": extra = struct.pack(">I", quantity)
    elif kind == "D": extra = b""
    elif kind == "U": extra = struct.pack(">QII", rng.getrandbits(64), quantity, price)
    else: raise ValueError(kind)
    return common + extra

def random_frame(rng):
    kind = rng.choice(list(LENGTHS))
    locate = rng.getrandbits(16)
    payload = message(kind, rng, locate)
    mode = rng.randrange(100)
    enable = mode < 30
    selected = locate if mode < 15 else locate ^ 1
    if 90 <= mode < 94:
        payload = b"Z" + rng.randbytes(rng.randint(0, 80)) # unsupported even when long
    elif 94 <= mode < 97:
        payload = payload[:-1] if rng.getrandbits(1) else payload + b"\xde\xad"
    beats = frame(payload, enable, selected)
    if mode >= 97:
        # Exercise sparse/zero keep, illegal SOP, and partial middle beats.
        corrupt = rng.randrange(5)
        if corrupt == 0: beats[0] = replace(beats[0], sop=False)
        if corrupt == 1: beats[-1] = replace(beats[-1], keep=0x55)
        if corrupt == 2: beats[-1] = replace(beats[-1], keep=0)
        if corrupt == 3: beats[1] = replace(beats[1], sop=True)
        if corrupt == 4: beats[0] = replace(beats[0], keep=0x0f)
    # Deliberately change filter configuration after SOP; must use first beat.
    for i in range(1, len(beats)):
        beats[i] = replace(beats[i], enable=bool(rng.getrandbits(1)), locate=rng.getrandbits(16))
    return beats

def generate(out, transactions, seed):
    rng = random.Random(seed)
    oracle = FrameModel()
    counts, types = Counter(), Counter()
    beats_total, valid_bytes, strict_beats, strict_passes = 0, 0, 0, 0
    out.mkdir(parents=True, exist_ok=True)

    with (out / "stimulus.txt").open("w") as f:
        def emit(beats, strict):
            nonlocal beats_total, valid_bytes, strict_beats, strict_passes
            for beat in beats:
                result = oracle.accept(beat)
                status, event = result if result is not None else (Status.PASS, None)
                packed = event.packed() if event else 0
                if result is not None:
                    counts[status.name] += 1
                    if event:
                        types[chr(event.msg_type)] += 1
                        strict_passes += int(strict)
                beats_total += 1
                valid_bytes += beat.keep.bit_count()
                strict_beats += int(strict)
                f.write(f"{beat.data:016x} {beat.keep:02x} {int(beat.sop)} {int(beat.eop)} "
                        f"{int(beat.enable)} {beat.locate:04x} {int(strict)} {int(status)} "
                        f"{packed:0{EVENT_BITS//4}x}\n")

        # Continuous valid input, no stalls; deterministic latency for all types.
        for i in range(256):
            kind = list(LENGTHS)[i % len(LENGTHS)]
            emit(frame(message(kind, rng, 0x1234), True, 0x1234), True)
        # Directed errors, empty frames, long unsupported frames, padding lanes.
        directed = [
            frame(b""), frame(b"Z" + b"z" * 100),
            frame(message("A", rng)[:-1]), frame(message("D", rng) + b"x" * 45),
            frame(message("F", rng, 1), True, 2),
            [Beat(0x41, 0xff, False, True)],
            [Beat(0x41, 0x55, True, True)],
        ]
        for b in directed:
            emit(b, False)
        for _ in range(transactions):
            emit(random_frame(rng), False)

    metadata = {
        "seed": seed, "random_frames": transactions, "directed_frames": 263,
        "total_frames": sum(counts.values()), "beats": beats_total,
        "valid_lane_bytes": valid_bytes, "strict_beats": strict_beats,
        "strict_passes": strict_passes, "status_counts": dict(counts),
        "emitted_by_type": dict(types),
    }
    (out / "vectors.json").write_text(json.dumps(metadata, indent=2) + "\n")
    print(json.dumps(metadata, indent=2))
    return metadata

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--out", type=Path, default=Path("build"))
    p.add_argument("--transactions", type=int, default=80000)
    p.add_argument("--seed", type=int, default=20261230)
    a = p.parse_args()
    generate(a.out, a.transactions, a.seed)
