# Macintosh Portable memory map

24-bit 68HC000 address space. Sources, in order of weight:

- **ROM**: the Portable ROM `96CA3846` itself. Its start-up code writes the I/O bases into the low-memory globals, which is the most direct evidence there is. Offsets below are ROM file offsets.
- **Schematic**: Apple 050-0219 rev C (`schematics/portable_m5120.pdf`, sheet numbers given as "sh N").
- **MAME**: `src/mame/apple/macprtb.cpp` (R. Belmont, BSD-3-Clause), used as a cross-check and for behaviour the ROM doesn't show directly.

Address decode lives inside the CPU GLU (V10D, sh 5). It sees A1-A4, A9, A15-A23, AS, UDS/LDS, R/W and D0-D3, and drives the chip selects (RAMEN, ROM_CS, VIA_EN, SCC_EN, SCSI_CS, SOUND_CS, VIDEO_EN, DELAY_CS, slot selects). The schematic doesn't spell out the decode, so the address values come from the ROM and MAME.

## Map

| Range | Device | Evidence | Notes |
| --- | --- | --- | --- |
| `$000000-$8FFFFF` | RAM, up to 9 MB | sh 15-16, MAME | 1 MB on-board static RAM (sh 15/16: 16 × 62256 per byte lane, CS0-15 = one 64 KB block each). The RAM card in J11 and PDS RAM add up to 8 MB more. Static RAM: no refresh. |
| `$000000-` (overlay) | ROM | ROM vectors, MAME | At reset the ROM appears at 0. The reset vector is `$0090002A`, so the CPU jumps into the `$900000` copy straight away. |
| `$900000-$93FFFF` | ROM, 256 KB | ROM vectors, MAME | Mirrored through `$9FFFFF` (MAME mirror `$0C0000`). The first ROM read here turns the overlay off and maps RAM at 0 (MAME `rom_switch_r`). |
| `$F60000-$F6FFFF` | SWIM (floppy) | ROM `$0074A`: `IWM` (`$1E0`) = `$F6E1FF` | Same layout as the Plus/SE: register n at base + n × `$200`, odd byte. |
| `$F70000-$F7FFFF` | VIA (R65C22) | ROM `$00794`: `VIA` (`$1D4`) = `$F70000` | Register n at base + n × `$200`, even byte (D8-D15). |
| `$F80000` | Test/diagnostic ROM probe | ROM `$00BDC` | The ROM reads a longword here and jumps into it if it equals `$55AAAA55`. It must read back as something else, and must not hang the bus. Not mapped in MAME. |
| `$F90000-$F9FFFF` | NCR 5380 SCSI | ROM `$00718`: `SCSIBase` (`$C00`) = `$F90000` | `SCSIDMA` (`$C04`) and `SCSIHsk` (`$C08`) = `$F90200`: pseudo-DMA window. Register n at base + n × `$10`; the ROM at `$00732` clears registers 1-4 at `$F90011-$F90041` (odd byte). |
| `$FA8000-$FAFFFF` | Video RAM, 32 KB | MAME, ROM literal refs | 640 × 400 × 1 bpp = 32000 bytes. 1 = black. No video registers. |
| `$FB0000-$FBFFFF` | ASC (Apple Sound Chip) | MAME, ROM literal refs | `+$000-+$7FF` sample RAM and FIFOs, `+$800-+$82F` control and wavetable registers. |
| `$FC0000-$FCFFFF` | PDS expansion ID | ROM `$02110`, `$0215C`; MAME `config_r` | The ROM reads the odd bytes at `$FC0001-$FC001F` and compares them to a table. MAME returns `$FFFF` (no PDS RAM) below 6 MB and 0 at 6 MB and above. |
| `$FD0000-$FD7FFF` | SCC read | ROM `$007DC`: `SCCRd` (`$1D8`) = `$FD0000` | |
| `$FD8000-$FDFFFF` | SCC write | ROM `$007D4`: `SCCWr` (`$1DC`) = `$FD8000` | |
| `$FE0000/$FE0002` | Normandy normal/idle timing | ROM `$158E8/$158F6` and interrupt paths, Portable Developer Notes p. 6-8 | Both ROMs access `$FE0000` for normal timing and `$FE0002` for idle. The Portable GLU routes DELAY_CS to the RAM and PDS connectors. MAME treats the range as a no-op. |
| `$FFFFF0-$FFFFFF` | Interrupt acknowledge | MAME | Autovectored interrupts. |

