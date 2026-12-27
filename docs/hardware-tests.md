# Hardware test log

The user's results from MiSTer play-tests, newest first. This file is the permanent record: handoffs are overwritten each session, and details kept only there have been lost before. Add each test here as it is reported, with exact wording and screenshots in `docs/hw/`.

The user runs the same two tests every time unless noted:

- **Floppy:** System Tools 6.0.8 (`System Tools.dsk`) in the internal drive, no SCSI disk.
- **SCSI:** Mac OS 7.5 on a SCSI hard disk image (volume "Macintosh HD").

## PowerBook 140 series works with sound, reported 2026-12-27

- The user: “powerbook 140 series all work and play sound now. 170 FPU not tested yet”. First report that the sound fix (f17f1e5) works on hardware. The RBF tag was not stated. A15 (built 2026-12-26 20:15) was the newest before that day.
- The user then set these aside for a retest of every PowerBook, because the CPU changed: “we need to retest all of these with our latest changes”. That is 583f360 (memory bit fields). 140_A16 (built 2026-12-27 07:56) is the first build with it.

## PowerBook 170 works, 2026-12-26

- The user: “pb170 works fine.” First hardware report for the 170, and for Bender's 68030 in this core. The RBF tag was not stated; A14 (built 2026-12-25 20:43) is the newest and the first with that CPU and the 170. Sound, sleep and FPU software were not mentioned.

## PowerBook 160 and 165 work, no sound heard, 2026-12-25

- The user: “160 works, sleep works”, “165 works, about this mac shows 165, sleep works”. First hardware report of sleep on these two. The RBF tag was not stated; A17 (built 2026-12-25 15:08) is the newest and was the one up for testing.
- The user: “i'm not sure sound works on any of our portables? i don't ever hear a chime or anything on the portables”, “i just booted several in a row, never heard a chime”. Which ones was not stated beyond the 140 (A11) and 160 families.
- Cause on the 68030 PowerBooks: the core muted its own output, see "Sound, on every 68030 PowerBook" in `docs/development.md`. Fixed in source (f17f1e5) after A11 and A17, not built yet.
- The Portable and PowerBook 100 have a different sound chip and path, without this fault: in simulation both real ROMs' chimes reach the core's output unchanged. Whether they are heard on hardware is still open. The newest Portable build is A27.

## PowerBook 145 and 145B work, 2026-12-25

- The user: “140, 145, and 145b all work, though they all report that they are 140 in 7.0.1 About This Macintosh... that might be expected behavior, who knows.” Core A11 (built 2026-12-25 15:05), confirmed by the user, who added: “these results are amazing”. First hardware report for the 145B.
- The name is what Apple documents: under 7.0.1 a 145 returns Gestalt machine 25 and the 140's name. See `docs/development.md`, "PowerBook 140, 145, 145B and 170". The Gestalt values themselves have not been read on the core yet; the user plans to with TattleTech.

## PowerBook 140 stable, 2026-12-24

- Asked whether the 140 had blacked out on A07 since the A-Train session, the user: “no, it's been stable since then.” How long it ran and on which software was not stated. The cause of the A05 blackouts is still unproven.

## PowerBook 140 blacks out at random, 2026-12-23

