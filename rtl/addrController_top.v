`include "sdram_map.vh"   // floppy-image byte offsets

module addrController_top(
	// clocks:
	input clk,
	output clk8,						// 7.8336 MHz CPU clock
	output clk8_en_p,
	output clk8_en_n,
	output clk16_en_p,
	output clk16_en_n,

	input [3:0] ramMB,          // installed RAM, 1-9 MB
	input cpuTurbo,
	input powerbook100,
	input fastRam,              // OSD Fast RAM: no RAM wait state

	// 68000 CPU memory interface:
	input [23:0] cpuAddr,
	input _cpuUDS,
	input _cpuLDS,
	input _cpuRW,	
	input _cpuAS,
	input _cpuReset,
	
	// RAM/ROM:
	output [23:0] memoryAddr,
	output _memoryUDS,
	output _memoryLDS,	
	output _romOE,
	output _ramOE,	
	output _ramWE,	
	output dioBusControl,
	output cpuBusControl,
	output memoryLatch,
	output memoryReady,
	output memoryTimingHold,
	
	// peripherals:
	output selectSCSI,
	output selectSCC,
	output selectSWIM,
	output selectVIA,
	output selectRAM,
	output selectROM,
	output selectOverlayOff,
	output selectVRAM,
	output selectASC,
	output selectPDSID,
	output selectNone,
	
	// misc
	input memoryOverlayOn,
	
	// floppy_loader write port into RAM, on the previously unused extra slot 3;
	// int has fixed priority. Address/control only, MacPortable.sv muxes the data.
	input [21:0] dskLoadAddrInt,
	input dskLoadReqInt,
	output dskLoadAckInt,
	input [21:0] dskLoadAddrExt,
	input dskLoadReqExt,
	output dskLoadAckExt,
	output dskLoadWrEn,
	// held for the whole grant cycle; MacPortable.sv muxes the write data on this
	output dskLoadSelExt,

	// floppy_sd_writer read port on the same slot, below both write requests;
	// same protocol, and sdram.v has the word in dout from the end of
	// busPhase 2, so the requester captures it on the ack edge
	input [21:0] dskFetchAddrInt,
	input dskFetchReqInt,
	output dskFetchAckInt,
	input [21:0] dskFetchAddrExt,
	input dskFetchReqExt,
	output dskFetchAckExt,
	output dskLoadRdEn
);

	// Keep the existing CPU and I/O SDRAM slots. Slot 0 is now idle.
	reg [1:0] busCycle = 0;
	reg [1:0] busPhase = 0;
	reg [1:0] io_slot = 0;

	always @(posedge clk) begin
		busPhase <= busPhase + 1'd1;
		if (busPhase == 2'b11) begin
			busCycle <= busCycle + 2'd1;
			if (busCycle == 2'b11) io_slot <= io_slot + 2'd1;
		end
	end
	wire slotEnd = busPhase == 2'd3;
	assign clk8 = !busPhase[1];
	assign clk8_en_p = busPhase == 2'b11;
	assign clk8_en_n = busPhase == 2'b01;
	assign clk16_en_p = !busPhase[0];
	assign clk16_en_n = busPhase[0];

	// Both ROMs use TST.W at $FE0000 for normal speed and $FE0002 for idle.
	// The Portable's Normandy GLU adds 64 wait states to each idle memory
	// access (Portable Developer Notes, p. 6-8). The PowerBook 100 changes
	// CPU clock frequency in idle, so its timing stays on the normal path.
	reg portableIdle = 0;
	always @(posedge clk) begin
		if (!_cpuReset || powerbook100) portableIdle <= 0;
		else if (!_cpuAS && (!_cpuUDS || !_cpuLDS) && cpuAddr[23:2] == 22'h3F8000)
			portableIdle <= cpuAddr[1];
	end

	// fx68k can complete at the second phi2 after AS falls. This requires
	// an age of 1 plus the nominal extra wait states at 16 MHz. Fast RAM
	// drops the Portable's one RAM wait state, as the PowerBook 100 has;
	// ROM keeps its two.
	reg [6:0] busAge = 0;
	wire cpuPhi2 = cpuTurbo ? clk16_en_n : clk8_en_n;
	wire [6:0] normalMinAge = !cpuTurbo ? 7'd0 :
	                         selectROM ? 7'd3 :
	                         (powerbook100 || fastRam) ? 7'd0 : 7'd2;
	wire [6:0] memoryMinAge = portableIdle ?
	                         (cpuTurbo ? normalMinAge + 7'd64 : 7'd65) : normalMinAge;
	always @(posedge clk) begin
		if (_cpuAS) busAge <= 0;
		else if (cpuPhi2 && busAge < 7'd67) busAge <= busAge + 1'b1;
	end
	assign memoryTimingHold = (selectRAM || selectROM) && busAge < memoryMinAge;

	// cpu controls memory bus during the second and fourth clock of the four-clock cycle
	assign cpuBusControl = (busCycle == 2'b01) || (busCycle == 2'b11);
	// ROM downloads and floppy image transfers use the third cycle.
	wire extraBusControl = (busCycle == 2'b10);
	assign dioBusControl = extraBusControl;

	// A late bus request cannot use a slot whose SDRAM command already
	// started. Qualify it before the slot starts, then acknowledge at its end.
	wire memoryAccess = (!_cpuUDS || !_cpuLDS) &&
	                    (selectRAM || (selectROM && _cpuRW));
	reg memoryGranted = 0, grantedRW;
	reg memoryDone = 0, memoryRW;
	always @(posedge clk) begin
		if (slotEnd) begin
			memoryGranted <= !cpuBusControl && memoryAccess;
			grantedRW <= _cpuRW;
		end else if (!memoryAccess || grantedRW != _cpuRW)
			memoryGranted <= 0;
		if (!memoryAccess) memoryDone <= 0;
		else if (memoryLatch) begin
			memoryDone <= 1;
			memoryRW <= _cpuRW;
		end
	end
	wire activeMemorySlot = memoryGranted && memoryAccess && grantedRW == _cpuRW;
	assign memoryLatch = activeMemorySlot && slotEnd;
	assign memoryReady = memoryDone && memoryAccess && memoryRW == _cpuRW;

	assign _romOE = ~(activeMemorySlot && selectROM && _cpuRW);
	assign _ramOE = ~(activeMemorySlot && selectRAM && _cpuRW);
	assign _ramWE = ~(activeMemorySlot && selectRAM && !_cpuRW);
	
	assign _memoryUDS = cpuBusControl ? _cpuUDS : 1'b0;
	assign _memoryLDS = cpuBusControl ? _cpuLDS : 1'b0;

	// ROM: one 256K image, mirrored through $900000-$9FFFFF and the overlay.
	// RAM: linear from 0; the decoder keeps CPU accesses below ramMB.
	wire rom_access = (cpuBusControl && selectROM);
	wire [23:0] macAddr = rom_access ? {6'd0, cpuAddr[17:0]} : cpuAddr;

	// sdram.v issues ACTIVE from busPhase 0 and WRITE (column and data) from
	// busPhase 1, so every control signal must hold for the whole 4-phase cycle.
	//
	// Loader requests are sampled once at the cycle boundary, with the grant
	// held for the whole cycle, and the ack pulsed late in busPhase 3
	reg dskLoadReqIntR, dskLoadReqExtR;
	reg dskFetchReqIntR, dskFetchReqExtR;
	always @(posedge clk) if (busPhase == 2'b11) begin
		dskLoadReqIntR  <= dskLoadReqInt;
		dskLoadReqExtR  <= dskLoadReqExt;
		dskFetchReqIntR <= dskFetchReqInt;
		dskFetchReqExtR <= dskFetchReqExt;
	end

	assign dskLoadSelExt = ~dskLoadReqIntR & dskLoadReqExtR;
	wire dskLoadGrant  = (extraBusControl == 1'b1) && (io_slot == 3) && (dskLoadReqIntR | dskLoadReqExtR);
	wire dskLoadAck    = dskLoadGrant && (busPhase == 2'b11);
	assign dskLoadAckInt = dskLoadAck & ~dskLoadSelExt;
	assign dskLoadAckExt = dskLoadAck &  dskLoadSelExt;
	assign dskLoadWrEn   = dskLoadGrant;

	// reads take the slot only when neither write request has it; every term
	// is a busPhase-3 register, so the choice holds for the whole cycle
	wire dskFetchSelExt  = ~dskFetchReqIntR & dskFetchReqExtR;
	wire dskFetchGrant   = (extraBusControl == 1'b1) && (io_slot == 3) &&
	                       ~(dskLoadReqIntR | dskLoadReqExtR) && (dskFetchReqIntR | dskFetchReqExtR);
	wire dskFetchAck     = dskFetchGrant && (busPhase == 2'b11);
	assign dskFetchAckInt = dskFetchAck & ~dskFetchSelExt;
	assign dskFetchAckExt = dskFetchAck &  dskFetchSelExt;
	assign dskLoadRdEn    = dskFetchGrant;

	// byte offsets of each floppy image within the disk region (rtl/sdram_map.vh)
	assign memoryAddr =
		dskLoadGrant  ? (dskLoadSelExt ? dskLoadAddrExt + `DSK_EXT_BYTE_OFF : dskLoadAddrInt + `DSK_INT_BYTE_OFF) :
		dskFetchGrant ? (dskFetchSelExt ? dskFetchAddrExt + `DSK_EXT_BYTE_OFF : dskFetchAddrInt + `DSK_INT_BYTE_OFF) :
		macAddr;

	// address decoding
	addrDecoder ad(
		.address(cpuAddr),
		._cpuAS(_cpuAS),
		.memoryOverlayOn(memoryOverlayOn),
		.ramMB(ramMB),
		.selectRAM(selectRAM),
		.selectROM(selectROM),
		.selectOverlayOff(selectOverlayOff),
		.selectSWIM(selectSWIM),
		.selectVIA(selectVIA),
		.selectSCSI(selectSCSI),
		.selectVRAM(selectVRAM),
		.selectASC(selectASC),
		.selectPDSID(selectPDSID),
		.selectSCC(selectSCC),
		.selectNone(selectNone));

endmodule
