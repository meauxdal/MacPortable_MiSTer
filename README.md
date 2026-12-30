# Macintosh Portable for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A work-in-progress core for the Apple Macintosh Portable (1989), its backlit revision and the PowerBook 100, originally forked from [MacPlus_MiSTer](https://github.com/MiSTer-devel/MacPlus_MiSTer). It runs the real Mac ROM and the real Power Manager firmware. The Portable can boot to the System 7.5 Finder from SCSI with the internal floppy disconnected in the OSD.

## ROMs

Each core looks in its own directory under `/media/fat/games`. Install all seven raw images once to switch between the machines without replacing files. For a single machine, install its system ROM and matching PMU firmware. Use a Main build with Macintosh media support for the `MacPowerBook` prefix.

| Directory | File | Machine or firmware | Size | SHA-1 |
|---|---|---|---:|---|
| MacPortable | boot0.rom | Portable M5120 and M5126 (96CA3846) | 256 KiB | `79b468b33fc53f11e87e2e4b195aac981bf0c0a6` |
| MacPortable | boot1.rom | PowerBook 100 (96645F9C) | 256 KiB | `7f3acf40b1f63612de2314a2e9fcfeafca0711fc` |
| MacPortable | boot2.rom | PMU v1 for either system | 6 KiB | `29d2fca7426c31f2b9334832ed3d257974a61bb1` |
| MacPowerBook140 | boot0.rom | Jaws (420DBFF3) | 1 MiB | `7a8ee468d16e64f2ad10cb8d1a45e6f07cc9e212` |
| MacPowerBook140 | boot2.rom | PMU v2 | 6 KiB | `7c096324763cfc8d2024893b3e8493b7729b3a92` |
| MacPowerBook160 | boot0.rom | Niagara (E33B2724) | 1 MiB | `c0510682ae6d973652d7e17f3c3b27629c47afac` |
| MacPowerBook160 | boot2.rom | PMU v3 | 6 KiB | `fc312cbfd407c6f0248c6463910e41ad6b5b0daa` |

Run `python scripts/powerbook-firmware.py "path/to/originals" local --install all` with an existing staging directory named `local`. The tool checks sizes and SHA-1s before writing, creates the three family directories and refuses to overwrite files. Replace `all` with one directory name to stage just that family.

The OSD shows **Check** messages when a required transfer is missing or malformed. The FPGA checks word addresses and lengths. Use the tool to verify contents, since a wrong ROM of the correct size can still load. Niagara slot 1 is reserved for future 165c/180c video firmware.

## Build targets

- `MacPortable.qpf` supports Portable and PB100. For M5126 set **Audio & Video → Portable LCD** to **Backlit**, then **Apply and reset**.
- `MacPowerBook140.qpf` covers the Jaws board with the internal LCD and guest Econo mode. Set **Model** and then **Apply and reset**: PowerBook 140 (15.6672 MHz, 2 MB), 145 (25 MHz, 2 MB), 145B (25 MHz, 4 MB) or 170 (25 MHz, 4 MB, 68882). All four work on hardware; System 7.0.1 calls the first three a PowerBook 140, as Apple documents. Output goes to `output_files_powerbook140`.
- `MacPowerBook160.qpf` covers the 4 MB Niagara board. Set **Model** and then **Apply and reset**: PowerBook 160 (25 MHz) or 165 (33 MHz, [paced](docs/development.md#powerbook-160-165-and-180)). The 180 (33 MHz, 68882) is a build option. The 160 and 165 work on hardware, sleep included; the 180 has not been tried. Start with **Audio & Video → Monitor** set to **Off** for the LCD, then select **VGA** and **Apply and reset** for external scanout. Output goes to `output_files_powerbook160`. Timing closure remains open.

Both standalone 030 builds are experimental. Check saved settings and remount the appropriate PRAM image after changing core names. PRAM is on host slot 2 in all three cores. Builds before December 22, 2026 used slot 6 (Portable) or 8 (030 models), so pick the PRAM image once more after updating. An image picked while the Mac runs is loaded by **Apply and reset**; the menu shows **Changes pending** until then.

## Use

The Portable has no power switch: after loading the core, press a key to turn it on. To skip that, set **Advanced → Power on** to **Automatic**.

**Floppy 1** is the internal drive and **Floppy 2** is the external drive. **Floppy write** is **Off** by default, so the Mac sees every disk as locked. Set it to **On** to let the Mac write to either drive. It takes effect right away, or half a second after a write in progress ends. Images MiSTer opens read-only stay protected.

**HDD 0** and **HDD 1** use SCSI IDs 0 and 1. **CD** uses SCSI ID 3.

**Input → Mouse speed** applies immediately. **Normal** (the default) passes the mouse through unscaled. **/2**, **/4** and **/8** slow the pointer for high-resolution mice.

**Advanced → Fast RAM** removes the RAM wait state, so RAM runs with zero wait states as on the PowerBook 100. ROM keeps its two. It is off by default, which matches the original Portable, and takes effect on **Apply and reset**.

Development notes are in [docs/development.md](docs/development.md).

## License

This core is distributed under the GNU General Public License, version 2 or (at your option) any later version; see [LICENSE](LICENSE). Individual files keep the notices of their authors.

Files written for this core, such as the PowerBook board (`rtl/pb030_*`), the Power Manager (`rtl/pmu/`), Portable video, floppy glue, ADB, the simulation benches and the tools, are Copyright (C) 2026 Elle Ball and carry an `SPDX-License-Identifier: GPL-2.0-or-later` header.

Other people's work in this repository:

- This core was originally forked from [MacPlus_MiSTer](https://github.com/MiSTer-devel/MacPlus_MiSTer) by Sorgelig, danielb0 and contributors (Alan Steremberg, ElectronAsh, Jordi Sesmero, William Clemens, darylrichards and jackyangantelope). The base core and the `sys` framework come from it, including `MacPortable.sv` and `MacPowerBook140.sv`, which are derived from its top level.
- The `se30_*` modules, `rtl/fpu/` and the 68030 additions in `rtl/tg68k/` come from db0's MacSE30_MiSTer core.
- TG68K is by Tobias Gubener.
- The 68030 in `rtl/cpu/mc68030/` is Bender's, from [MacIIfx_MiSTer](https://github.com/bender65816/MacIIfx_MiSTer), under the GNU General Public License, version 3 or later ([its LICENSE](rtl/cpu/mc68030/LICENSE)). `mc68030_top.sv` and `mc68030_cache_biu.sv` there have our fixes, and `rtl/cpu/mc68030_top_trace.sv` is a modified copy. A core built with it, which `MacPowerBook140` is, can only be distributed under version 3 or later.
- The Power Manager's 740 CPU follows the behaviour of MAME's m6502 and m5074x devices (BSD-3-Clause). `rtl/pmu/m740_cycles.vh` is generated from MAME's 740 microcode listings by `tools/m740_cycles.py`.