The Portable 1.3 control panel reads the even byte at `$FC0200` to determine whether to load its Backlight driver. The core returns `$E1` for the original Portable and `$A5` for the backlit revision. The control panel also accepts `$A3` and `$AD` as backlit IDs. See David Cook's *Portable and PowerBook 100 Technical Note* in RetroDocs.

Both ROMs test bit 3 of the low byte at `$FC0200` (ROM `$03EB2` and `$29D10`). A set bit reserves the SLIM window and caps the RAM probe at 5 MB. The core leaves this bit clear to report the absent SLIM adapter. The PowerBook 100's upper byte and other addresses in the page still read high.

## Video RAM and scanout

The FPGA uses two byte lanes in on-chip video RAM. On the 68000 bus, UDS selects the high byte at the even address and LDS selects the low byte at the odd address. Scanout reads the first 16,000 words in order, 40 per row and MSB first.

The MiSTer raster runs at 31.3344 MHz with 1220 × 427 totals and a 60.1497 Hz refresh. The LCD interface on sheet 6 shows an 8-bit panel data bus and a 16 MHz video-controller input. The FPGA serializes the pixels for MiSTer output. [Portable schematic](../schematics/portable_m5120.pdf)

## CPU bus timing

The Guide to the Macintosh Family Hardware, 2nd ed. (pp. 205, 209 and 233), specifies one wait state for Portable system and expansion SRAM and two for ROM. The PowerBook 100 Developer Note (pp. 10–11) specifies two for ROM and zero for RAM outside PSRAM refresh. At 15.6672 MHz the core uses those nominal minimums. Its SDRAM controller can extend a cycle until an assigned CPU slot completes. PowerBook 100 PSRAM refresh and idle slowdowns have no guest-visible timing model yet. The OSD's Advanced → Fast RAM option drops the Portable's RAM wait state, as the PowerBook 100 already has. ROM timing and the 64-wait-state idle slowdown stay as they are.

