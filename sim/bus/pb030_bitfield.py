#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
"""Random memory bit field instructions, checked against a model.

pb030_bitfield.py <simulator> [seed] [cache] [fault]

Checks the result, the flags and the memory. Without the cache or bus errors
it also checks that exactly the bytes the field covers are accessed.
"""
import random
import subprocess
import sys

COUNT = 4000
NAMES = 'BFTST BFEXTU BFCHG BFEXTS BFCLR BFFFO BFSET BFINS'.split()
simulator, *options = sys.argv[1:]
cache, fault = 'cache' in options, 'fault' in options
seed = next((int(o) for o in options if o.isdigit()), 1)
rng = random.Random(seed)

image = bytearray(0xC0000)
image[0:8] = bytes.fromhex('0007f00000001000')
image[8:12] = bytes.fromhex('00000800')         # bus error: RTE runs it again
image[0x800:0x802] = bytes.fromhex('4e73')
code = bytearray.fromhex('227c000c0000')        # movea.l #results,a1
if cache:
    code += bytes.fromhex('203c000031114e7b0002')
ops = []
for n in range(COUNT):
    start = 0x80000 + 32 * n
    data = rng.randbytes(32) if rng.random() < .85 else bytes(32)
    image[start:start + 32] = data
    at, op = 8 + rng.randrange(8), rng.randrange(8)
    width = rng.choice((rng.randint(1, 8), rng.randint(1, 32)))
    offset = rng.choice((rng.randrange(8), rng.randrange(32)))
    in_register, d1 = rng.random() < .3, rng.getrandbits(32)
    if n == 0:                                  # Apple's IIe card driver
        at, op, width, offset, in_register = 13, 7, 2, 6, False
    extension = offset << 6 | width & 31
    if in_register:
        offset += 8 * rng.randrange(-2, 3)
        extension = 0x800 | 2 << 6 | width & 31
        code += bytes.fromhex(f'243c{offset & 0xffffffff:08x}')
    if op & 1:
        extension |= 1 << 12
    code += bytes.fromhex(f'207c{start + at:08x}223c{d1:08x}44fc0000'
                          f'{0xe8d0 | op << 8:04x}{extension:04x}42c322c122c3')

    first = at * 8 + offset
    shift, mask = 256 - first - width, (1 << width) - 1
    value = int.from_bytes(data, 'big')
    field = value >> shift & mask
    new = {2: field ^ mask, 4: 0, 6: mask, 7: d1 & mask}.get(op, field)
    tested = new if op == 7 else field
    flags = (tested >> width - 1) * 8 | (tested == 0) * 4
    result = {1: field, 3: field - (field >> width - 1 << width),
              5: offset + width - field.bit_length()}.get(op, d1) & 0xffffffff
    memory = (value & ~(mask << shift) | new << shift).to_bytes(32, 'big')
    covered = set(range(first // 8, (first + width - 1) // 8 + 1))
    ops.append((f'{n} {NAMES[op]} byte {at} {{{offset}:{width}}}', memory, result, flags,
                {'R': covered, 'W': covered if op in (2, 4, 6, 7) else set()}))
code += bytes.fromhex('23c0000ff00060fe')
assert 0x1000 + len(code) < 0x7e000
image[0x1000:0x1000 + len(code)] = code
with open('bitfield.hex', 'w') as out:
    out.write('\n'.join(f'{b:02x}' for b in image))

# D3 is written as a longword, but only its low word was set by MOVE CCR.
run = subprocess.run([simulator, '+program=bitfield.hex', f'+count={COUNT}'] + ['+fault'] * fault,
                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
if run.returncode:
    sys.exit('FAIL ' + run.stdout[-300:])
touched = [{'R': set(), 'W': set()} for _ in ops]
memory, results = bytearray(), bytearray()
cycles = 0
for line in run.stdout.splitlines():
    kind, *rest = line.split() or ['']
    if kind in 'RW' and len(rest) == 2:
        where, size = int(rest[0], 16) - 0x80000, int(rest[1])
        touched[where // 32][kind].update(range(where % 32, where % 32 + size))
        cycles += 1
    elif kind == 'M':
        memory += bytes.fromhex(rest[0])
    elif kind == 'D':
        results += bytes.fromhex(rest[0])
bad = []
for n, (name, want, result, flags, covered) in enumerate(ops):
    got = results[8 * n:8 * n + 4], results[8 * n + 6:8 * n + 8]
    wrong = []
    if memory[32 * n:32 * n + 32] != want:
        wrong.append('memory')
    if int.from_bytes(got[0], 'big') != result:
        wrong.append('result')
    if int.from_bytes(got[1], 'big') != flags:
        wrong.append('flags')
    if not cache and not fault and touched[n] != covered:
        wrong.append(f'bytes accessed {touched[n]}, covered {covered}')
    if wrong:
        bad.append(f'{name}: {", ".join(wrong)}')
label = f'{COUNT} bit fields, seed {seed}' + ', caches on' * cache + ', bus errors' * fault
if bad:
    sys.exit(f'FAIL {label}: {len(bad)} wrong\n  ' + '\n  '.join(bad[:6]))
print(f'PASS {label}, {cycles} data cycles')
