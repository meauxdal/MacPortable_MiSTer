#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
# Decode io.log SWIM/VIA accesses into floppy sense reads and commands.
# Register naming: ROM numbers {CA1,CA0,SEL,CA2}.
import sys, re, collections

NAMES = {0x0: 'DIRTN', 0x4: 'STEP', 0x8: 'MOTORON', 0xC: 'EJLATCH',
         0x1: 'RD0', 0x5: 'SUPER', 0x9: 'SINGLE', 0xD: 'DRVIN',
         0x2: 'CSTIN', 0x6: 'WRTPRT', 0xA: 'TK0', 0xE: 'TACH',
         0x3: 'RD1', 0x7: 'MFM', 0xB: 'READY', 0xF: 'HD'}
CMDS = {(0, 0): 'dir', (0, 1): 'step', (1, 0): 'motor', (1, 1): 'eject/reset'}

ca = [0, 0, 0, 0]
enbl = None          # 1 or 2
motor = 0
q6 = 0
pb = 0xff
last_q6h = False
line_re = re.compile(r'^\s*([\d.]+) ms\s+pc~(\w+)\s+(\w+)\s+([RW])\s+(\w+)\s+\S+\s+=\s+(\w+)')
start = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
counts = collections.Counter()
events = []
for ln in open(sys.argv[1]):
    m = line_re.match(ln)
    if not m:
        continue
    t, pc, dev, rw, addr, val = m.groups()
    t = float(t); a = int(addr, 16); v = int(val, 16) & 0xff
    if dev == 'VIA' and rw == 'W' and a == 0xf70000:
        pb = v
        continue
    if dev != 'SWIM':
        continue
    reg = (a >> 9) & 0xF
    if reg < 8:
        ph, lvl = reg >> 1, reg & 1
        if ph == 3 and lvl == 1 and ca[3] == 0 and enbl and motor:
            # LSTRB rising: a command {SEL, CA1, CA0} value CA2
            sel = (pb >> 5) & 1
            drv = 'int' if (enbl == 1 and not (pb >> 4) & 1) else ('ext' if enbl == 1 else 'enbl2')
            key = (sel, ca[1], ca[0])
            name = {(0,0,0):'DIR',(0,0,1):'STEP',(0,1,0):'MOTOR',(0,1,1):'EJECT',(1,0,0):'RSTLATCH',(1,0,1):'MFM/GCR'}.get(key, '?%s' % (key,))
            if t >= start:
                events.append('%10.3f %s %-6s CMD %s val=%d' % (t, pc, drv, name, ca[2]))
        ca[ph] = lvl
    elif reg == 8: motor = 0
    elif reg == 9: motor = 1
    elif reg == 10: enbl = 1
    elif reg == 11: enbl = 2
    elif reg == 12 and rw == 'R': q6 = 0
    elif reg == 13: q6 = 1
    elif reg == 14 and rw == 'R' and q6 == 1:
        # Q6H + Q7L read: status, bit 7 = SENSE
        sel = (pb >> 5) & 1
        romreg = (ca[1] << 3) | (ca[0] << 2) | (sel << 1) | ca[2]
        drv = 'int' if (enbl == 1 and not (pb >> 4) & 1) else ('ext' if enbl == 1 else 'enbl2')
        s = (v >> 7) & 1
        if t >= start and motor:
            counts[(drv, NAMES[romreg], s)] += 1
            events.append('%10.3f %s %-6s %-7s = %d' % (t, pc, drv, NAMES[romreg], s))
for e in events[-int(sys.argv[3]) if len(sys.argv) > 3 else 0:]:
    print(e)
print('--- counts (drive, reg, sense) ---')
for k, n in sorted(counts.items()):
    print(k, n)