Portable idle mode adds 64 CPU wait clocks to RAM and ROM acknowledgments. I/O runs at its usual timing, and the ROM selects normal timing on entry to its main interrupt handlers. PowerBook 100 documentation describes an actual CPU clock change to about 979 kHz in idle. Its timing remains at the normal minimums in the core. [Macintosh Portable Developer Notes, p. 6-8](https://oldcrap.org/wp-content/uploads/2023/04/apple-mac-portable-dev-note-1989.pdf#page=155) · [PowerBook 100 Developer Note, p. 8](https://www.bitsavers.org/pdf/apple/mac/powerbook/100/Powerbook_100_Developers_Note_1991.pdf#page=17)

VRAM has its own storage and the ASC has its own sample clock. Neither consumes the CPU's SDRAM slots. The SWIM acknowledges after its register access has completed on C16M. SCSI pseudo-DMA can still hold off acknowledgment while waiting for its target. The FPGA VIA model continues to use a synchronous E-clock cycle with `/VPA`. Apple's guide describes the physical CPU GLU clocking the VIA directly and acknowledging it with `/DTACK` (p. 128).

## Serial Communications Controller

Both boards use D8–D15 for SCC access, A1 for channel A/B and A2 for data/control (Portable schematic sheet 7 and PowerBook 100 schematic PDF page 7). The CPU GLU holds off the next SCC cycle for at least 1.8 µs after the last one. The FPGA rounds that interval up to 57 system clocks and captures each upper-lane access once. The ROM uses the read/write halves shown above. The core uses R/W throughout the page, as Snow does, because the GLU's treatment of accesses to the other half is undocumented. [Macintosh Portable Developer Notes, pp. 5-33–5-34](https://oldcrap.org/wp-content/uploads/2023/04/apple-mac-portable-dev-note-1989.pdf#page=124)

PCLK is 7.8336 MHz in the core, consistent with the Portable Developer Notes' 8 MHz description and MAME's configuration. Both schematics connect PCLK and RTxCB to the same net, so either WR14 source setting runs channel B's baud-rate generator at that rate. The Portable ROM's PCLK calibration uses a time constant of `$FFFF`, corresponding to about 8.37 ms between zero-count events. Snow uses its generic 3.672 MHz RTxC timing for both WR14 settings. Apple's general hardware overview also lists 3.672 MHz for the Portable, at odds with its model-specific note. RTxCA's routing isn't traced. The core gives it 3.672 MHz (C3.7M, 15/128 of the system clock) because the Serial Driver's baud constants assume that rate (time constant 10 = 9600 baud), so the modem port, on the MiSTer UART, runs at the rate the Mac programs. The chip is db0's 8530 (`rtl/se30_scc.v` + `rtl/se30_scc_chan.v`, from MacSE30_MiSTer_db0 24a1c9a): async, synchronous and SDLC modes, BRG, DPLL and the External/Status latches to Zilog's manual. The only edit moves PCLK and the RTxC pins out to the board. The ROM's calibration table at `$902416` (WR12/13 `$FF`, WR14 `$03`, WR15 `$02`, Reset Ext/Status, WR1 `$01`) enables the BRG before Zero Count, which matters because Zero Count reads 1 while the BRG is off. Modem-port handshake: HSKi is UART_CTS and the Mac's DTR (HSKo) is UART_RTS. The printer port (channel B) has no pins. [Portable Developer Notes, p. 6-11](https://oldcrap.org/wp-content/uploads/2023/04/apple-mac-portable-dev-note-1989.pdf#page=158) · [Macintosh Hardware Overview, p. 53](https://bitsavers.trailing-edge.com/pdf/apple/mac/functionalTechnologies/Macintosh_Hardware_Overview_Feb91.pdf#page=58)

## Interrupts

SCC and ASC share `/IPL1`. The CPU GLU suppresses VIA's `/IPL0` while `/IPL1` is asserted. The Misc GLU drives the programmer switch on `/IPL2` independently. The CPU autovectors to level 1 for VIA, level 2 for SCC or ASC, and levels 4, 5, or 6 for the switch alone, with VIA, or with SCC/ASC respectively. [Guide to the Macintosh Family Hardware, 2nd ed., p. 95](https://vintageapple.org/inside_o/pdf/Guide_to_Macintosh_Family_Hardware_2nd_Edition_1990.pdf#page=134)

## Apple Sound Chip

The Portable uses the discrete ASC with version `$00`. Its two 1 KiB PCM FIFOs share sample memory with four 512-byte wavetables. At `+$804`, reading the even byte acknowledges the FIFO interrupt. A word access transfers the even byte on UDS and the odd byte on LDS. [Apple hardware guide](https://vintageapple.org/inside_o/pdf/Guide_to_Macintosh_Family_Hardware_2nd_Edition_1990.pdf) · [MAME ASC](https://github.com/mamedev/mame/blob/master/src/devices/sound/asc.cpp)

Both local ROMs install `$FB0000` at low-memory `$CC0` near ROM offset `$00470`. The startup sound routine at `$04ABA-$04BB8` probes the version byte, fills sample RAM, selects mode 2, and writes the wavetable increments with word stores. The ASC setup at `$02710` selects FIFO mode and clears and reads back the FIFO registers.

The FPGA mixes signed ASC PCM with CD-DA per channel. It approximates the Sony volume stage with linear gain. FIFO playback and continuous wavetable synthesis are implemented. Companding, recording, and one-shot wavetable control are outside this increment. Run the focused bus, playback, and interrupt fixture with `sh sim/asc/run.sh` using Icarus Verilog.

In FIFO mode, a channel latches a full flag when a write brings it to 1,024 bytes and a half-full flag when playback drains it to 512 bytes. Reading `+$804` acknowledges and clears the flags. Clearing the FIFO through `+$803` discards queued samples without setting those flags. Wavetable mode averages all four voices and sends the same sample to both outputs. The ASC holds the last output in off mode. These behaviors follow Snow's original ASC model. Snow's FIFO clear and half-full changes cite ASCTester measurements on a Macintosh IIci.

## VIA wiring

From MAME's header comment and the J21 PMGR connector on sh 2:

- Port A: 8-bit data bus to the PMU.
- Port B: 0 PMU REQ, 1 PMU ACK, 2 VIA_TEST, 3 MODEM, 5 HDSEL, 6 STEREO, 7 SCC REQ.
- CA1: 60.15 Hz (VBL), CA2: 1-second clock from the PMU, CB1: PMU interrupt (PMINT), CB2: SCSI IRQ.

## Clocks

- CPU: 15.6672 MHz (sh 5 shows the 31.3344 MHz oscillator G1 into the GLU, which divides it by 2).
- VIA: CPU clock / 20 (783.36 kHz). SCC: CPU / 2. ASC and SWIM: CPU clock.
- Display: 60.15 Hz, 640 × 400 visible.
- PMU (M50753): 3.93216 MHz.

## Read values that differ from MAME (reviewed 2026-12-01, kept as they are)

A sim-versus-MAME I/O log comparison (6.0.8 floppy boot, first ~4.8 s, run on MAME 0.275) found four read-value differences. None changed the ROM's path, and in each case MAME's value is an artifact of the emulator rather than evidence about the hardware, so the core keeps its own. The code behind all four (`macprtb.cpp` map and VIA port handlers, `swim1.cpp` reads, `z80scc.cpp` RR2) is unchanged in MAME 0.289, so the conclusions hold there too:

- **Unmapped reads** (`$FE0000`, `$F80000-$F80088`): MAME reads `$0000`, the core `$FFFF`. MAME's 0 is just its default for `noprw()` and unmapped space. The ROM only uses `$FE0000` as a timed dummy access, and the `$F80000` probe only needs something other than `$55AAAA55`. On the real machine the CPU GLU answers every address with /DTACK (VPA for `$FF0000-$FFFFFF`), so there is no bus error, and a read from empty space "fetches meaningless data from an undriven bus" (Guide to the Macintosh Family Hardware, 2nd ed., ch. 3, Portable address map). Both `$0000` and `$FFFF` are valid models of that.
- **VIA port A / port B input bits** (PA5 `$A7` vs `$87`; PB5 1 vs 0): MAME's `via_in_a` returns the PMU's last P2 latch whatever its direction register says, and `via_in_b` hard-codes undriven bits to 0. The core models the shared bus: a pin neither side drives floats high.
- **SWIM data register** (core `$80`, MAME `$00` at the same access): `se30_swim.v` follows the IWM spec ($FF with the motor off, otherwise the read latch) and is proven on the SE/30 core. With the motor on, the value read depends on where the read falls against the bit stream, so the difference is most likely timing, not a wrong idle value.
- **SCC channel B RR2** (core `$06`, MAME `$00`): the Z8530 returns the status-modified vector from RR2B regardless of WR9 VIS, with "no interrupt pending" encoded as 011 in V3-V1, so `$06` from a base vector of 0 is right. MAME's `z80scc` quotes the same rule but modifies the vector only when an interrupt is pending, so with none it returns WR2 unmodified (`$00`).

## Open questions

- Unmapped-access behaviour is settled (always /DTACK, undriven data; see above). What RAM sizing reads back from an empty RAM block is still open.
- Which RAM sizes the GLU decodes and where the card and PDS RAM sit within `$100000-$8FFFFF`. Read the M5126 RAM card sheet and sh 7 (CS0-15 decode) before building the RAM controller.
- SCSI pseudo-DMA address bits and DRQ/DTACK handshake (GLU DRQ and DACK pins, sh 5 and sh 9). The core takes A9 as DACK (Snow) and makes a DACK access wait for DRQ before DTACK, as on the SE (`rtl/dataController_top.sv`); the schematic isn't checked yet. MAME also feeds the 53C80's DRQ to VIA CA1, but its own header lists CA1 as the 60 Hz clock and Snow wires nothing else there, so the core leaves CA1 on VBL.