- The user: “MacPowerBook140 seems to just go black randomly. I have it set to never sleep or turn off the hard drive so i'm not sure it has anything to do with that, but it is definitely a pattern for a few builds now.” “i'm very certain it's been right the whole time and the core just kind of randomly blacks out and dies”. A05 was loaded on Bedroom that evening.
- The saved PRAM agrees with the user: `$70-$73` = `3C 3C 02 00`, a 15-minute timeout with "don't sleep when plugged in" set.
- The user: “pressing a key does not bring it back either.” By the PMU v2 firmware, a key wakes the Mac from sleep, and with Power on at Key press (the saved setting) a key starts it after a board reset. After a PMU power-off with the charger connected only the power button works (`$F33C`), and the core never presses it again. That leaves a PMU power-off, a stuck PMU or a dead CPU.
- Not idle sleep. The user, later the same evening: “it has nothing to do with contiguous idle time”, “i was actively moving the mouse the most recent time before i started this session”.
- Cause unknown. 3934bdd fixed a real PMU timing bug found while looking (slow battery status replies, see "A/D request" in `docs/pmu.md`), but its idle-sleep path needs 15 minutes without input, so it does not explain this. Its commit message calls it the suspected cause; that was written before the user ruled out idle time.
- Later the same evening, on Battleship: “it runs until the end of the first turn then dies”, then corrected: “Battleship crashes after the first turn”, “the blackout both happened after a crash earlier, but this most recent time, it was before i even got to start a new game”. So the crash and the blackout are two symptoms, and a crash is not needed for a blackout. The game is Battleship 1.2.2 (1992) on the 140's 40 MB disk, System 7.0.1 with System 7 Tuner. Core A05, loaded at 20:25.
- The user suspected the changed PowerBook settings, since a full system install over many disks ran without a blackout. First reported as 7.1 Pro, then corrected: “PB140 has a long install, it may not have been on 7.1 Pro, which i mixed up with 160. it was probably 7.0 that looks like what is installed.” The 140's image has 7.0.1, the 160's has 7.1. So a long install did run on the 140, presumably before the settings were changed.
- By the 140 ROM (`$88946`), the saved settings only lengthen the two sleep timeouts (15 minutes instead of 8 for the system and 4 for the disk) and skip both while plugged in (`$72` bit 1, “Stay awake when plugged in”). They turn on no extra code path. PMU v2's battery thresholds in its RAM `$72-$73` are not these PRAM bytes. Idle CPU power cycling runs with the default and the saved settings alike, after 2 seconds without activity; only `$72` bit 0 turns it off.
- The 140's disk was last written at 20:29:21 (System and Users & Groups files), PRAM saved at 20:29:24, and nothing followed by 22:02. The volume was not cleanly unmounted, so that session did not end in a normal Shut Down.
- The user then reset the 140's PRAM entirely (about 22:10) and expects no more blackouts; result pending. Idle CPU power cycling stays on after a reset (`$72` = 0), so if the blackouts stop, cycling alone is not the cause. With default settings the Mac sleeps after about 8 idle minutes: that is also a black screen, but a key should wake it. The PRAM from before the reset is kept in `local/pb140-blackout/MacPowerBook140-before-reset-20261223.nvr` (git-ignored).
- The reset did not help. The user, about 22:08: “it just happened again while trying to load the game "a-train"”. Still A05, with default PRAM (`$70-$73` = `20 10 00 00`). The disk shows that boot at 22:07:47 and its last write at 22:08:14, so the blackout came within about a minute of startup, during a program launch. That rules out the PowerBook settings and idle sleep, and makes idle power cycling unlikely. The A-Train floppy image was mounted.
- PMU v2 powers off on command `$7E` even when its `MATT` signature is wrong (confirmed in simulation), so one corrupted or out-of-step byte, or a crashed program, could cause this. Not shown on hardware. The blackout trace (`docs/development.md`) will tell these apart.
- No blackout later that night. The user: “Black screen seems gone. i played A-Train for a good 10 minutes with no issues this time.” PRAM wiped, Power on changed from Key press to Automatic and saved (23:00), booted from the usual 7.0.1 disk. No trace, since nothing went black. The user did not name the build; the file times point to A07 (on Bedroom from 22:50, PRAM saved 22:57, settings saved 23:00).
- A07 has the PMU A/D fix (3934bdd) and the blackout trace (c3f2cb2); every reported blackout with a known build was on A05, without either. So the build changed as well as the setting. By the RTL and PMU v2, the Power on setting only matters until the Mac has started: after that `power_requested` stays high in both modes. The A/D fix is therefore the better candidate, but how it would cause a power-off is not shown, and ten minutes does not prove a random fault gone.

## Mouse after the lost-count fix, 2026-12-23

- The user: “mouse is working well.” Tested on the PowerBook 160 only; the 140 and Portable are untested. RBF tag and mouse speed setting not stated; A13 (built 2026-12-22 22:19) is the first build with 5a2bab5 and 90b40b5.

## PowerBook 160 boots, 2026-12-22

- The user: “it works now, and because we were blocked here so long, it works very well already. no issues detected other than the mouse is jerky.” The RBF tag was not stated; A12 (built 20:59, after 3f9e6fb) is the first build with the slot E fix and is on both MiSTers.
- Mouse Speed Divisor was 2 in this test: “it's just a bit jerkier than it is with no scaling.” The setting was not saved, so config files don't show it.

## PowerBook 160 boot trace, 2026-12-22

- The 160 still stops at the gray screen in the ROM's serial monitor. RBF tag not stated; the bus error row format needs d79611d or later (A10). [Capture](hw/160-trace-20261222.webp), taken 19:11:44.
- Row 3: `40802310 00000001 0000000F 40802826`. Row 4: `EB02177C 00003F4E FEE00021 00030115`.
- A11 at 20:38:40 shows the same rows 3 and 4. Its build started at 19:43, before the slot E fix (3f9e6fb) was in the files, so it does not test that fix.

## System 7 boots stall; phantom disk gone (reported 2026-12-05)

- Phantom disk: “the phantom disk bug is solved, it doesn't happen anymore.” The RBF tag was unspecified.
- System 6.0.4 through 6.0.8 boot. Every System 7 tried stalls, and Extensions off doesn't help:
  - Mac OS 7.5.3 from SCSI or CD: stops about 5-10% into the progress bar.
  - Mac OS 7.5.3 from floppy: sat at Welcome to Macintosh, then after a long time showed a new progress bar and reached the desktop.
  - System 7.0.1 installer floppy: stops at Welcome to Macintosh.
  - System 7.1.1 installer floppy: stops at the desktop before icons, menus or windows are drawn.
