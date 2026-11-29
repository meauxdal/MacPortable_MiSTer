`include "sdram_map.vh"   // floppy-image byte offsets

module addrController_top(
	// clocks:
	input clk,
	output clk8,						// 7.8336 MHz CPU clock
	output clk8_en_p,
	output clk8_en_n,
	output clk16_en_p,
	output clk16_en_n,

	// system config:
	input turbo,               // 0 = normal, 1 = faster
	input [3:0] ramMB,          // installed RAM, 1-9 MB

	// 68000 CPU memory interface:
	input [23:0] cpuAddr,
	input _cpuUDS,
	input _cpuLDS,
	input _cpuRW,	
	input _cpuAS,
	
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
	
	// peripherals:
	output selectSCSI,
	output selectSCC,
	output selectIWM,          // the Portable's SWIM, at $F6xxxx
	output selectVIA,
	output selectRAM,
	output selectROM,
	output selectOverlayOff,
	output selectVRAM,
	output selectASC,
	output selectPDSID,
	output selectNone,
	
	// Inherited sound-buffer timing and CPU wait-state reference:
	output _audio_vblank,
	input  snd_alt,
	output loadSound,
	output snd_advance,
		
	// misc
	input memoryOverlayOn,
	
	// interface to read dsk image from ram
	input [21:0] dskReadAddrInt,
	output dskReadAckInt,
	input [21:0] dskReadAddrExt,
	output dskReadAckExt,

	// floppy_loader write port into RAM, on the previously unused extra slot 3;
	// int has fixed priority. Address/control only, MacPlus.sv muxes the data.
	input [21:0] dskLoadAddrInt,
	input dskLoadReqInt,
	output dskLoadAckInt,
	input [21:0] dskLoadAddrExt,
	input dskLoadReqExt,
	output dskLoadAckExt,
	output dskLoadWrEn,
	// held for the whole grant cycle; MacPlus.sv muxes the write data on this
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

	// -------------- audio engine ---------------
	// Keep the inherited Plus sound buffer at 370 samples per 704x370
	// frame until Portable sound (ASC) is implemented.
	reg sndAdvance = 1'b0;
	assign snd_advance = sndAdvance;

	reg [21:0] audioAddr = 22'h3FFD00;
	reg [8:0] audioClock = 9'd351, audioLine = 9'd369;
	assign _audio_vblank = audioLine >= 9'd28;
	always @(posedge clk) if (clk8_en_p) begin
		sndAdvance <= audioClock == 9'd351;
		if (audioClock == 9'd351) begin
			audioClock <= 0;
			if (audioLine == 9'd369) begin
				audioLine <= 0;
				audioAddr <= snd_alt ? 22'h3FA100 : 22'h3FFD00;
			end else begin
				audioLine <= audioLine + 1'b1;
				audioAddr <= audioAddr + 22'd2;
			end
		end else begin
			audioClock <= audioClock + 1'b1;
		end
	end

	// Keep the existing CPU and I/O SDRAM slots. Slot 0 is now idle.
	reg [1:0] busCycle = 0;
	reg [1:0] busPhase = 0;
	reg [1:0] extra_slot_count = 0;

	always @(posedge clk) begin
		busPhase <= busPhase + 1'd1;
		if (busPhase == 2'b11)
			busCycle <= busCycle + 2'd1;
	end
	assign memoryLatch = busPhase == 2'd3;
	assign clk8 = !busPhase[1];
	assign clk8_en_p = busPhase == 2'b11;
	assign clk8_en_n = busPhase == 2'b01;
	assign clk16_en_p = !busPhase[0];
	assign clk16_en_n = busPhase[0];

	reg extra_slot_advance;
	always @(posedge clk)
		if (clk8_en_n) extra_slot_advance <= (busCycle == 2'b11);

	// allocate memory slots in the extra cycle
	always @(posedge clk) begin
		if(clk8_en_p && extra_slot_advance) begin
			extra_slot_count <= extra_slot_count + 2'd1;
		end
	end

	// cpu controls memory bus during the second and fourth clock of the four-clock cycle
	assign cpuBusControl = (busCycle == 2'b01) || (busCycle == 2'b11);
	// IWM/audio gets 3rd cycle
	wire extraBusControl = (busCycle == 2'b10);
	assign dioBusControl = extraBusControl;
	// Audio gets extra slot 2.
	assign loadSound = extraBusControl && (extra_slot_count == 2);

	// RAM/ROM control signals
	assign _romOE = ~(cpuBusControl && selectROM && _cpuRW);
	
	assign _ramOE = ~(loadSound || (cpuBusControl && selectRAM && _cpuRW));
	assign _ramWE = ~(cpuBusControl && selectRAM && !_cpuRW);
	
	assign _memoryUDS = cpuBusControl ? _cpuUDS : 1'b0;
	assign _memoryLDS = cpuBusControl ? _cpuLDS : 1'b0;
	wire [23:0] addrMux = loadSound ? {2'b00, audioAddr} : cpuAddr;

	// ROM: one 256K image, mirrored through $900000-$9FFFFF and the overlay.
	// RAM: linear from 0; the decoder keeps CPU accesses below ramMB.
	wire rom_access = (cpuBusControl && selectROM);
	wire [23:0] macAddr = rom_access ? {6'd0, addrMux[17:0]} : addrMux;

	// floppy emulation gets extra slots 0 and 1
	assign dskReadAckInt = (extraBusControl == 1'b1) && (extra_slot_count == 0);
	assign dskReadAckExt = (extraBusControl == 1'b1) && (extra_slot_count == 1);
	// floppy image loader (mount-time SD->SDRAM copy) gets the previously
	// unused extra slot 3. Fixed priority: int over ext.
	//
	// sdram.v issues ACTIVE from busPhase 0 and WRITE (column and data) from
	// busPhase 1, so every control signal must hold for the whole 4-phase cycle.
	//
	// so the loader requests are sampled once at the cycle boundary, the grant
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
	wire dskLoadGrant  = (extraBusControl == 1'b1) && (extra_slot_count == 3) && (dskLoadReqIntR | dskLoadReqExtR);
	wire dskLoadAck    = dskLoadGrant && (busPhase == 2'b11);
	assign dskLoadAckInt = dskLoadAck & ~dskLoadSelExt;
	assign dskLoadAckExt = dskLoadAck &  dskLoadSelExt;
	assign dskLoadWrEn   = dskLoadGrant;

	// reads take the slot only when neither write request has it; every term
	// is a busPhase-3 register, so the choice holds for the whole cycle
	wire dskFetchSelExt  = ~dskFetchReqIntR & dskFetchReqExtR;
	wire dskFetchGrant   = (extraBusControl == 1'b1) && (extra_slot_count == 3) &&
	                       ~(dskLoadReqIntR | dskLoadReqExtR) && (dskFetchReqIntR | dskFetchReqExtR);
	wire dskFetchAck     = dskFetchGrant && (busPhase == 2'b11);
	assign dskFetchAckInt = dskFetchAck & ~dskFetchSelExt;
	assign dskFetchAckExt = dskFetchAck &  dskFetchSelExt;
	assign dskLoadRdEn    = dskFetchGrant;

	// byte offsets of each floppy image within the disk region (rtl/sdram_map.vh)
	assign memoryAddr =
		dskReadAckInt ? dskReadAddrInt + `DSK_INT_BYTE_OFF:   // first dsk image at 0
		dskReadAckExt ? dskReadAddrExt + `DSK_EXT_BYTE_OFF:   // second dsk image at 4 MiB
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
		.selectSWIM(selectIWM),
		.selectVIA(selectVIA),
		.selectSCSI(selectSCSI),
		.selectVRAM(selectVRAM),
		.selectASC(selectASC),
		.selectPDSID(selectPDSID),
		.selectSCC(selectSCC),
		.selectNone(selectNone));

endmodule
