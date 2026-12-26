# MacPortable_MiSTer: development notes

Work in progress: a core for the Macintosh Portable (M5120, 1989) and later its backlit revision (M5126).

## Base

The core starts from MacPlus_MiSTer (meauxdal fork, commit `a06db1c`). That brings the fx68k 68000 (the TG68K 68010/68020 option has since been dropped: the Portable only ever had a 68000), VIA, SCC, NCR5380 SCSI, SWIM/FDHD floppy, shared Mac OSD and TV525 output. The MacPlus history is not carried here, so upstream fixes have to be copied over one at a time. The original MacPlus readme is kept in [docs/macplus-readme.md](macplus-readme.md).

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
4. Replace the inherited Plus/SE bus timing and sound-buffer DMA. See [CPU bus timing](memory-map.md#cpu-bus-timing).

## Setup

Copy these files to `games/MacPortable` on the SD card:

| File | Contents | Used by |
| --- | --- | --- |
| `boot0.rom` | v1 Mac ROM `96CA3846` (256K) | Model: Portable (M5120 and backlit M5126) |
| `boot1.rom` | v2 Mac ROM `96645F9C` (256K) | Model: PowerBook 100 |
| `boot2.rom` | Power Manager firmware, `PMU - Macintosh Portable, PowerBook 100.bin` (6K) | both |

Only the ROM for the selected model is needed, plus `boot2.rom`.

There's no power switch: after a core load or reset, press a key to turn the Portable on. To skip that, set **Advanced → Power on** to **Automatic**.

## Reference material (not in git)

- `schematics/`: Apple logic board schematic 050-0219 rev C (19 sheets, scanned) and a KiCad redraw of the M5126 RAM card logic.
- `rom/`: Portable ROM `96CA3846` and backlit/PowerBook 100 ROM `96645F9C`. PMU firmware `PMU - Macintosh Portable, PowerBook 100.bin` (6144 bytes).

## Technical documents (RetroDocs)

`C:\Workspace\Git\RetroDocs\apple` holds Apple's own documentation; check it before relying on MAME. `pdftotext -layout` extracts text for grepping (the Guide's scan runs words together). The Portable-relevant files:

