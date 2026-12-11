module dataController_top(
	// clocks:
	input clk32,					// clk_sys, 31.3344 MHz (2x the Plus dot clock)
	input clk8_en_p,
	input clk16_en_p,		// C16M, the ASC's clock
	input E_rising,
	input E_falling,

	// system control:
	input _systemReset,
	// Power Manager: its own reset (MiSTer reset, firmware load) and the
	// firmware download; see rtl/pmu/pmu_glue.sv
	input pmuReset,
	input [32:0] pmuTimestamp,
	input autoPowerOn,	// press "any key" once after a PMU reset
	input pmuRomWr,
	input [12:0] pmuRomAddr,
	input [15:0] pmuRomData,
	input resetSwitch,	// the programmer's reset switch is down (to the PMU)
	input interruptSwitch,	// the programmer's interrupt switch: level 4
	output dispBlank,

	// 68000 CPU control:
	output _cpuReset,
	output [2:0] _cpuIPL,

	// 68000 CPU memory interface:
	input [15:0] cpuDataIn,
	// SCSI access not done (the DRQ handshake) -> MacPortable.sv withholds DTACK
	output        scsi_bus_hold,
	output        scc_bus_hold,
	output        asc_bus_hold,

	// CD-DA pair from the SCSI CD target's audio engine. Exact zeros when not
	// playing; MacPortable.sv sums them into the Mac's audio through rtl/cd_mix.v.
	output signed [15:0] cd_snd_l,
	output signed [15:0] cd_snd_r,

	input [3:0] cpuAddrRegHi, // A12-A9
	input [2:0] cpuAddrRegMid, // A6-A4
	input [1:0] cpuAddrRegLo, // A2-A1
	input _cpuUDS,
	input _cpuLDS,	
	input _cpuRW,
	output [15:0] cpuDataOut,
	
	// peripherals:
	input selectSCSI,
	input selectSCC,
	input selectSWIM,
	input selectVIA,
	input pb030_io,
	input pb030_reset_n,
	input pb030_scsi_dma,
	output pb030_scsi_irq,
	output pb030_scc_irq,
	input selectOverlayOff,
	input selectVRAM,
	input [15:0] vramDataOut,
	input selectASC,
	input [15:1] cpuAddrLow,
	input selectPDSID,
	input powerbook100,
	input portableBacklit,
	input selectNone,
	input _cpuVMA,
	
	// RAM/ROM:
	input [15:0] memoryDataIn,
	output [15:0] memoryDataOut,
	input memoryLatch,
	
	// keyboard:
	input [10:0] ps2_key,
	output capslock, 
	 
	// mouse:
	input [24:0] ps2_mouse,
input [5:0] mouseDivQuarters,   // see rtl/adb_bus.sv
	
	// serial:
	input serialIn, 
	output serialOut,	
	input serialCTS,
	output serialRTS,

	// PRAM host port for the .NVR image: the PMU's RAM, see
	// rtl/pmu/pmu_glue.sv
	input        pram_host_we,
	input  [7:0] pram_host_addr,
	input  [7:0] pram_host_din,
	output [7:0] pram_host_dout,
	input        pram_host_reading,
	output       pram_guest_wr,

	// Native vertical blank for the PMU and VIA.
	input _vblank,

	// audio
	output signed [15:0] asc_l, asc_r,

	// SWIM and drive signals from portable_floppy.sv.
	output memoryOverlayOn,
	input [15:0] swimDataOut,
	output hdsel,           // VIA PB5: drive head select
	output drvsel,          // VIA PB4: 0 internal drive, 1 external

	// connections to io controller
	input   [SCSI_DEVS-1:0] img_mounted,
	input            [31:0] img_size,
	input                   cd_enable,
	output           [31:0] io_lba[SCSI_DEVS],
	output  [SCSI_DEVS-1:0] io_rd,
	output  [SCSI_DEVS-1:0] io_wr,
	input   [SCSI_DEVS-1:0] io_ack,
	input             [7:0] sd_buff_addr,
	input             [4:0] sd_buff_addr_hi,  // hps_io addr[12:8], CD-DA frames
	input            [15:0] sd_buff_dout,
	output           [15:0] sd_buff_din[SCSI_DEVS],
	output            [5:0] io_blk_cnt[SCSI_DEVS], // hps_io sd_blk_cnt: a write request's blocks - 1
	input                   sd_buff_wr
);
	
	// se30_scsi's fixed layout: disks at indices 0 and 1, the CD-ROM at 2
	parameter SCSI_DEVS = 3;
	parameter SCSI_CD_DEV = 2;
	
	// CPU reset generation
	// For initial CPU reset, RESET and HALT must be asserted for at least 100ms = 800,000 clocks of clk8
	reg [19:0] resetDelay; // 20 bits = 1 million
	wire isResetting = resetDelay != 0;

	initial begin
		// force a reset when the FPGA configuration is completed
		resetDelay <= 20'hFFFFF;
	end
	
	always @(posedge clk32 or negedge _systemReset) begin
		if (_systemReset == 1'b0) begin
			resetDelay <= 20'hFFFFF;
		end
		else if (clk8_en_p && isResetting) begin
			resetDelay <= resetDelay - 1'b1;
		end
	end
	// the PMU holds the 68000 in reset until it powers the Mac on
	wire pmuCpuRun;
	assign _cpuReset = !isResetting && pmuCpuRun;
	
	// interconnects
	wire SEL;
	wire _viaIrq, _sccIrq, sccWReq;
	wire [15:0] viaDataOut;
	assign hdsel = SEL;
	assign drvsel = via_pb_oe[4] & via_pb_o[4];
	wire [7:0] sccDataOut;
	wire [7:0] scsiDataOut;
	wire scsiIrq;
	wire storage_reset_n = pb030_io ? pb030_reset_n : _cpuReset;
	assign pb030_scsi_irq = scsiIrq;
	assign pb030_scc_irq = !_sccIrq;
	
	// ASC (344S0063): db0's SE/30 rtl/se30_asc.v, verbatim. Its data pins are
	// D8-D15 and its A0 is /UDS, with A1-A11 on A1-A11; a 74AC244 copies
	// D8-D15 to D0-D7 on reads (schematic 050-0219 sheet 10, after Snow
	// 866909dd). So a byte access reaches the register at its address, and a
	// word access the even one only: a write takes the upper byte, a read
	// returns the byte on both halves. The 68000 puts a byte write on both
	// halves, so D8-D15 carries it at either address.
	// One strobe per bus cycle, on a C16M edge after the address has been on
	// the bus a clock (the chip's buffer read is registered). The read byte
	// is latched there, since a read of $804 clears it, and DTACK waits.
	wire ascIrq_n;
	wire [7:0] ascRdata;
	wire [15:0] ascL, ascR;
	reg  [7:0] ascReadByte;
	reg  ascSeen, ascDone;
	wire ascCycle = selectASC && (!_cpuUDS || !_cpuLDS);
	wire ascStrobe = ascSeen && !ascDone;
	always @(posedge clk32) begin
		if (!ascCycle) begin
			ascSeen <= 0;
			ascDone <= 0;
		end else begin
			ascSeen <= 1;
			if (ascStrobe && clk16_en_p) begin
				ascDone <= 1;
				ascReadByte <= ascRdata;
			end
		end
	end
	assign asc_bus_hold = selectASC && !ascDone;
	wire [15:0] ascDataOut = {ascReadByte, ascReadByte};
	wire ascIrq = !ascIrq_n;
	wire pmuSoundOff;	// SYS_PWR/ or SOUND PWR/ off: no sound
	assign asc_l = pmuSoundOff ? 16'sd0 : $signed(ascL);
	assign asc_r = pmuSoundOff ? 16'sd0 : $signed(ascR);
	se30_asc asc (
		.clk(clk32), .c16_en(clk16_en_p), .reset_n(_cpuReset),
		.sel(selectASC), .strobe(ascStrobe), .rw(_cpuRW),
		.addr({cpuAddrLow[11:1], _cpuUDS}), .wdata(cpuDataIn[15:8]),
		.rdata(ascRdata), .irq_n(ascIrq_n),
		.audio_l(ascL), .audio_r(ascR), .dbg()
	);

	// The Misc GLU drives IPL2 independently. IPL1 suppresses the VIA's
	// IPL0 (Guide to the Macintosh Family Hardware, 2nd ed., table 3-3).
	wire level2 = !_sccIrq || ascIrq;
	assign _cpuIPL = {!interruptSwitch, !level2, _viaIrq || level2};
		

	reg [15:0] cpu_data;
	always @(posedge clk32) if (memoryLatch) cpu_data <= memoryDataIn;

	// At $FC0200 the ROM tests the low byte's bit 3 for a SLIM adapter.
	// The Portable's LCD ID is on the independent upper byte.
	wire pdsConfig = selectPDSID && cpuAddrLow == 15'h0100;
	wire [7:0] pdsConfigHigh = !powerbook100 && !_cpuUDS ?
	                           (portableBacklit ? 8'hA5 : 8'hE1) : 8'hFF;

	// CPU-side data output mux
	assign cpuDataOut = selectSWIM ? swimDataOut :
							  selectVIA ? viaDataOut :
							  selectSCC ? {_cpuUDS ? 8'hFF : sccDataOut, 8'hEF} :
							  selectSCSI ? { scsiDataOut, 8'hEF } :
							  selectVRAM ? vramDataOut :
							  selectASC ? ascDataOut :
							  pdsConfig ? {pdsConfigHigh, _cpuLDS ? 8'hFF : 8'hF7} :
						  // no PDS RAM card: the ID reads all ones (MAME config_r);
							  // empty space reads high, so the $F80000 diagnostic probe
							  // never sees its $55AAAA55 signature
							  (selectPDSID || selectNone) ? 16'hFFFF :
							  memoryLatch ? memoryDataIn : cpu_data;
	
	// Memory-side
	assign memoryDataOut = cpuDataIn;

	// SCSI: db0's SE/30 set (rtl/se30_scsi.v: the 53C80 in se30_ncr53c80.v,
	// the scsi.v targets). The disks at IDs 0 and 1, the CD-ROM at ID 3.
	//
	// The CPU side is the GLU's. $F90000-$F9FFFF selects the chip, A6-A4 the
	// register, A9 the DACK window ($F90200, the ROM's SCSIDMA and SCSIHsk
	// alike; Snow portable/bus.rs, MAME macprtb.cpp). The chip wants cs and
	// dack as levels and one rd or wr pulse per access, taken once the data
	// strobes are down (a write's data is valid then).
	//
	// THE HANDSHAKE. The GLU has the 53C80's DRQ and DACK pins (sh 5, sh 9):
	// a DACK access waits, without DTACK, until DRQ is up, as on the SE. Only
	// then does DACK go out (DACK clears DRQ, so raising it while waiting
	// would kill the DRQ we wait for), the strobe follows a clock later and
	// DTACK a clock after that. The 68000 has no bus error here, so the wait
	// also ends when the chip's IRQ rises during it (a phase mismatch or a
	// lost BSY in DMA mode; an IRQ already pending doesn't count) and after
	// about a second (2^25 clocks); then the access completes
	// with whatever the Input Data Register holds, never a hang. An HPS
	// fetch that outlasts the second is the target's own watchdog's case.
	wire scsi_drq;
	wire scsi_a9 = pb030_io ? pb030_scsi_dma : cpuAddrRegHi[0];
	wire scsi_ds = selectSCSI && (!_cpuUDS || !_cpuLDS);
	reg  scsi_go, scsi_go_q, scsi_irq_q;
	reg [24:0] scsi_hs_wait;
	always @(posedge clk32) begin
		scsi_irq_q <= scsiIrq;
		if (!scsi_ds) begin
			scsi_go <= 1'b0;
			scsi_go_q <= 1'b0;
			scsi_hs_wait <= 25'd0;
		end else begin
			if (!scsi_go && (!scsi_a9 || scsi_drq || (scsiIrq && !scsi_irq_q) ||
			                 &scsi_hs_wait))
				scsi_go <= 1'b1;
			if (!scsi_go) scsi_hs_wait <= scsi_hs_wait + 25'd1;
			scsi_go_q <= scsi_go;
		end
	end
	wire scsi_stb = scsi_go && !scsi_go_q;
	// withheld from AS on, so a write's DTACK can't be sampled before DS
	assign scsi_bus_hold = selectSCSI && !scsi_go_q;

	// the image ports: the arrays MacPortable.sv uses, flat for se30_scsi
	wire [95:0] scsi_io_lba;
	wire [17:0] scsi_io_blk_cnt;
	wire [47:0] scsi_sd_buff_din;
	genvar si;
	generate for (si = 0; si < 3; si = si + 1) begin : g_scsi_img
		assign io_lba[si]      = scsi_io_lba[32*si +: 32];
		assign io_blk_cnt[si]  = scsi_io_blk_cnt[6*si +: 6];
		assign sd_buff_din[si] = scsi_sd_buff_din[16*si +: 16];
	end endgenerate

	se30_scsi #(.DISK0_ID(3'd0), .DISK1_ID(3'd1), .CDROM_EN(1), .CD_AUDIO(1),
	            .CD_CLK_HZ(32'd31_334_400)) scsi (
		.clk(clk32),
		.reset_n(storage_reset_n),
		.sys_reset_n(storage_reset_n),
		.cs(selectSCSI && !scsi_a9),
		.dack(selectSCSI && scsi_a9 && scsi_go),
		.rd(scsi_stb && _cpuRW),
		.wr(scsi_stb && !_cpuRW),
		.rs(cpuAddrRegMid),
		.wdata(cpuDataIn[15:8]),
		.rdata(scsiDataOut),
		.drq(scsi_drq),
		.irq(scsiIrq),

		.img_mounted(img_mounted),
		.img_blocks(img_size),
		.io_lba(scsi_io_lba),
		.io_rd(io_rd),
		.io_wr(io_wr),
		.io_blk_cnt(scsi_io_blk_cnt),
		.io_ack(io_ack),
		.sd_buff_addr({sd_buff_addr_hi, sd_buff_addr}),
		.sd_buff_dout(sd_buff_dout),
		.sd_buff_din(scsi_sd_buff_din),
		.sd_buff_wr(sd_buff_wr),

		.cd_enable(cd_enable),
		.cd_snd_l(cd_snd_l),
		.cd_snd_r(cd_snd_r),
		.dbg()
	);

	// ROM overlay: on at reset (including while the PMU holds the 68000 in
	// reset), off at the first ROM access at $9xxxxx
	reg  romOverlay;
	always @(posedge clk32) begin
		if (!_cpuReset)
			romOverlay <= 1;
		else if (selectOverlayOff)
			romOverlay <= 0;
	end

	// VIA
	wire [7:0] via_pa_i, via_pa_o, via_pa_oe;
	wire [7:0] via_pb_i, via_pb_o, via_pb_oe;

	// Portable VIA wiring (MAME macprtb): port A is the PMU data bus, port
	// B carries the PMU handshake and the floppy head select.
	wire pmreq_n = ~via_pb_oe[0] | via_pb_o[0];
	wire pmack_n, pmint_n, onesec;

	//port A: from pmu_glue below
	assign memoryOverlayOn = romOverlay;

	//port B: 7 SCC write request, 5 HDSEL, 4 drive select (an output; the
	//VIA reads it back from ORB), 2 reads 1, 1 PMACK/, 0 PMREQ/
	assign via_pb_i = {sccWReq, 1'b0, SEL, 2'b00, 1'b1, pmack_n, pmreq_n};
	assign SEL = ~via_pb_oe[5] | via_pb_o[5];

	// the ADB keyboard and mouse on the PMU's bit-banged ADB line; "any
	// key down" goes straight to the PMU, as MAME's keyboard drives it
	wire adbHost_n, adbDev_n, anykey;
	adb_bus adb
	(
		.clk       ( clk32 ),
		.reset     ( pmuReset ),
		.host_n    ( adbHost_n ),
		.dev_n     ( adbDev_n ),
		.ps2_key   ( ps2_key ),
		.ps2_mouse ( ps2_mouse ),
		.mouseDivQuarters ( mouseDivQuarters ),
		.capslock  ( capslock ),
		.anykey    ( anykey )
	);

	// OSD "Power on: Automatic": hold "any key down" from 500 to 600 ms after
	// a PMU reset, once the firmware has settled in its power-off loop
	localparam [24:0] AUTO_KEY_ON  = 25'd15_667_200;   // 500 ms of clk32
	localparam [24:0] AUTO_KEY_OFF = 25'd18_800_640;   // 600 ms
	reg [24:0] autoKeyCount = 25'd0;
	reg autoKey = 1'b0;
	always @(posedge clk32) begin
		if (pmuReset) begin
			autoKeyCount <= 25'd0;
			autoKey <= 1'b0;
		end else if (autoKeyCount != AUTO_KEY_OFF) begin
			autoKeyCount <= autoKeyCount + 1'd1;
			autoKey <= autoPowerOn && autoKeyCount >= AUTO_KEY_ON;
		end else
			autoKey <= 1'b0;
	end

	pmu_glue pmu
	(
		.clk        ( clk32 ),
		.reset      ( pmuReset ),
		.timestamp  ( pmuTimestamp ),
		.rom_wr     ( pmuRomWr ),
		.rom_addr   ( pmuRomAddr ),
		.rom_data   ( pmuRomData ),
		.via_pa_o   ( via_pa_o ),
		.via_pa_oe  ( via_pa_oe ),
		.via_pa_i   ( via_pa_i ),
		.pmreq_n    ( pmreq_n ),
		.pmack_n    ( pmack_n ),
		.pmint_n    ( pmint_n ),
		.onesec     ( onesec ),
		.tick60     ( !_vblank ),
		.anykey     ( anykey | autoKey ),
		.reset_sw   ( resetSwitch ),
		.adb_host_n ( adbHost_n ),
		.adb_dev_n  ( adbDev_n ),
		.cpu_run    ( pmuCpuRun ),
		.disp_blank ( dispBlank ),
		.sound_off  ( pmuSoundOff ),
		.power      (  ),
		.pram_we      ( pram_host_we ),
		.pram_addr    ( pram_host_addr ),
		.pram_din     ( pram_host_din ),
		.pram_dout    ( pram_host_dout ),
		.pram_reading ( pram_host_reading ),
		.pram_changed ( pram_guest_wr )
	);

	assign viaDataOut[7:0] = 8'hEF;

	// The VIA: the SE/30's se30_via.v (db0), Apple's VIA Cell spec with the
	// R6522's dropped features restored, in place of the Plus lineage's
	// via6522.vhd, whose IFR write erased an edge arriving on the same
	// clock (workspace notes/mac-components.md, VIA row).  OR_FULL_BYTE:
	// the Portable's VIA is a discrete 6522 that stores a whole ORA/ORB
	// write, and the ROM loads ORB before it sets DDRB.
	//
	// fx68k's E enables are named the other way round here: E_falling is
	// E_PosClkEn, the clock E rises on, and E_rising is E_NegClkEn, E's
	// last high clock (fx68k.sv, eCntr 5 and 9).  via_e rebuilds E's level
	// for the timers.  The access strobe is the clock E rises in a VMA
	// cycle, where the Plus VIA acted: fx68k ends a VPA cycle before E's
	// last high clock (it stops at eCntr 8), so AS, and selectVIA with it,
	// is already gone there.  A load still skips the E fall after it, so
	// the counters start as on the 6522 (se30_via.v, THE BUS).
	reg via_e = 0;
	always @(posedge clk32)
		if (!_cpuReset) via_e <= 0;
		else if (E_falling) via_e <= 1;
		else if (E_rising) via_e <= 0;
	wire via_strobe = E_falling && !_cpuVMA;

	se30_via #(.OR_FULL_BYTE(1)) via(
		.clk        (clk32),
		.c16_en     (1'b1),
		.reset_n    (_cpuReset),
		.e_clk      (via_e),

		.sel        (selectVIA),
		.strobe     (via_strobe),
		.rs         (cpuAddrRegHi),
		.rw         (_cpuRW),
		.wdata      (cpuDataIn[15:8]),
		.rdata      (viaDataOut[15:8]),
		.irq_n      (_viaIrq),

		.pa_in      (via_pa_i),
		.pa_out     (via_pa_o),
		.pa_oe      (via_pa_oe),
		.pb_in      (via_pb_i),
		.pb_out     (via_pb_o),
		.pb_oe      (via_pb_oe),

		.ca1        (_vblank),
		.ca2_in     (onesec), .ca2_out (), .ca2_oe (),
		.cb1_in     (pmint_n), .cb1_out (), .cb1_oe (),
		.cb2_in     (scsiIrq), .cb2_out (), .cb2_oe (),   // active-high NCR5380 IRQ

		.dbg_ifr    (),
		.dbg_ier    ()
	);

	// The CPU GLU leaves 1.8 us between SCC cycles (Portable Developer
	// Notes, p. 5-34). Round up to 57 clocks at 31.3344 MHz. Count from
	// the end of the bus cycle, including while other devices are accessed.
	reg [5:0] sccRecovery;
	reg sccDone;
	wire sccSelected = selectSCC && !_cpuUDS;
	wire sccAccess = sccSelected && !sccDone && sccRecovery == 0;
	assign scc_bus_hold = selectSCC && !sccDone && (!_cpuUDS || _cpuLDS);
	always @(posedge clk32) begin
		if (!storage_reset_n) begin
			sccDone <= 0;
			sccRecovery <= 0;
		end else begin
			if (!selectSCC) sccDone <= 0;
			if (sccAccess) sccDone <= 1;
			if (sccAccess || (sccDone && sccSelected)) sccRecovery <= 6'd57;
			else if (sccRecovery != 0) sccRecovery <= sccRecovery - 1'b1;
		end
	end

	// The SCC: db0's 8530 (rtl/se30_scc.v, rtl/se30_scc_chan.v).  Its read
	// byte is latched on the strobe and held until the next read, so the
	// CPU sees it once scc_bus_hold drops.
	//
	// Clocks.  PCLK is C8M (CPU / 2, as MAME has it).  RTxCB shares PCLK's
	// net on both boards (docs/memory-map.md).  RTxCA's routing is not
	// traced; it gets the 3.672 MHz C3.7M that Apple's Hardware Overview
	// lists for the Portable and that the Serial Driver's baud constants
	// assume (TC 10 = 9600 baud), so the modem port runs at the rate the
	// Mac asks for.  C3.7M is 15/128 of clk32, the SE/30's C3M.
	reg [1:0] c8mCount = 2'd0;	// C8M's level: high for 2 of its 4 clocks
	always @(posedge clk32) c8mCount <= clk8_en_p ? 2'd0 : c8mCount + (c8mCount != 2'd3);
	wire c8mLevel = c8mCount < 2'd2;
	reg [6:0] c3mAcc = 7'd0;
	reg c3mLevel = 1'b0;
	always @(posedge clk32) begin
		c3mAcc <= c3mAcc + 7'd15;
		c3mLevel <= c3mAcc[6];
	end

	// The ports, as the line receivers present them (empty: RxD 1, HSKi
	// 1, GPi 0).  Channel A is the modem port on the MiSTer UART: HSKi is
	// UART_CTS (active low, like /CTS), and the Mac's DTR (HSKo) goes out
	// as UART_RTS (active low).  Channel B, the printer port, has no pins.
	// TxD idles at mark while the transmitter is off, so it isn't gated on
	// /RTS (the line driver's enable).
	wire sccHskoA;
	assign serialRTS = !sccHskoA;
	se30_scc s(
		.clk(clk32),
		.pclk_en(clk8_en_p),
		.rtxca(c3mLevel),
		.rtxcb(c8mLevel),
		.reset_n(storage_reset_n),
		.stb(sccAccess),
		.rd(_cpuRW),
		.a1(cpuAddrRegLo[0]),	// A/B: 1 = channel A
		.a2(cpuAddrRegLo[1]),	// D/C: 1 = data
		// D8-D15 carry both reads ($FD0000) and writes ($FD8000).
		.wdata(cpuDataIn[15:8]),
		.rdata(sccDataOut),
		.irq_n(_sccIrq),
		.w_req_n(sccWReq),
		.a_rxd(serialIn), .a_hski(serialCTS), .a_gpi(1'b0),
		.b_rxd(1'b1), .b_hski(1'b1), .b_gpi(1'b0),
		.a_txd(serialOut), .a_txd_en(), .a_hsko(sccHskoA),
		.b_txd(), .b_txd_en(), .b_hsko(),
		.dbg()
	);
				
endmodule
