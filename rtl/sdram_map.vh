//
// sdram_map.vh -- SDRAM region map in words; regions must not overlap and
// bases are added to payloads (low bits zero below the payload width).
//
`ifndef SDRAM_MAP_VH
`define SDRAM_MAP_VH

// Mac RAM, mapped straight into the 68000's address space. The Portable
// takes up to 9MB, so the region is 16MB.
`define SDRAM_RAM_BASE     25'h0000000

// Floppy image staging, 8MB.
`define SDRAM_DISK_BASE    25'h0800000

// Legacy boot ROMs have 512 KiB slots. The 1 MiB Jaws ROM starts 2 MiB
// above this base, after all four legacy slot offsets. Niagara follows it.
`define SDRAM_ROM_BASE     25'h0C00000
`define SDRAM_JAWS_ROM     25'h0D00000
`define SDRAM_NIAGARA_ROM  25'h0D80000
`define SDRAM_VSC_VRAM     25'h0E00000

// Byte offsets of each floppy image within the disk region; word = base+off/2.
// 4 MiB per drive, with ROM slots above the floppy region.
`define DSK_INT_BYTE_OFF   23'h000000
`define DSK_EXT_BYTE_OFF   23'h400000

`endif