- At the desktop the machine is not frozen: the cursor follows the trackball, but nothing else advances. The user: “it is very slow but i'm not thinking it is ever going to advance further than chilling on the desktop with a mobile mouse cursor.”
- Reference: MAME 0.289 `macprtb` at 2 MB boots the same System 7.0.1 Install 1 floppy to “Welcome to the Apple Installer” by about 80 s emulated (Welcome to Macintosh at about 31-50 s, menu bar at about 55 s). At 1 MB, 7.0.1 and 7.1 both say they need more memory.

## System 6.0.8 About the Finder at 9 MB (reported 2026-12-04)

- The user reported that Apple menu → About the Finder consistently crashes on `LC608LC.hda` with 9 MB expected. The [MiSTer screenshot](hw/system-608-about-finder-9mb.png) shows “Sorry, a system error occurred. Memory Manager error”. The RBF tag and latched RAM size were unspecified.
- MAME 0.289 (`macprtb`, original Portable ROM) booted fresh copies of the archived `LC608LC.hda` as a SCSI disk. At 9 MB the same menu showed the same bomb dialog and `$0AF0` held `$0021` (33, `negZcbFreeErr`). At 8 MB the About window opened, showing System 6.0.8, Finder 6.1.8 and 8,192K total. [Apple's system error reference](https://dev.os9.ca/techpubs/mac/pdf/Operating_System_Utilities/System_Error.pdf#page=9)
- A report from a physical 9 MB Macintosh Portable M5120 describes the same System 6.0.8 error and a workaround using a RAM disk of at least 1 MB. The original Portable's 9 MB RAM address range is documented by Apple. Use 8 MB and Apply and reset for this System 6 image. The 8 MB setting on MiSTer and the RAM disk workaround on this image remain unverified. [Physical Portable report](https://tinkerdifferent.com/threads/dynamic-engineering-portable-pds-ram-card.5086/#post-44876) · [Apple hardware guide](https://vintageapple.org/inside_o/pdf/Guide_to_Macintosh_Family_Hardware_2nd_Edition_1990.pdf#page=244)

## Snow reference test (reported 2026-12-04)

- With the original Macintosh Portable ROM, the user ran System 6.0.4 from 800K floppies and successfully inserted and formatted a floppy in Snow. No floppy issues were reported during this test.
- The executable version and a matching Snow boot from System 7.5 SCSI with an empty internal drive are unverified.

## Internal floppy disconnect test (reported 2026-12-04)

- The user reports that booting from SCSI with the internal floppy disconnected cleared the recurring dialog: “um, that worked immediately. so, now we can actually test the machine.”
- The user also confirmed the connected result: “we know for sure the floppy, when connected, does the phantom disk issue.”
- The external floppy mechanism has been disabled in source since `cf02c01`. The diagnostic setting was added in `6bb1a0e`. The exact RBF tag was unspecified.

## A10 (8594e17, VIA PB4 drive select), 2026-12-01

- Floppy: reaches the Finder. The phantom second "System Tools" icon is gone; only one System Tools icon shows.
- SCSI: now boots to the Finder (on A09 and earlier it hung early in the loading bar). The desktop shows "Macintosh HD" only.
- Both: the Disk Init dialog repeats forever, exactly: **"This disk is unreadable: Do you want to initialize it?"** with buttons **Eject** (default) and **Initialize**. This makes the machine unusable. Screenshots: [floppy](hw/A10-floppy-608-unreadable.webp), [SCSI](hw/A10-scsi-75-unreadable.webp).
- The dialogs come one after another and never overlap, often the next one instantly. On first report they seemed to come in pairs (two back to back, then about 2 seconds); on closer play the pairing seems to show only on the SCSI boot, and the user is not sure of it. Don't lean on the pairing.
- Floppy 2 (OSD slot S3) has never had an image mounted in any test. The user does not want a second drive attached during development, and believed it was disabled; the build still has `EXT_DRIVE(1)` and the OSD entry. Don't change that without the user's go-ahead.
- Reference: MAME 0.275 macprtb booting the same 6.0.8 image shows no unreadable dialog by 70 s (only its own PB4 phantom), so the dialog comes from the core. Re-run on MAME 0.289 (2026-12-01): the same result, the Finder with two System Tools icons and no dialog at 70 s.

## A09 (1f4efaa, SCC fix) and earlier

- Floppy: reaches the Finder, then a phantom second "System Tools" icon appears, and the same repeating "This disk is unreadable: Do you want to initialize it?" dialogs.
- SCSI: Mac OS 7.5 hangs early in the loading bar.