- `guides/guide_to_macintosh_family_hardware_2e.pdf`: the main Portable reference. Chapter 3 has the Portable address map and CPU GLU bus behaviour (every address gets /DTACK, VPA at `$FF0000-$FFFFFF`, no bus errors); later chapters cover the Power Manager (M50753), VIA, SWIM, SCC, sound and the display.
- `schematics/apple/portable_m5120.pdf` (the same as this repo's `schematics/`) and `schematics/portable_m5126_ramlogic.pdf` (RAM card logic).
- `bitsavers/pdf/apple/mac/powerbook/100/`: the PowerBook 100 Developer Note (1991), its schematic (Jan 1991), Service Source and a repair guide. `schematics/apple/powerbook_100_EVT2.pdf` is an earlier schematic.
- `bitsavers/pdf/apple/disk/sony/`: SWIM chip spec (1987-07), SWIM Chip User's Reference (1988-01), SWIM 343S0061-A (1988), IWM software control and undocumented features, and the later SWIM2/SWIM3 and IOP SWIM driver specs.
- `bitsavers/pdf/apple/mac/ers/VIA_Cell_Preliminary_Specification_Nov1989.pdf`: Apple's VIA cell.
- `bitsavers/pdf/apple/mac/mess/`: MESS wiki notes on the M50753 PMUs (port assignments; the Portable/PB100 PMU differs from later ones in command `$78`), the EASC, and Mac technical notes.
- `bitsavers/pdf/apple/mac/Inside_Macintosh_Hardware_198502.pdf`, `inside-macintosh-1992-1994/1994-devices.pdf` (Power Manager, SCSI, serial and disk drivers), `PN_072-0228_Apple_Service_Technical_Procedures_Macintosh_Family_Volume_Two-Mar_1992.pdf`.

- Top level, added 2026-12-01: `PowerBook_100.pdf` (the PowerBook 100 Developer Note as text-searchable PDF), `atp_macintoshportable.pdf` (Apple Technical Procedures for the Portable), `Zilog_SCC_ESCC_User's_Manual.pdf`, `R65C22J1.pdf` (Rockwell VIA), `NCR 5380-53C80 SCSI Interface Chip Design Manual.pdf`, and `Portable and PowerBook 100 Technical Note.txt` (a 68kMLA forum post, not Apple's). The forum note says: the Portable keeps 128 bytes of PRAM in the Power Manager, and `ReadXPram`/`WriteXPram` map the logical ranges `$00-$1F`, `$40-$5F`, `$70-$8F` and `$E0-$FF` onto PMU addresses `$00-$7F` (the original 20 bytes live in the same space); the original and backlit Portables use the identical ROM, and the backlit model is told apart by the byte at `$FC0200` (`$A5`, `$A3` or `$AD` backlit; an original reads `$E1`); the PowerBook 100 ROM is the Portable ROM with hand patches to the warm-start code that add SCSI target mode.

No Apple developer note for the original Portable exists.

## MAME reference

Use MAME 0.289 (`C:\Workspace\Git\mame0289b_x64\mame.exe`), not older builds: the Portable driver and its chips changed in ways that matter. The macprtb ROM set is in `C:\Games\mame-windows-gcc-0.275-nightly\roms` (pass it with `-rompath`); the missing `342s0740-2.12l` warning is expected. Keep `-cfg_directory`, `-nvram_directory` and `-diff_directory` in a scratch folder so runs start clean. A 70 s `-nothrottle` floppy boot takes about 10 s of wall time.

Changes from 0.275 to 0.289 that touch the Portable, checked against the core on 2026-12-01:

- **VBL on VIA CA1**: 0.275 toggled CA1 once per 60.15 Hz tick, so an edge-triggered CA1 interrupt came at only 30 Hz. 0.289 pulses CA1 for one line per frame. The core already feeds CA1 from the vertical blank, one active edge per frame. Timing comparisons made against 0.275 (such as the sim running ~0.5 s behind MAME by 4 s) need redoing on 0.289.
- **SWIM wait states**. 0.289 adds five CPU cycles to every SWIM access based on the Mac II driver (MAME commit `fc09efbad`). The core waits for the SWIM register strobe to complete at C16M. A fixed Portable-specific delay still needs hardware evidence.
- **M50753 INT1/INT2**: the request flag now also clears when the line is released. The core's PMU model latches the INT1 request on the vertical blank edge and the firmware clears it, the same in effect.
- **VIA**: timer counters start at `$FFFF` rather than 0 and survive reset. The core's `via6522.vhd` already starts them from its reset pattern.
- **ASC**: rewritten per variant and corrected against Doug Brown's ASCTester measurements (commit afed5d318). The core now runs db0's SE/30 `rtl/se30_asc.v` with three hardware-backed changes listed in its header (half empty at 513 to 512, kept through a refill, and a FIFO clear that sets no flags, which Snow 37e0168e found hangs System 7.5.5's first sampled sound). The Portable wiring is in `rtl/dataController_top.sv`: D8-D15 only, A0 = /UDS.
- **SCSI pseudo-DMA helper**: read FIFO handling changed (bytes kept across phase checks). The core uses its own NCR5380 model, so this is reference only.
- **SCC**: receive clocking and receive interrupts reworked; RR2 is unchanged.

## PowerBook 160 boot trace

Use the internal LCD output with Niagara monitor set to Off. After the stall, open **Advanced → Boot trace**, select **Live**, then **Hold**. Close the OSD and capture all four rows. The setting takes effect without a reset. Hold freezes only the trace. Off hides it and continues sampling.

Rows run newest to oldest at about 168 ms per sample. Each row has four hexadecimal groups.

| Group | Meaning |
| --- | --- |
| 1 | TG68K opcode PC, including instructions served by the cache |
| 2 | Current board address, or the last address when idle |
| 3 | Last acknowledged I/O address, excluding memory and framebuffer transfers |
| 4 | `DDHPFNNN` as decoded below |

For E33B2724 serial monitor PCs `408B98EA–408B98F4`, `408B9A10–408B9AB2` and `408BA0A0–408BA0CE`, groups 2 and 3 instead show live **D6 and D7**. The tone generator reuses D6, so the live value can differ from the original diagnostic result.

When the newest sample is in that monitor and the trace has seen a diagnostic entry since reset, the bottom two rows show saved state. Capture runs even with the overlay off.

| Row | Group 1 | Group 2 | Group 3 | Group 4 |
| --- | --- | --- | --- | --- |
| 3 | First recognized handler PC | Entry D6 | Entry D7 | Previous opcode PC |
| 4 | `EEvvoooo` (vector byte and opcode) | Exception PC | Exception D6 | Exception D7 |
| 4 for bus errors | `EB02oooo` (saved opcode) | Exception PC | Fault address | Route flags (upper word), special status word (lower word) |

Row 3 captures the first matching error handler, tone or monitor entry listed in `rtl/pb160_trace.sv`. Row 4 records the last CPU exception up to that point, including interrupts. It is zero if none was observed. An earlier exception can be unrelated to the failure.

On E33B2724, route `0001` means the CPU reached the default vector 2 stub at `408026F0`. Route `0003` means it subsequently reached the store to `$AF0` at `40802786`. The stub calls `408026A0`, which subtracts the stub base from the return address and shifts right once to produce error code 1. Route `0000` means neither sequence was observed. These flags track opcode PCs, not completed writes.

Older `EE02` captures use the live opcode, which can already read `4E71` when a different instruction faults. The split-clock regression injects a read error on `MOVE.L` and checks the saved opcode, fault address and status word.

`DD` is the last acknowledged I/O byte even when the address is hidden. The following three digits contain flags, with bits listed from high to low.

| Digit | Bit 3 | Bit 2 | Bit 1 | Bit 0 |
| --- | --- | --- | --- | --- |
| H | CPU double fault halt | PMU holds HALT | PMREQ pin | PMACK pin |
| P | Board cycle active | IPL level bit 2 | IPL level bit 1 | IPL level bit 0 |
| F | Last I/O was a read | PMU blanks LCD | SCSI IRQ | Sound IRQ |

Both PMU handshake pins are active low. `NNN` counts acknowledged board transfers modulo 4096. The PC and CPU halt flag are sampled a few board clocks before the bus fields. A repeated PC with a changing count suggests a polling loop. A fixed address with the active bit set and a stationary count suggests a pending transfer. A cache-only loop can leave the board idle.

## Whole-core simulation

`sh sim/bus/run.sh` uses Icarus Verilog to check SDRAM slot completion, late strobes, direction changes and floppy arbitration in isolation.

`sim/system/run.sh [ms]` runs the real `MacPortable.sv` top under Verilator in WSL, with the real Mac ROM and PMU firmware from `rom/`. `sim/system/stubs.sv` stands in for the PLL, `hps_io` (which plays Main's boot ROM downloads), and the SDRAM, and GHDL converts `rtl/via6522.vhd` for the sim only. It needs `verilator` 5.x and `ghdl`, builds in `~/macportable_syssim`, and runs about 13 ms of simulated time per second before the 68000 starts, a little slower after. Power on is Automatic, so the 68000 starts at about 0.7 s; the self-tests run until about 4.7 s and the disk search starts at about 5 s. `MODEL=1` selects the backlit / PowerBook 100 ROM.

It leaves three files in the build folder: `io.log` (every 68000 I/O access, repeats folded, with the nearest program fetch), `pc.log` (the busiest 256-byte code pages per 50 ms, so a stall shows as one page taking every fetch) and `screen.pbm` (video RAM at the end). Declare registers with initializers at module scope, not inside `always` blocks: Verilator reinitializes a block-local declaration on every pass, unlike Quartus.

## The 68030

There are two, picked in the `.qsf`. With `PB030_MC68030` defined the core has Bender's 68030 (`rtl/cpu/mc68030`, unmodified from MacIIfx_MiSTer at a93be9e, GPL-3.0-or-later); without it, the TG68K-based one (`rtl/tg68k`). `MacPowerBook140.qsf` defines it. The 160 project stays on the TG68K until the new CPU has booted a 140 on hardware.

**Why.** Room for the 68882. In the 140's last fit with the TG68K (32,490 ALMs, 78%) the CPU and its wrapper take 14,624. In the IIvx, Bender's CPU, its adapter and the same 68882 take 12,900 together. That puts a 170 at about 30,800 ALMs (73%), an estimate until it is built. With the TG68K a 170 took 37,977 (91%) and missed timing by 3.242 ns.

- **Clocks.** `rtl/pb030_mc68030.sv` takes the PLL's 25 and 50 MHz. The CPU's own clock enable does not slow its bus, so `pb030_phases` gates both clocks instead, one kernel clock and its two fast clocks at a time. The slower speeds and the PMU's HALT are skipped pairs, which the CPU cannot see.
- **33 MHz is real with this CPU.** The 160 project's PLL then gives 33 and 66 MHz, and 25 MHz is 25 of every 33 clocks. The 68882 runs at the CPU's speed. The TG68K keeps its pace (below).
- **Bus.** The crossing to the board clock is the same for both CPUs. Only what a 32-bit port answers is cached, which is RAM and ROM, as with the TG68K.
- **One microcode word differs from Bender's**, at `$6B6` in `rtl/cpu/mc68030_ucode_prefetch.memh`, as in the LC II. A `PMOVE` to TC, SRP or CRP goes on with the instructions already prefetched, as a real 68030 does.
- **Interrupts and the 68882.** This CPU takes an interrupt while the 68882 says busy, but then starts the instruction over. The wrapper clears Interrupts Allowed in that reply, as in the IIvx.
- **Trace overlays.** `rtl/cpu/mc68030_top_trace.sv` is the CPU with debug outputs added. After taking a newer CPU, run `scripts/gen_cpu_trace.py`.

| ns per pass, simulated at 25 MHz | TG68K, paced | Bender's |
| --- | --- | --- |
| Cached `DBRA` (6 clocks on a real 68030) | 240 | 320 |
| Ten cached `ADD.L D0,D1` and a `DBRA` | 1047 | 1127 |
| Ten `MOVE.L (A0),D0` from the data cache and a `DBRA` | 2248 | 2727 |
| Ten `MULU.W D0,D1` and a `DBRA` | 11447 | 11923 |
| Ten `MOVE.L D0,(A0)` to RAM and a `DBRA` | 9136 | 8945 |

The TG68K is held to the 68030 manual's times and Bender's runs at its own, so tight cached loops are up to a third slower.

The benches take `CPU=mc68030` or, by default, `CPU=tg68k`. `run-pb160-cpu.sh` also runs a loop on the 68882 under random interrupts, HALTs and speed changes. That test fails if the interrupt workaround is taken out. For boots of the real ROM, `QUICK=1` with `run-pb030-models.sh +boot` cuts the ROM's checksum, RAM tests and chime short (`sim/bus/pb030_quick_rom.py`); they take over six seconds of machine time.

## PowerBook 140, 145, 145B and 170

The 170 and its 68882 are on the menu when `MAC_POWERBOOK_170` is defined in `MacPowerBook140.qsf`, as it is by default. Without it a saved 170 runs as the 140.

One RBF covers the Jaws models. OSD **Model** (status bits 40:39) is taken at reset, and `rtl/pb030_models.sv` holds the settings.

| Model | CPU, Econo | RAM | 68882 | `$50FB4000` straps |
| --- | --- | --- | --- | --- |
| 140 | 15.6672, 7.8336 MHz | 2 MB | no | `$02` |
| 145 | 25, 15.6672 MHz | 2 MB | no | `$03` |
| 145B | 25, 15.6672 MHz | 4 MB | no | `$03` |
| 170 | 25, 15.6672 MHz | 4 MB | yes | `$01` |

- Strap bit 0 is Jaws's `25_16` pin and bit 1 its `STN_MODE` pin, set for the passive panels (schematic 050-0410, sheet 3). The core draws the same picture for both panels.
- The ROM gives all four the same box flag. Software tells a 170 by its FPU, and the 145 and 145B name themselves only from System 7.1 on. Under 7.0.1 a 145 says it is a 140 (Apple's 145 note, "Compatibility issues").
- Gestalt machine (`mach`), from Apple's 145 and 145B notes and TIL 9095: the 140 is 25 and the 170 is 21. The 145 is 25 under 7.0.1 and 54 from 7.1 on. The 145B is also 54, and Apple says software cannot tell it from a 145. Under 7.0.1 the Battery desk accessory also offers no 16 MHz power saving on a 145; 7.1's PowerBook control panel does.
- Since these models were added, the 140 runs its CPU like the 160: a 50 MHz bus and a 25 MHz kernel clock, with kernel clocks skipped for the slower speeds. Before that (A07 and older) it ran from the 31.3344 MHz board clock. In simulation the 140's code runs at the same speed on both, but VIA polling loops run twice as fast: the ROM's own calibration (`TimeVIADB`, `$CEA`) reads 780 instead of 391. The ROM scales its PMU timeouts by it, and repeated `$69` status reads gave no errors at either CPU speed.
- **Sound, on every 68030 PowerBook:** the EASC drives the speaker itself, and the ROM sets the volume in the EASC (`$806`). The DFAC on the MISC GLU's port B is only in the microphone path (MAME's PowerBook driver says so too), and the core has no microphone. The ROM sends it `$00` at startup (`$8C722` in the 140 ROM, `$8C6EA` in the 160's) and then plays the chime. Up to A11 and A17 the core ran playback through a DFAC model that took `$00` as mute, so none of these models made a sound. In simulation with the 160 ROM the chime peaked at 16,470 in the EASC and 0 at the output; now both match. The PMU's sound power is the only mute left.
- The 68882's enable is `phi1`, or `phi2` with the TG68K as on the 25 MHz IIci. Either way `rtl/pb030_cpu.sdc` gives its arithmetic unit two 50 MHz clocks.

`PB140_DIR=<folder with boot0.rom and boot2.rom> sh sim/bus/run-pb030-models.sh` checks every model against the real ROM and PMU firmware: identification, the ROM's speed routine, measured CPU speed, Econo, straps, RAM size and the FPU. `sh sim/bus/run-pb160-cpu.sh` checks the clocks and the 68882 without any ROM. Both run in WSL.

## PowerBook 160, 165 and 180

`MacPowerBook160.qpf` covers the three Niagara models. OSD **Model** (status bits 40:39) is taken at reset, and `rtl/pb030_models.sv` holds the settings. The 180 is on the menu only when `MAC_POWERBOOK_180` is defined (below).

| Model | CPU, power saving | RAM | 68882 | `$50FB6000` speed ID | LCD | Gestalt machine |
| --- | --- | --- | --- | --- | --- | --- |
| 160 | 25, 16 MHz | 4 MB | no | 2 | FSTN | 34 |
| 165 | 33, 16 MHz | 4 MB | no | 3 | FSTN | 84 |
| 180 | 33, 16 MHz | 4 MB | yes, 33 MHz | 3 | active matrix | 33 |

- Everything but the speed ID is from Apple's developer notes ("Macintosh PowerBook 160 and 180", and "Macintosh PowerBook 165"). All three have a 640 x 400 LCD with 16 grays, the same 256-color video output and room for 14 MB. The core has only the 4 MB on the board.
- The three use the same ROM (`E33B2724`) and PMU v3 firmware (MAME 0.289's set definitions, by SHA-1; the 160/180 note says the Power Manager hardware is the 140's).
- The speed ID is from the ROM: its speed routine at `$408B47A0` masks `$50FB6000` with 3 and looks up 16, 20, 25 or 33 MHz. Bit 1 of `$50F84000` selects 16 MHz there. The exact 15.6672 MHz is inferred from the 140 family.
- The ROM has one product entry for all three, with box flag `$1B`, which is the 180's Gestalt value (box flag plus 6). That the 160 and 165 get their own values from system software is inferred; it has not been seen running.
- The GSC's panel ID (register 1) picks one of eight register sets at `$4088ADAA`. The core answers 5 for every model. Which ID each panel gave is not known, and the core draws the same picture for all of them.

**With the TG68K, 33 MHz is a paced speed, not a 33 MHz clock.** The 160's last build (A15) reports 29.5 MHz as the limit of the 68030 kernel's clock and 63.3 MHz for the bus clock beside it, where a real 33 MHz needs 33 and 66. So the clocks stay at 25 and 50 MHz for every model, with no new crossing and no new timing exception. The kernel runs ahead of a real 68030 and is held to the manual's instruction times by the pace in `rtl/tg68k/tg68k.v`. For the 165 and 180 that pace counts 33 clocks in every 25 (`pace_33`). With the pace off or at 25 MHz the counters step as before.

| ns per pass, simulated | 160 | 165, 180 |
| --- | --- | --- |
| Cached `DBRA` (6 clocks) | 240 | 182 |
| Ten cached `ADD.L D0,D1` and a `DBRA` | 1047 | 795 |
| Ten `MOVE.L (A0),D0` from the data cache and a `DBRA` | 2248 | 1705 |
| Ten `MULU.W D0,D1` and a `DBRA` | 11447 | 8673 |
| Ten `MOVE.L D0,(A0)` to RAM and a `DBRA` | 9137 | 9137 |

- Code that waits for RAM, ROM or I/O runs no faster than on the 160. The core's memory is the limit there on every model.
- With the TG68K the 180's 68882 runs at 25 MHz, because its enable is the CPU's own 25 MHz phase.

**Room for the 180.** These figures are for the TG68K. With Bender's CPU expect about 32,400 (77%) with the 68882. Both then run from 66 and 33 MHz; the IIvx's 2026-12-25 fit has the same pair at 65 and 32.5 MHz and met those clocks with 0.107 ns to spare at 94% full. The 160 took 33,978 of 41,910 ALMs in A15, and the 68882 5,441 in the 140 core's A08 build. With a few dozen for the pace, expect about 34,000 without the 68882 and 39,500 (94%) with it. A08 routed at 38,114 with 91% peak vertical wiring use. A 40,003 ALM build of the retired all-model project failed on congestion at 99%. So the 180 is off by default, and the project builds the 160 and 165. To try it, uncomment `MAC_POWERBOOK_180` in `MacPowerBook160.qsf`. If that does not route, removing `pb160_trace` saves about 470 ALMs.

`PB160_DIR=<folder with boot0.rom and boot2.rom> sh sim/bus/run-pb030-models.sh` runs the same checks as for the 140 family on all three models, and prints the times above. In `sim/system/run.sh` the unmodified ROM ran for 3 seconds of machine time on each model. All three finished the ROM checksum, identified the board, played the chime and were writing patterns through RAM (code at `$408477F4`), with the LCD still blank and the same 101 bus errors from probing. The 160's first second matched the previous RTL access for access. No model has been simulated as far as a disk, and the 165 and 180 have not been built or tried on hardware.

## PowerBook 140 blackout trace

`rtl/pb140_trace.sv` freezes the machine state when the LCD blanks after running, or when the CPU halts, and draws it over the top of the screen until the LCD next comes on. It is on by default. OSD Advanced, "Blackout trace" has Automatic, Show now (a live view for checking it) and Off. A normal Sleep or Shut Down shows it too.

Each row is four groups of 8 hex digits.

| Row | Contents |
| --- | --- |
| 1 | Flags `B14KHSRP`, CPU opcode PC, CPU address, `00` and PMU RAM `$2C-$2E` |
| 2 | Last 8 PMU command bytes (writes to `$11`, two groups, newest right), PMU `$13-$16` (command arguments), PMU `$21-$24` (battery status, level, temperature, charge state) |
| 3 | Last 8 PMU jumps, by the address before each, newest right |
| 4 | Last two CPU exceptions, newest right: vector, `00`, opcode, then PC. A-line traps and interrupts are left out |

| Flag digit | Meaning, bit 3 to bit 0 |
| --- | --- |
| K | 1 LCD blanked, 2 CPU halted, 3 shown by hand |
| H | Bit 0: CPU double fault halt |
| S | Bit 1: CPU address strobe inactive, bit 0: sound off |
| R | Board reset released, PMU's CPU reset released, PMU's CPU halt released, power requested |
| P | Unused, LCD blanked, PMREQ pin, PMACK pin |

Reading row 2: commands ending `7E70` with `4D415454` (`MATT`) are a proper power-off, asked for by the Mac. `7E70AA` is a power-off command with a wrong signature: PMU v2 replies with an error and powers off anyway (`$F2A3-$F2B9`, confirmed in simulation). `7F` is Sleep. Without `7E` or `7F` at the end, the PMU acted by itself and row 3 shows from where: `EAD7` is the dead battery check, `E94B-E953` the power switch. R below 8 means the whole board was reset.
