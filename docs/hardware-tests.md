# Hardware test log

The user's results from MiSTer play-tests, newest first. This file is the permanent record: handoffs are overwritten each session, and details kept only there have been lost before. Add each test here as it is reported, with exact wording and screenshots in `docs/hw/`.

The user runs the same two tests every time unless noted:

- **Floppy:** System Tools 6.0.8 (`System Tools.dsk`) in the internal drive, no SCSI disk.
- **SCSI:** Mac OS 7.5 on a SCSI hard disk image (volume "Macintosh HD").

## A10 (0f64473, VIA PB4 drive select), 2026-12-01

- Floppy: reaches the Finder. The phantom second "System Tools" icon is gone; only one System Tools icon shows.
- SCSI: now boots to the Finder (on A09 and earlier it hung early in the loading bar). The desktop shows "Macintosh HD" only.
- Both: the Disk Init dialog repeats forever, exactly: **"This disk is unreadable: Do you want to initialize it?"** with buttons **Eject** (default) and **Initialize**. The dialogs come in pairs: two back to back, then about 2 seconds, then two more, and so on. This makes the machine unusable. Screenshots: [floppy](hw/A10-floppy-608-unreadable.webp), [SCSI](hw/A10-scsi-75-unreadable.webp).

## A09 (1b6bd60, SCC fix) and earlier

- Floppy: reaches the Finder, then a phantom second "System Tools" icon appears, and the same repeating "This disk is unreadable: Do you want to initialize it?" dialogs.
- SCSI: Mac OS 7.5 hangs early in the loading bar.
