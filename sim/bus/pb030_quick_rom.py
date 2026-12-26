# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
"""Write rom.hex: a PowerBook ROM that starts sooner, for simulation only.

usage: pb030_quick_rom.py boot0.rom rom.hex

The self-tests and the startup chime take over six seconds of machine time.
This checks one word of the ROM instead of all of it, marches over 120 bytes
of each RAM bank, and feeds the chime without waiting for the sound chip.
Everything else runs as it is. The RAM patch is from MacIIvi_MiSTer's
verilator/patch_fast_ramtest.py.
"""
import sys

rom = bytearray(open(sys.argv[1], 'rb').read())


def patch(find, at, new):
    find, new = bytes.fromhex(find), bytes.fromhex(new)
    if rom.count(find) != 1:
        raise SystemExit(f'{find.hex()} found {rom.count(find)} times')
    start = rom.index(find) + at
    rom[start:start + len(new)] = new


# SUBQ.L #4,D3 (the length) to MOVEQ #2,D3, and EOR.L D4,D1 to MOVEQ #0,D1
patch('598328183018d280558366f84e714e71b981', 0, '7602')
patch('3018d280558366f84e714e71b981', 12, '7200')
# SUBA.W #$78,A1 to LEA $78(A0),A1
patch('4cfa003f00fa244892fc00786020', 8, '43e80078')
# The BEQs back to the EASC status reads to NOP
patch('102e08040800000267f6', 8, '4e71')
patch('102e08040800000367f6', 8, '4e71')
with open(sys.argv[2], 'w') as out:
    for i in range(0, len(rom), 2):
        out.write('%02x%02x\n' % (rom[i], rom[i + 1]))
