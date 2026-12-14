#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
"""m740_dis.py <dm740.lst> <PMU .bin> <start> <end>: disassemble the PMU ROM.

dm740.lst is MAME's 740 opcode map (src/devices/cpu/m6502, BSD-3-Clause).
"""
import sys
rows = [l.split() for l in open(sys.argv[1]) if l.strip() and not l.startswith('#')]
tab = [h for r in rows[:16] for h in r]
rom = open(sys.argv[2], 'rb').read()
base = 0x10000 - len(rom)
L = {'imp': 1, 'acc': 1, 'non': 1, 'bac': 1, 'imm': 2, 'zpg': 2, 'zpx': 2,
     'zpy': 2, 'rel': 2, 'idx': 2, 'idy': 2, 'zpi': 2, 'spg': 2, 'biz': 2,
     'bar': 2, 'aba': 3, 'abx': 3, 'aby': 3, 'adr': 3, 'ind': 3, 'bzr': 3,
     'imz': 3}
def rel(pc, n, o):
    return (pc + n + (o - 256 if o > 127 else o)) & 0xFFFF
pc, end = int(sys.argv[3], 16), int(sys.argv[4], 16)
while pc < end:
    op = rom[pc - base]
    h = tab[op]
    name, m = h.split('_')[0], h.split('_')[-1]
    n = L[m]
    b = rom[pc - base + 1:pc - base + n]
    bit = op >> 5
    t = {'imp': '', 'acc': 'A', 'non': '', 'bac': '%d,A' % bit,
         'imm': '#$%02X' % b[0] if n > 1 else '', 'zpg': '$%02X' % b[0] if n > 1 else '',
         'zpx': '$%02X,X' % b[0] if n > 1 else '', 'zpy': '$%02X,Y' % b[0] if n > 1 else '',
         'rel': '$%04X' % rel(pc, n, b[0]) if n > 1 else '',
         'idx': '($%02X,X)' % b[0] if n > 1 else '', 'idy': '($%02X),Y' % b[0] if n > 1 else '',
         'zpi': '($%02X)' % b[0] if n > 1 else '', 'spg': '\$FF%02X' % b[0] if n > 1 else '',
         'biz': '%d,$%02X' % (bit, b[0]) if n > 1 else '',
         'bar': '%d,A,$%04X' % (bit, rel(pc, n, b[0])) if n > 1 else '',
         'aba': '$%04X' % (b[0] | b[1] << 8) if n > 2 else '',
         'abx': '$%04X,X' % (b[0] | b[1] << 8) if n > 2 else '',
         'aby': '$%04X,Y' % (b[0] | b[1] << 8) if n > 2 else '',
         'adr': '$%04X' % (b[0] | b[1] << 8) if n > 2 else '',
         'ind': '($%04X)' % (b[0] | b[1] << 8) if n > 2 else '',
         'bzr': '%d,$%02X,$%04X' % (bit, b[0], rel(pc, n, b[1])) if n > 2 else '',
         'imz': '#$%02X,$%02X' % (b[0], b[1]) if n > 2 else ''}[m]
    print('%04X  %-9s %s %s' % (pc, ' '.join('%02X' % x for x in rom[pc - base:pc - base + n]), name.upper(), t))
    pc += n
