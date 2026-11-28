# Macintosh Portable for the [MiSTer Board](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

Work in progress: a core for the Macintosh Portable (M5120, 1989) and later its backlit revision (M5126).

## Base

The core starts from MacPlus_MiSTer (meauxdal fork, branch `525`, merged with its history so upstream fixes can still come across). That brings the fx68k/TG68K 68000, VIA, SCC, NCR5380 SCSI, SWIM/FDHD floppy, shared Mac OSD and TV525 output. The original MacPlus readme is kept in [docs/macplus-readme.md](docs/macplus-readme.md).

## What the Portable needs beyond the Plus/SE

- 68HC000 at 16 MHz and the Portable memory map: static RAM (no refresh), 256K ROM, expansion RAM card and PDS slot decode.
- 640x400 1-bit LCD video.
- Apple Sound Chip (ASC), to be taken from MacLC_MiSTer.
- Power Manager: a Mitsubishi M50753 (6502-family) microcontroller that owns the keyboard, trackball/ADB, RTC, PRAM, power and sleep. The core runs the real 6K firmware on an M50753 model; see [docs/pmu.md](docs/pmu.md).
- Main_MiSTer support: `support/mac/mac.cpp` lists SCSI-family cores by name, so `macportable` must be added there before SCSI disks mount.

## Memory map

See [docs/memory-map.md](docs/memory-map.md).

## Bring-up order

1. Memory map and decode, ROM running to its start-up self-test.
2. Power Manager (the ROM waits on it early in boot).
3. Video, then floppy, SCSI and sound.

## Setup

Copy two files to `games/MacPortable` on the SD card:

| File | Contents |
| --- | --- |
| `boot0.rom` | the Mac ROM: Portable `96CA3846`, or backlit/PowerBook 100 `96645F9C` (256K) |
| `boot1.rom` | the Power Manager firmware, `PMU - Macintosh Portable, PowerBook 100.bin` (6K) |

There's no power switch: after a core load or reset, press a key to turn the Portable on.

## Reference material (not in git)

- `schematics/`: Apple logic board schematic 050-0219 rev C (19 sheets, scanned) and a KiCad redraw of the M5126 RAM card logic.
- `rom/`: Portable ROM `96CA3846` and backlit/PowerBook 100 ROM `96645F9C`. PMU firmware `PMU - Macintosh Portable, PowerBook 100.bin` (6144 bytes).
