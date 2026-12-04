//
// addrDecoder.v -- Macintosh Portable address decode (the CPU GLU's job on
// the real board). See docs/memory-map.md for where each base comes from.
//
//   $000000-$8FFFFF  RAM, ramMB megabytes from 0 (1-9 MB)
//   $000000-$03FFFF  ROM overlay while memoryOverlayOn (RAM above it)
//   $900000-$9FFFFF  ROM, 256K mirrored; any access ends the overlay
//   $F60000-$F6FFFF  SWIM, register n at +n*$200, odd byte
//   $F70000-$F7FFFF  VIA, register n at +n*$200, even byte
//   $F80000-$F8FFFF  diagnostic ROM probe: no device, reads float high
//   $F90000-$F9FFFF  NCR 5380 SCSI, pseudo-DMA from $F90200
//   $FA8000-$FAFFFF  video RAM, 32K
//   $FB0000-$FBFFFF  ASC
//   $FC0000-$FCFFFF  PDS expansion ID, read only
//   $FD0000-$FD7FFF  SCC read
//   $FD8000-$FDFFFF  SCC write
//   $FE0000-$FEFFFF  CPU GLU wait-state control, read data floats high
//   $FFFFF0-$FFFFFF  interrupt acknowledge (decoded from FC, not here)
//
// Anything else (including RAM above ramMB) raises selectNone instead.
//

module addrDecoder(
	input [23:0] address,
	input _cpuAS,
	input memoryOverlayOn,
	input [3:0] ramMB,          // installed RAM, 1-9 MB
	output reg selectRAM,
	output reg selectROM,
	output reg selectOverlayOff, // ROM access at $9xxxxx: drop the overlay
	output reg selectSWIM,
	output reg selectVIA,
	output reg selectSCSI,
	output reg selectVRAM,
	output reg selectASC,
	output reg selectPDSID,
	output reg selectSCC,
	output selectNone           // cycle with no device: reads return $FFFF
);

	wire as = !_cpuAS;

	// RAM ends at ramMB megabytes; A23-A20 count megabytes
	wire inRAM = address[23:20] < ramMB;
	// the overlay covers the 256K ROM image at the bottom of the map
	wire inOverlay = memoryOverlayOn && address[23:18] == 6'd0;

	always @(*) begin
		selectRAM = 0;
		selectROM = 0;
		selectOverlayOff = 0;
		selectSWIM = 0;
		selectVIA = 0;
		selectSCSI = 0;
		selectVRAM = 0;
		selectASC = 0;
		selectPDSID = 0;
		selectSCC = 0;

		if (address[23:20] == 4'h9) begin
			selectROM = as;
			selectOverlayOff = as;
		end else if (address[23:20] == 4'hF) begin
			case (address[19:16])
				4'h6: selectSWIM  = as;
				4'h7: selectVIA   = as;
				4'h9: selectSCSI  = as;
				4'hA: selectVRAM  = as && address[15];
				4'hB: selectASC   = as;
				4'hC: selectPDSID = as;
				4'hD: selectSCC   = as;
				default: ;   // $F8 probe, $FE wait-state control and other open bus
			endcase
		end else if (inOverlay) begin
			selectROM = as;
		end else if (inRAM) begin
			selectRAM = as;
		end
	end

	assign selectNone = as && !(selectRAM || selectROM || selectSWIM ||
		selectVIA || selectSCSI || selectVRAM || selectASC || selectPDSID ||
		selectSCC);
endmodule
