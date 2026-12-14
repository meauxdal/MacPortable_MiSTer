# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

"""Exercise firmware staging without distributing any ROM contents."""

import hashlib
import runpy
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from pathlib import Path
from unittest.mock import patch


class FirmwareTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.source, self.output = root / "source", root / "games"
        self.source.mkdir()
        self.output.mkdir()
        tool = runpy.run_path(str(Path(__file__).with_name("powerbook-firmware.py")))
        self.main = tool["main"]
        self.data = {}
        for i, (name, (size, _)) in enumerate(tool["IMAGES"].items()):
            data = bytes([i]) * size
            self.data[name] = data
            (self.source / name).write_bytes(data)
            tool["IMAGES"][name] = size, hashlib.sha1(data).hexdigest()

    def invoke(self, *args):
        argv = ["powerbook-firmware.py", str(self.source), str(self.output), *args]
        with patch.object(sys, "argv", argv), redirect_stdout(StringIO()), redirect_stderr(StringIO()):
            self.main()

    def test_install(self):
        self.invoke("--install", "all")
        expected = {
            "MacPortable/boot0.rom": "96CA3846",
            "MacPortable/boot1.rom": "96645F9C",
            "MacPortable/boot2.rom": "PMU v1",
            "MacPowerBook140/boot0.rom": "420DBFF3",
            "MacPowerBook140/boot2.rom": "PMU v2",
            "MacPowerBook160/boot0.rom": "E33B2724",
            "MacPowerBook160/boot2.rom": "PMU v3",
        }
        self.assertEqual({p.relative_to(self.output).as_posix(): p.read_bytes()
                          for p in self.output.rglob("*.rom")},
                         {p: self.data[name] for p, name in expected.items()})

    def test_preflight(self):
        (self.source / "PMU v3").write_bytes(self.data["PMU v2"])
        with self.assertRaises(SystemExit):
            self.invoke("--install", "all")
        self.assertFalse(list(self.output.iterdir()))
        (self.source / "PMU v3").unlink()
        with self.assertRaises(SystemExit):
            self.invoke("--install", "MacPowerBook160")
        self.invoke("--install", "MacPowerBook140")
        existing = self.output / "MacPowerBook140/boot2.rom"
        existing.write_bytes(b"keep")
        (self.source / "PMU v3").write_bytes(self.data["PMU v3"])
        with self.assertRaises(SystemExit):
            self.invoke("--install", "all")
        self.assertEqual(existing.read_bytes(), b"keep")
        self.assertFalse((self.output / "MacPortable").exists())

    def test_requires_family_selection(self):
        with self.assertRaises(SystemExit):
            self.invoke()
        self.assertFalse(list(self.output.iterdir()))


if __name__ == "__main__":
    unittest.main()
