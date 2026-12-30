import sys
from pathlib import Path
import unittest
from dataclasses import replace
import random
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python"))
from itch import *
from generate_vectors import message

class ReferenceTests(unittest.TestCase):
    def test_known_add(self):
        wire = bytes.fromhex(
            "41 1234 5678 010203040506 1122334455667788 42 "
            "00000064 4141504c20202020 0001e240"
        )
        status, result = decode(wire)
        self.assertEqual(status, Status.PASS)
        self.assertEqual(result, Event(65, 0x1234, 0x5678, 0x010203040506,
                         0x1122334455667788, quantity=100, price=123456,
                         side=66, stock=int.from_bytes(b"AAPL    ", "big")))
        self.assertEqual(EVENT_BITS, 456)
        self.assertEqual(result.packed() >> (EVENT_BITS-8), 65)

    def test_all_formats(self):
        rng = random.Random(12)
        for kind, length in LENGTHS.items():
            for _ in range(100):
                p = message(kind, rng, 42)
                self.assertEqual(len(p), length)
                status, e = decode(p)
                self.assertEqual(status, Status.PASS)
                self.assertEqual(e.stock_locate, 42)
                self.assertEqual(e.msg_type, ord(kind))
                self.assertIsNone(decode(p[:-1])[1])
                self.assertEqual(decode(p[:-1])[0], Status.MALFORMED)
                self.assertEqual(decode(p, True, 43)[0], Status.FILTERED)
                model = FrameModel()
                for i, b in enumerate(frame(p, True, 42)):
                    result = model.accept(b if i == 0 else replace(b, locate=43))
                self.assertEqual(result, (status, e))

    def test_frame_errors(self):
        self.assertEqual(FrameModel().accept(Beat(0, 0, True, True)), (Status.MALFORMED, None))
        self.assertEqual(FrameModel().accept(Beat(0, 0x55, True, True)), (Status.MALFORMED, None))
        self.assertEqual(FrameModel().accept(Beat(0, 0xff, False, True)), (Status.MALFORMED, None))
        m = FrameModel()
        m.accept(Beat(0, 0xff, True, False))
        self.assertEqual(m.accept(Beat(0, 0xff, True, True)), (Status.MALFORMED, None))
        self.assertEqual(m.accept(Beat(ord("Z"), 1, True, True)), (Status.UNSUPPORTED, None))

    def test_long_frames_and_reset(self):
        m = FrameModel()
        for b in frame(b"Z" + bytes(100)):
            r = m.accept(b)
        self.assertEqual(r, (Status.UNSUPPORTED, None))
        m.accept(Beat(0, 0xff, True, False))
        m.reset()
        for b in frame(message("D", random.Random(1))):
            r = m.accept(b)
        self.assertEqual(r[0], Status.PASS)

if __name__ == "__main__":
    unittest.main()
