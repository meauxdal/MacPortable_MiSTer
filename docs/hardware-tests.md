# Hardware test log

The user's results from MiSTer play-tests, newest first. This file is the permanent record: handoffs are overwritten each session, and details kept only there have been lost before. Add each test here as it is reported, with exact wording and screenshots in `docs/hw/`.

The user runs the same two tests every time unless noted:

- **Floppy:** System Tools 6.0.8 (`System Tools.dsk`) in the internal drive, no SCSI disk.
- **SCSI:** Mac OS 7.5 on a SCSI hard disk image (volume "Macintosh HD").

## Snow reference test (reported 2026-12-04)

- With the original Macintosh Portable ROM, the user ran System 6.0.4 from 800K floppies and successfully inserted and formatted a floppy in Snow. No floppy issues were reported during this test.
- The executable version and a matching Snow boot from System 7.5 SCSI with an empty internal drive are unverified.

## Internal floppy disconnect test (reported 2026-12-04)

- The user reports that booting from SCSI with the internal floppy disconnected cleared the recurring dialog: “um, that worked immediately. so, now we can actually test the machine.”
- The user also confirmed the connected result: “we know for sure the floppy, when connected, does the phantom disk issue.”
- The external floppy mechanism has been disabled in source since `56bad80`. The diagnostic setting was added in `eaff1ec`. The exact RBF tag was unspecified.

## A10 (0f64473, VIA PB4 drive select), 2026-12-01

- Floppy: reaches the Finder. The phantom second "System Tools" icon is gone; only one System Tools icon shows.
- SCSI: now boots to the Finder (on A09 and earlier it hung early in the loading bar). The desktop shows "Macintosh HD" only.
- Both: the Disk Init dialog repeats forever, exactly: **"This disk is unreadable: Do you want to initialize it?"** with buttons **Eject** (default) and **Initialize**. This makes the machine unusable. Screenshots: [floppy](hw/A10-floppy-608-unreadable.webp), [SCSI](hw/A10-scsi-75-unreadable.webp).
- The dialogs come one after another and never overlap, often the next one instantly. On first report they seemed to come in pairs (two back to back, then about 2 seconds); on closer play the pairing seems to show only on the SCSI boot, and the user is not sure of it. Don't lean on the pairing.
- Floppy 2 (OSD slot S3) has never had an image mounted in any test. The user does not want a second drive attached during development, and believed it was disabled; the build still has `EXT_DRIVE(1)` and the OSD entry. Don't change that without the user's go-ahead.
- Reference: MAME 0.275 macprtb booting the same 6.0.8 image shows no unreadable dialog by 70 s (only its own PB4 phantom), so the dialog comes from the core. Re-run on MAME 0.289 (2026-12-01): the same result, the Finder with two System Tools icons and no dialog at 70 s.

## A09 (1b6bd60, SCC fix) and earlier

- Floppy: reaches the Finder, then a phantom second "System Tools" icon appears, and the same repeating "This disk is unreadable: Do you want to initialize it?" dialogs.
- SCSI: Mac OS 7.5 hangs early in the loading bar.
