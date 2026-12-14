#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball
"""rom2hex.py <PMU .bin> <out.hex>: one hex byte per line for $readmemh."""
import sys
data = open(sys.argv[1], 'rb').read()
assert len(data) == 6144, 'expected the 6K M50753 mask ROM'
open(sys.argv[2], 'w').write(''.join('%02X\n' % b for b in data))
