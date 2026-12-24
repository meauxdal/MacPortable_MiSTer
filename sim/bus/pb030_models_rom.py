# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
"""Write rom.hex: a PowerBook ROM with a short program at its reset vector.

usage: pb030_models_rom.py boot0.rom rom.hex

The program calls the ROM's own hardware identification and CPU speed
routines and leaves the answers at $1000 for tb_pb030_models.sv.
"""
import struct
import sys

rom = bytearray(open(sys.argv[1], 'rb').read())
assert len(rom) == 0x100000
# Identification, its bus error vectors, CPU speed, and the strap register:
# $50FB4000 on Jaws, the speed ID at $50FB6000 on Niagara.
identify, vectors, speed, straps = {
    '420dbff3': (0x40802f18, 0x40803ddc, 0x40888c64, 0x50fb4000),
    'e33b2724': (0x40802f1e, 0x40803ce8, 0x408b47a0, 0x50fb6000),
}[rom[:4].hex()]
code = bytearray()


def w(*words):
    for word in words:
        code.extend(struct.pack('>H', word & 0xffff))


def l(value):
    code.extend(struct.pack('>I', value & 0xffffffff))


def store(value, addr):         # MOVE.L #value,addr
    w(0x23fc); l(value); l(addr)


def spin(before, after, count=20000, body=()):  # time count cached DBRAs
    w(0x363c, count - 1)
    store(1, before)
    w(*body)
    w(0x51cb, -2 - 2 * len(body))
    store(1, after)


w(0x46fc, 0x2700)
for vector in range(2, 64):
    store(0x408f9000 + vector * 16, vector * 4)
w(0x203c); l(0x0101); w(0x4e7b, 0x0002)     # both caches on
w(0x203c); l(vectors); w(0x4e7b, 0x0801)  # the ROM's own bus error vector
w(0x7400, 0x4dfa, 0x0008, 0x4ef9); l(identify)
w(0x23c2); l(0x1000)                        # box flag and decoder kind
w(0x7000, 0x4e7b, 0x0801, 0x2e7c); l(0x100000)
w(0x23c9); l(0x0dd8)                        # its product table
w(0x13fc, 0x00ff); l(0x0dd1)
w(0x4eb9); l(speed)
w(0x23c0); l(0x1004)                        # speeds: highest, current
spin(0x1010, 0x1014)
w(0x13fc, 0x0002); l(0x50f84000)            # Econo
w(0x4eb9); l(speed)
w(0x23c0); l(0x1008)
spin(0x1018, 0x101c)
w(0x13fc, 0x0000); l(0x50f84000)
w(0x1039); l(straps)
w(0x13c0); l(0x100c)
w(0x41f9); l(0x2000)
spin(0x1040, 0x1044, 1000, [0xd280] * 10)   # ADD.L D0,D1
spin(0x1048, 0x104c, 1000, [0x2010] * 10)   # MOVE.L (A0),D0, from the cache
spin(0x1050, 0x1054, 1000, [0x2080] * 10)   # MOVE.L D0,(A0)
spin(0x1058, 0x105c, 1000, [0xc2c0] * 10)   # MULU.W D0,D1
store(0xa5a55a5a, 0x300000)                 # RAM above 2 MB
w(0x2039); l(0x300000)
w(0x23c0); l(0x1020)
w(0xf23c, 0x4000); l(7)                     # FMOVE.L #7,FP0
w(0xf238, 0x6000, 0x1024)                   # FMOVE.L FP0,($1024)
store(0x600d, 0x1028)
w(0x60fe)
rom[0xf0000:0xf0000 + len(code)] = code
for vector in range(2, 64):                 # MOVE.L #$DE00nn,($1028) / BRA *
    struct.pack_into('>HIHH', rom, 0xf9000 + vector * 16,
                     0x21fc, 0xde0000 | vector, 0x1028, 0x60fe)
struct.pack_into('>II', rom, 0, 0x100000, 0x408f0000)
with open(sys.argv[2], 'w') as out:
    for word in struct.unpack('>524288H', rom):
        out.write('%04x\n' % word)
