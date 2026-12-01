# MacPortable_MiSTer: development notes

Work in progress: a core for the Macintosh Portable (M5120, 1989) and later its backlit revision (M5126).

## Base

The core starts from MacPlus_MiSTer (meauxdal fork, branch `525`, merged with its history so upstream fixes can still come across). That brings the fx68k/TG68K 68000, VIA, SCC, NCR5380 SCSI, SWIM/FDHD floppy, shared Mac OSD and TV525 output. The original MacPlus readme is kept in [docs/macplus-readme.md](macplus-readme.md).

## What the Portable needs beyond the Plus/SE

- 68HC000 at 16 MHz and the Portable memory map: static RAM (no refresh), 256K ROM, expansion RAM card and PDS slot decode.
- 640x400 1-bit LCD video.
- Apple Sound Chip (ASC), to be taken from MacLC_MiSTer.
- Power Manager: a Mitsubishi M50753 (6502-family) microcontroller that owns the keyboard, trackball/ADB, RTC, PRAM, power and sleep. The core runs the real 6K firmware on an M50753 model; see [docs/pmu.md](pmu.md).
- Main_MiSTer support: `support/mac/mac.cpp` lists SCSI-family cores by name, so `macportable` must be added there before SCSI disks mount.

## Memory map

See [docs/memory-map.md](memory-map.md).

## Bring-up order

1. Memory map and decode, ROM running to its start-up self-test.
2. Power Manager (the ROM waits on it early in boot).
3. Video, then floppy, SCSI and sound.

## Setup

Copy these files to `games/MacPortable` on the SD card:

| File | Contents | Used by |
| --- | --- | --- |
| `boot0.rom` | v1 Mac ROM `96CA3846` (256K) | Model: Portable (M5120) |
| `boot1.rom` | v2 Mac ROM `96645F9C` (256K) | Model: Backlit/PB100 (backlit Portable M5126, PowerBook 100) |
| `boot2.rom` | Power Manager firmware, `PMU - Macintosh Portable, PowerBook 100.bin` (6K) | both |

Only the ROM for the selected model is needed, plus `boot2.rom`.

There's no power switch: after a core load or reset, press a key to turn the Portable on. To skip that, set OSD "Power on" to Automatic.

## Reference material (not in git)

- `schematics/`: Apple logic board schematic 050-0219 rev C (19 sheets, scanned) and a KiCad redraw of the M5126 RAM card logic.
- `rom/`: Portable ROM `96CA3846` and backlit/PowerBook 100 ROM `96645F9C`. PMU firmware `PMU - Macintosh Portable, PowerBook 100.bin` (6144 bytes).

## MAME reference

Use MAME 0.289 (`C:\Workspace\Git\mame0289b_x64\mame.exe`), not older builds: the Portable driver and its chips changed in ways that matter. The macprtb ROM set is in `C:\Games\mame-windows-gcc-0.275-nightly\roms` (pass it with `-rompath`); the missing `342s0740-2.12l` warning is expected. Keep `-cfg_directory`, `-nvram_directory` and `-diff_directory` in a scratch folder so runs start clean. A 70 s `-nothrottle` floppy boot takes about 10 s of wall time.

Changes from 0.275 to 0.289 that touch the Portable, checked against the core on 2026-12-01:

- **VBL on VIA CA1**: 0.275 toggled CA1 once per 60.15 Hz tick, so an edge-triggered CA1 interrupt came at only 30 Hz. 0.289 pulses CA1 for one line per frame. The core already feeds CA1 from the vertical blank, one active edge per frame. Timing comparisons made against 0.275 (such as the sim running ~0.5 s behind MAME by 4 s) need redoing on 0.289.
- **SWIM wait states**: 0.289 adds 5 CPU cycles to every SWIM access, for consistency with the Mac II driver (MAME commit fc09efbad), not from Portable measurements. The core takes no extra wait on SWIM accesses; this is a candidate if floppy timing turns out to matter.
- **M50753 INT1/INT2**: the request flag now also clears when the line is released. The core's PMU model latches the INT1 request on the vertical blank edge and the firmware clears it, the same in effect.
- **VIA**: timer counters start at `$FFFF` rather than 0 and survive reset. The core's `via6522.vhd` already starts them from its reset pattern.
- **ASC**: rewritten per variant and corrected against Doug Brown's ASCTester measurements (commit afed5d318). Compare `portableASC.sv` with it, and with the SE/30 core's `se30_asc.v`, when the sound work resumes.
- **SCSI pseudo-DMA helper**: read FIFO handling changed (bytes kept across phase checks). The core uses its own NCR5380 model, so this is reference only.
- **SCC**: receive clocking and receive interrupts reworked; RR2 is unchanged.

## Whole-core simulation

`sim/system/run.sh [ms]` runs the real `MacPortable.sv` top under Verilator in WSL, with the real Mac ROM and PMU firmware from `rom/`. `sim/system/stubs.sv` stands in for the PLL, `hps_io` (which plays Main's boot ROM downloads), the SDRAM and the TG68K, and GHDL converts `rtl/via6522.vhd` for the sim only. It needs `verilator` 5.x and `ghdl`, builds in `~/macportable_syssim`, and runs about 13 ms of simulated time per second before the 68000 starts, a little slower after. Power on is Automatic, so the 68000 starts at about 0.7 s; the self-tests run until about 4.7 s and the disk search starts at about 5 s. `MODEL=1` selects the backlit / PowerBook 100 ROM.

It leaves three files in the build folder: `io.log` (every 68000 I/O access, repeats folded, with the nearest program fetch), `pc.log` (the busiest 256-byte code pages per 50 ms, so a stall shows as one page taking every fetch) and `screen.pbm` (video RAM at the end). Declare registers with initializers at module scope, not inside `always` blocks: Verilator reinitializes a block-local declaration on every pass, unlike Quartus.
