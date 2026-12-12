# Macintosh Portable for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A work-in-progress core for the Apple Macintosh Portable (1989), its backlit revision and the PowerBook 100, based on MacPlus_MiSTer. It runs the real Mac ROM and the real Power Manager firmware. The Portable can boot to the System 7.5 Finder from SCSI with the internal floppy disconnected in the OSD.

## ROMs

Put these files in `/media/fat/games/MacPortable`:

Build `MacPortable.qpf` or `MacPortable_TV525.qpf` for the Portable and PowerBook 100. Build `MacPowerBook.qpf` or `MacPowerBook_TV525.qpf` for the 68030 models. The TV525 revisions output 480i from the built-in LCD image. Both families use the same firmware directory.

For PowerBook 140 bring-up, open `MacPowerBook140.qpf`. It uses a dedicated MiSTer top, the 2 MiB Jaws configuration, and the internal LCD. The CPU runs at nominal 15.6672 MHz with the guest's Econo mode available. The standalone core identifies itself as `MacPowerBook` and loads the Jaws `boot3.rom` pair from `/media/fat/games/MacPowerBook`. Macintosh disk and CD image handling requires a MiSTer Main build that recognizes the `MacPowerBook` name. The project writes to `output_files_powerbook140`.

For PowerBook 160 bring-up, open `MacPowerBook160.qpf`. The project selects the 25 MHz, 4 MiB Niagara model with its grayscale LCD and VSC external video. It uses the same `MacPowerBook` host name and requires a full `boot3.rom` in `/media/fat/games/MacPowerBook`. Start with **Video → Niagara monitor (reset)** set to **Off** for the LCD, then select **VGA** and **Apply and reset** to test external scanout. The project writes to `output_files_powerbook160`. Fit, timing and guest boot still need validation.

| File | ROM | Size | MD5 |
| --- | --- | --- | --- |
| `boot0.rom` | Macintosh Portable, ROM `96CA3846` | 256 KB | `29cbf05694b611b9d340dceabc91600a` |
| `boot1.rom` | PowerBook 100, ROM `96645F9C` | 256 KB | `dd390f7c86a730caac46fd522f8b2665` |
| `boot2.rom` | Power Manager (PMU) firmware, Portable / PowerBook 100 | 6 KB | `984fdc07ffdeeddd444ac3e8560835a3` |

The Portable/PowerBook 100 RBF needs `boot2.rom` and the system ROM for the selected model. Portable uses `boot0.rom` and PowerBook 100 uses `boot1.rom`.

Both Macintosh Portable LCD revisions use `boot0.rom`. Set **Portable LCD** to **Backlit** for the M5126 and reset to apply it. The setting changes the model ID read by the Portable control panel.

`python scripts/powerbook-firmware.py "path/to/originals" local` verifies original images by SHA-1 and generates each available boot slot in an existing local directory. Use `--slot 0 --slot 2` to require only the Portable files or `--slot 1 --slot 2` for the PowerBook 100. The tool leaves existing files in place.

The 68030 PowerBooks under development use `boot3.rom`. Its layout is Jaws system ROM (`420DBFF3`), PMU v2, Niagara system ROM (`E33B2724`), PMU v3, with no padding. Each system ROM is 1 MiB and each PMU ROM is 6 KiB. Use `--slot 3 --jaws-only` for the 140, 145, 145B and 170 when Niagara originals are unavailable. The 160, 165 and 180 use the full file.

In the 68030 RBF, choose **Model**, then **Apply and reset**. The default is PowerBook 140. This family has one floppy drive and uses the **68030 PowerBook PRAM image** entry. The standard RBF also offers **Niagara monitor** for models 160, 165 and 180. Guest boot, FPGA fit and timing still need validation.

## Use

The Portable has no power switch: after loading the core, press a key to turn it on. To skip that, set OSD "Power on" to Automatic.

**Floppy 1** is the internal drive and **Floppy 2** is the external drive. **Floppy Write Protect** applies to either drive the next time an image is mounted. To unlock a writable image, eject it in the Mac, set **Floppy Write Protect** to **Off**, and remount it. Images MiSTer opens read-only stay protected.

**Advanced → Mouse Speed Divisor** applies immediately. Smaller numbers move the pointer farther. The default is **8**, and the full range is **1/4** (fastest) through **12** (slowest).

**Advanced → Fast RAM** removes the RAM wait state, so RAM runs with zero wait states as on the PowerBook 100. ROM keeps its two. It is off by default, which matches the original Portable, and takes effect on **Apply and reset**.

Development notes are in [docs/development.md](docs/development.md).
