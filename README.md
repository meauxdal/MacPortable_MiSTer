# Macintosh Portable for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A work-in-progress core for the Apple Macintosh Portable (1989), its backlit revision and the PowerBook 100, based on MacPlus_MiSTer. It runs the real Mac ROM and the real Power Manager firmware. The Portable can boot to the System 7.5 Finder from SCSI with the internal floppy disconnected in the OSD.

## ROMs

Put these files in `/media/fat/games/MacPortable`:

| File | ROM | Size | MD5 |
| --- | --- | --- | --- |
| `boot0.rom` | Macintosh Portable, ROM `96CA3846` | 256 KB | `29cbf05694b611b9d340dceabc91600a` |
| `boot1.rom` | PowerBook 100, ROM `96645F9C` | 256 KB | `dd390f7c86a730caac46fd522f8b2665` |
| `boot2.rom` | Power Manager (PMU) firmware, Portable / PowerBook 100 | 6 KB | `984fdc07ffdeeddd444ac3e8560835a3` |

`boot2.rom` is always needed. Of the other two, you only need the one for the model picked in the OSD (Model: Portable uses `boot0.rom`, PowerBook 100 uses `boot1.rom`).

Both Macintosh Portable LCD revisions use `boot0.rom`. Set **Portable LCD** to **Backlit** for the M5126 and reset to apply it. The setting changes the model ID read by the Portable control panel.

`python scripts/powerbook-firmware.py "path/to/originals" local` verifies original images by SHA-1 and generates each available boot slot in an existing local directory. Use `--slot 0 --slot 2` to require only the Portable files or `--slot 1 --slot 2` for the PowerBook 100. The tool leaves existing files in place.

The 68030 PowerBooks under development use `boot3.rom`. Its layout is Jaws system ROM (`420DBFF3`), PMU v2, Niagara system ROM (`E33B2724`), PMU v3, with no padding. Each system ROM is 1 MiB and each PMU ROM is 6 KiB. Use `--slot 3 --jaws-only` for the 140, 145, 145B and 170 when Niagara originals are unavailable. The 160, 165 and 180 use the full file.

Choose **68030 PowerBook**, then **Apply and reset**. These models use the separate **68030 PowerBook PRAM image** entry. The internal display paths are implemented. Guest boot and MiSTer timing still need validation, and Niagara external display support currently covers register access and open monitor sense lines.

## Use

The Portable has no power switch: after loading the core, press a key to turn it on. To skip that, set OSD "Power on" to Automatic.

**Floppy 1** is the internal drive and **Floppy 2** is the external drive. **Floppy Write Protect** applies to either drive the next time an image is mounted. To unlock a writable image, eject it in the Mac, set **Floppy Write Protect** to **Off**, and remount it. Images MiSTer opens read-only stay protected.

**Advanced → Mouse Speed Divisor** applies immediately. Smaller numbers move the pointer farther. The default is **8**, and the full range is **1/4** (fastest) through **12** (slowest).

**Advanced → Fast RAM** removes the RAM wait state, so RAM runs with zero wait states as on the PowerBook 100. ROM keeps its two. It is off by default, which matches the original Portable, and takes effect on **Apply and reset**.

Development notes are in [docs/development.md](docs/development.md).
