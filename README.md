# Macintosh Portable for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A work-in-progress core for the Apple Macintosh Portable (1989), its backlit revision and the PowerBook 100, based on MacPlus_MiSTer. It runs the real Mac ROM and the real Power Manager firmware. The Portable can boot to the System 7.5 Finder from SCSI with the internal floppy disconnected in the OSD.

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

Run `python scripts/powerbook-firmware.py "path/to/originals" local --install all` with an existing staging directory named `local`. The tool checks sizes and SHA-1s before writing, creates the three directories and refuses to overwrite files. Replace `all` with one directory name to stage just that family. For a partial Portable installation, use an existing `MacPortable` output directory and `--slot 0 --slot 2` for Portable or `--slot 1 --slot 2` for PB100.

The OSD shows **Check** messages when a required transfer is missing or malformed. The FPGA checks word addresses and lengths. Use the tool to verify contents, since a wrong ROM of the correct size can still load. The files under `releases/boot*.rom` do not match the Portable images above. Both standalone 030 cores ignore slots 1 and 3. Niagara slot 1 is reserved for future 165c/180c video firmware.

## Build targets

- `MacPortable.qpf` and `MacPortable_TV525.qpf` support Portable and PB100. For M5126 set **Portable LCD** to **Backlit** and reset. TV525 outputs 480i from the LCD image.
- `MacPowerBook140.qpf` targets the 2 MiB Jaws board with the internal LCD, nominal 15.6672 MHz CPU and guest Econo mode. Output goes to `output_files_powerbook140`.
- `MacPowerBook160.qpf` targets the 25 MHz, 4 MiB Niagara board. Start with **Video → Niagara monitor (reset)** set to **Off** for the LCD, then select **VGA** and **Apply and reset** for external scanout. Output goes to `output_files_powerbook160`. Timing closure remains open.

Both standalone 030 builds are experimental. Check saved settings and remount the appropriate PRAM image after changing core names. Portable uses PRAM slot 6 and the 030 models use slot 8.

### Older and combined builds

Keep `MacPowerBook/boot3.rom` for older standalone RBFs. The combined `MacPowerBook.qpf` and `MacPowerBook_TV525.qpf` projects still use `MacPortable/boot3.rom` and **Model → Apply and reset**. The flat-output tool option `--slot 3` packs the Jaws system ROM, PMU v2, Niagara system ROM and PMU v3 without padding. It falls back to the Jaws pair if Niagara is unavailable. Use `--slot 3 --jaws-only` to force that shorter file. Niagara requires the full pack.

## Use

The Portable has no power switch: after loading the core, press a key to turn it on. To skip that, set OSD "Power on" to Automatic.

**Floppy 1** is the internal drive and **Floppy 2** is the external drive. **Floppy Write Protect** applies to either drive the next time an image is mounted. To unlock a writable image, eject it in the Mac, set **Floppy Write Protect** to **Off**, and remount it. Images MiSTer opens read-only stay protected.

**Advanced â†’ Mouse Speed Divisor** applies immediately. Smaller numbers move the pointer farther. The default is **8**, and the full range is **1/4** (fastest) through **12** (slowest).

**Advanced â†’ Fast RAM** removes the RAM wait state, so RAM runs with zero wait states as on the PowerBook 100. ROM keeps its two. It is off by default, which matches the original Portable, and takes effect on **Apply and reset**.

Development notes are in [docs/development.md](docs/development.md).
