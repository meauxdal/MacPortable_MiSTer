module dataController_top(
	// clocks:
	input clk32,					// clk_sys, 31.3344 MHz (2x the Plus dot clock)
	input clk8_en_p,
	input clk8_en_n,
	input clk16_en_p,		// the pixel clock enable, for the video shifter
	input clk16_en_n,		// for the IWM read-latch clear only, see iwm.v
	input E_rising,
	input E_falling,

	// system control:
	input machineType, // 0 - Mac Plus, 1 - Mac SE
	input turbo,			// 16 MHz CPU; scales the IWM read-latch clear
	input _systemReset,
	// Power Manager: its own reset (MiSTer reset, firmware load) and the
	// firmware download; see rtl/pmu/pmu_glue.sv
	input pmuReset,
	input [32:0] pmuTimestamp,
	input autoPowerOn,	// press "any key" once after a PMU reset
	input pmuRomWr,
	input [12:0] pmuRomAddr,
	input [15:0] pmuRomData,
	output dispBlank,

	// 68000 CPU control:
	output _cpuReset,
	output [2:0] _cpuIPL,

	// 68000 CPU memory interface:
	input [15:0] cpuDataIn,
	// SCSI pseudo-DMA hold-off -> MacPlus.sv withholds DTACK. See ncr5380.sv.
	output        scsi_bus_hold,

	// CD-DA pair from the SCSI CD target's audio engine. Exact zeros when not
	// playing; MacPlus.sv sums them into the Mac's audio through rtl/cd_mix.v.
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
	input selectIWM,
	input selectVIA,
	input selectOverlayOff,
	// decoded but not implemented yet (video RAM, ASC) or no device at all;
	// see rtl/addrDecoder.v
	input selectVRAM,
	input selectASC,
	input selectPDSID,
	input selectNone,
	input _cpuVMA,
	
	// RAM/ROM:
	input videoBusControl,	
	input cpuBusControl,	
	input [15:0] memoryDataIn,
	output [15:0] memoryDataOut,
	input memoryLatch,
	
	// keyboard:
	input [10:0] ps2_key,
	output capslock, 
	 
	// mouse:
	input [24:0] ps2_mouse,
	input [4:0] mouseDiv,   // host counts per Plus count, see rtl/adb_bus.sv
	
	// serial:
	input serialIn, 
	output serialOut,	
	input serialCTS,
	output serialRTS,

	// RTC
	input [32:0] timestamp,
	// PRAM host port for the .NVR image, see rtl/rtc.v
	input        pram_host_we,
	input  [7:0] pram_host_addr,
	input  [7:0] pram_host_din,
	output [7:0] pram_host_dout,
	output       pram_guest_wr,

	// video:
	output pixelOut,	
	input _hblank,
	input _vblank,
	input loadPixels,
	output vid_alt,

	// audio
	output [10:0] audioOut,  // 8 bit audio + 3 bit volume
	output snd_alt,
	input loadSound,
	input snd_advance,
	
	// misc
	output memoryOverlayOn,
	input [1:0] insertDisk,
	input [1:0] img800k,    // mounted file is 819,200 bytes: see floppy.v's port comment
	input [1:0] diskTags,
	input drive800k,        // drive mechanism: see floppy.v's port comment
	input [1:0] mediaSides, // what the medium said at mount: see floppy.v
	input [1:0] moof,       // the image is a MOOF bitstream: see floppy_moof.v
	input seFDHD,
	input [45:0] diskMoofBytes,
	input [1:0] diskMFM,
	input [1:0] diskHD,
	output [1:0] diskEject,
	output [1:0] diskMotor,
	output [1:0] diskAct,

	output [21:0] dskReadAddrInt,
	input dskReadAckInt,
	output [21:0] dskReadAddrExt,
	input dskReadAckExt,

	// floppy write path
	input [1:0] writeProtect, // {ext,int}

	output [21:0] dskWriteAddrInt,
	output [15:0] dskWriteDataInt,
	output  [1:0] dskWriteDsInt,
	output        dskWriteReqInt,
	input         dskWriteAckInt,
	output [21:0] dskWriteAddrExt,
	output [15:0] dskWriteDataExt,
	output  [1:0] dskWriteDsExt,
	output        dskWriteReqExt,
	input         dskWriteAckExt,

	// commit notice, per drive - see iwm.v's dskCommit* ports
	output        dskCommitDoneInt,
	output [21:0] dskCommitAddrInt,
	output        dskCommitDoneExt,
	output [21:0] dskCommitAddrExt,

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
	input                   sd_buff_wr,

	// DCD (Apple HD20) on the external drive port: its own hps_io slot
	output           [31:0] dcd_sd_lba,
	output                  dcd_sd_rd,
	output                  dcd_sd_wr,
	input                   dcd_sd_ack,
	input             [7:0] dcd_sd_buff_addr,
	input            [15:0] dcd_sd_buff_dout,
	output           [15:0] dcd_sd_buff_din,
	input                   dcd_sd_buff_wr,
	input                   dcd_img_mounted,
	input            [63:0] dcd_img_size,
	input                   dcd_img_readonly
);
	
	parameter SCSI_DEVS = 2;
	// Index of the CD-ROM target inside the SCSI arrays, or SCSI_DEVS for none.
	parameter SCSI_CD_DEV = SCSI_DEVS;
	
	// Volume: snd_vol[2:0] is a 3-bit binary level (0=mute, 7=max).
	// The original code summed scaled copies (x1+x2+x4) which is mathematically
	// equivalent to multiplying by snd_vol. Replaced with explicit signed multiply
	// for clarity. Range: [-128..+127] * [0..7] = [-896..+889], fits in [10:0].
	assign audioOut = $signed(audio_latch) * $signed({1'b0, snd_vol});
	
	reg loadSoundD;
	always @(posedge clk32)
		if (clk8_en_n) loadSoundD <= loadSound;

	// spindle duty for a 400K drive; see rtl/disk_pwm_duty.v
	wire [8:0] disk_pwm;
	disk_pwm_duty disk_pwm_duty_inst
	(
		.clk        ( clk32 ),
		.sample_en  ( clk8_en_p && loadSoundD ),
		.sample     ( memoryDataIn[5:0] ),
		.duty_index ( disk_pwm )
	);

	// Pre-latch audio scheme:
	// The SDRAM reads audioAddr at sndReadAck rate (every 16 clk8), but the
	// Bresenham divider advances audioAddr at clk8 granularity (~366 clk8 spacing).
	// Without the pre-latch, audio_sample would update at sndReadAck time, causing
	// output sample spacing to alternate between 352 and 368 clk8 (±2.2% jitter).
	//
	// With the pre-latch: audio_prebuf captures SDRAM data at sndReadAck rate
	// (always has the latest sample for the current audioAddr). audio_sample is
	// committed from audio_prebuf only when snd_advance pulses (Bresenham trigger),
	// giving output transitions with ±1 clk8 precision — matching real hardware.
	//
	// The one-sample latency (audio_prebuf contains sample[N-1] when addr advances
	// to N) is a constant delay, inaudible, and matches real hardware where the
	// sample is read and used within the same line period.
	reg [7:0] audio_prebuf;
	reg [7:0] audio_sample;

	always @(posedge clk32) begin
		// Pre-buffer: continuously capture SDRAM data at sndReadAck rate
		if(clk8_en_p && loadSoundD)
			audio_prebuf <= memoryDataIn[15:8] - 8'd128;

		// Commit: transfer pre-buffer to output at Bresenham trigger time
		if(clk8_en_p && snd_advance)
			audio_sample <= audio_prebuf;
	end

	// Combinational override: snd_ena forces output to +127 immediately,
	// matching the real ASG PAL behavior (no ~45µs delay).
	wire [7:0] audio_latch = snd_ena ? 8'h7f : audio_sample;
	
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
	wire [15:0] iwmDataOut, fdhdDataOut;
	wire [1:0] iwmEject, iwmMotor, iwmAct;
	wire [1:0] fdhdEject, fdhdMotor, fdhdAct;
	wire [21:0] iwmReadAddrInt, iwmReadAddrExt;
	wire [21:0] fdhdReadAddrInt, fdhdReadAddrExt;

	assign diskEject = seFDHD ? fdhdEject : iwmEject;
	assign diskMotor = seFDHD ? fdhdMotor : iwmMotor;
	assign diskAct = seFDHD ? fdhdAct : iwmAct;
	assign dskReadAddrInt = seFDHD ? fdhdReadAddrInt : iwmReadAddrInt;
	assign dskReadAddrExt = seFDHD ? fdhdReadAddrExt : iwmReadAddrExt;
	wire [7:0] sccDataOut;
	wire [7:0] scsiDataOut;
	// SCC DCD A/B carried the Plus mouse; the Portable's trackball is on ADB
	wire mouseX1 = 1'b0, mouseY1 = 1'b0;
	
	// interrupt control: SCC (and later the ASC) at level 2 over the VIA at
	// level 1, as MAME's macprtb field_interrupts
	assign _cpuIPL =
		!_sccIrq?3'b101:
		!_viaIrq?3'b110:
		3'b111;
		

	reg [15:0] cpu_data;
	always @(posedge clk32) if (cpuBusControl && memoryLatch) cpu_data <= memoryDataIn;

	// CPU-side data output mux
	assign cpuDataOut = selectIWM ? (seFDHD ? fdhdDataOut : iwmDataOut) :
							  selectVIA ? viaDataOut :
							  selectSCC ? { sccDataOut, 8'hEF } :
							  selectSCSI ? { scsiDataOut, 8'hEF } :
							  // no PDS RAM card: the ID reads all ones (MAME config_r);
							  // empty space reads high, so the $F80000 diagnostic probe
							  // never sees its $55AAAA55 signature
							  (selectPDSID || selectNone || selectVRAM || selectASC) ? 16'hFFFF :
							  (cpuBusControl && memoryLatch) ? memoryDataIn : cpu_data;
	
	// Memory-side
	assign memoryDataOut = cpuDataIn;

	// SCSI
	ncr5380 #(.DEVS(SCSI_DEVS), .CD_DEV(SCSI_CD_DEV)) scsi(
		.clk(clk32),
		.reset(!_cpuReset),
		.bus_cs(selectSCSI),
		.bus_rs(cpuAddrRegMid),
		.ior(!_cpuUDS),
		.iow(!_cpuLDS),
		.dack(cpuAddrRegHi[0]),   // A9
		.bus_hold(scsi_bus_hold),
		.cd_snd_l(cd_snd_l),
		.cd_snd_r(cd_snd_r),
		.wdata(cpuDataIn[15:8]),
		.rdata(scsiDataOut),

		// connections to io controller
		.img_mounted( img_mounted ),
		.img_size( img_size ),
		.cd_enable( cd_enable ),
		.io_lba ( io_lba ),
		.io_rd ( io_rd ),
		.io_wr ( io_wr ),
		.io_ack ( io_ack ),

		.sd_buff_addr(sd_buff_addr),
		.sd_buff_addr_hi(sd_buff_addr_hi),
		.sd_buff_dout(sd_buff_dout),
		.sd_buff_din(sd_buff_din),
		.sd_buff_wr(sd_buff_wr)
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
	wire [2:0] snd_vol;
	wire snd_ena;
	wire driveSel; // internal drive select, 0 - upper, 1 - lower

	wire [7:0] via_pa_i, via_pa_o, via_pa_oe;
	wire [7:0] via_pb_i, via_pb_o, via_pb_oe;
	wire viaIrq;

	assign _viaIrq = ~viaIrq;

	// Portable VIA wiring (MAME macprtb): port A is the PMU data bus, port
	// B carries the PMU handshake and the floppy head select. The Plus
	// PWM sound, alternate buffers and drive select it used to drive are
	// gone: the Portable's sound is the ASC (not yet implemented), so the
	// old sound path is muted.
	wire pmreq_n = ~via_pb_oe[0] | via_pb_o[0];
	wire pmack_n, pmint_n, onesec;

	//port A: from pmu_glue below
	assign snd_vol = 3'd0;
	assign snd_alt = 1'b0;
	assign driveSel = 1'b1;
	assign memoryOverlayOn = romOverlay;
	assign vid_alt = 1'b1;

	//port B: 7 SCC write request, 5 HDSEL, 2 reads 1, 1 PMACK/, 0 PMREQ/
	assign via_pb_i = {sccWReq, 1'b0, SEL, 2'b00, 1'b1, pmack_n, pmreq_n};
	assign SEL = ~via_pb_oe[5] | via_pb_o[5];
	assign snd_ena = 1'b0;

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
		.mouseDiv  ( mouseDiv ),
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
		.adb_host_n ( adbHost_n ),
		.adb_dev_n  ( adbDev_n ),
		.cpu_run    ( pmuCpuRun ),
		.disp_blank ( dispBlank ),
		.power      (  )
	);

	assign viaDataOut[7:0] = 8'hEF;

	via6522 via(
		.clock      (clk32),
		.rising     (E_rising),
		.falling    (E_falling),
		.reset      (!_cpuReset),

		.addr       (cpuAddrRegHi),
		.wen        (selectVIA && !_cpuVMA && !_cpuRW),
		.ren        (selectVIA && !_cpuVMA &&  _cpuRW),
		.data_in    (cpuDataIn[15:8]),
		.data_out   (viaDataOut[15:8]),

		.phi2_ref   (),

		//-- pio --
		.port_a_o   (via_pa_o),
		.port_a_t   (via_pa_oe),
		.port_a_i   (via_pa_i),

		.port_b_o   (via_pb_o),
		.port_b_t   (via_pb_oe),
		.port_b_i   (via_pb_i),

		//-- handshake pins
		.ca1_i      (_vblank),
		.ca2_i      (onesec),

		.cb1_i      (pmint_n),
		.cb2_i      (cb2_i),
		.cb2_o      (cb2_o),
		.cb2_t      (cb2_t),

		.irq        (viaIrq)
	);

	// Plus RTC, cut off from the VIA: the Portable keeps its clock and
	// PRAM in the PMU's RAM. Kept for the .NVR host port until that moves.
	wire _rtccs   = 1'b1;
	wire rtcck    = 1'b0;
	wire rtcdat_i = 1'b1;
	wire rtcdat_o;

	rtc pram (
		.clk        (clk32),
		.reset      (!_cpuReset),
		.timestamp  (timestamp),
		._cs        (_rtccs),
		.ck         (rtcck),
		.dat_i      (rtcdat_i),
		.dat_o      (rtcdat_o),
		.host_we    (pram_host_we),
		.host_addr  (pram_host_addr),
		.host_din   (pram_host_din),
		.host_dout  (pram_host_dout),
		.guest_wr   (pram_guest_wr)
	);

	// CB2 is the SCSI IRQ on the Portable; ncr5380.sv has no IRQ output yet
	wire cb2_i = 1'b1;
	wire cb2_o, cb2_t;

	// IWM
	iwm i(
		.clk(clk32),
		.cep(clk8_en_p),
		.cen(clk8_en_n),
		.cen16(clk16_en_n),
		.turbo(turbo),
		._reset(_cpuReset && !seFDHD),
		.selectIWM(selectIWM && !seFDHD),
		._cpuRW(_cpuRW),
		._cpuLDS(_cpuLDS),
		.dataIn(cpuDataIn),
		.cpuAddrRegHi(cpuAddrRegHi),
		.SEL(SEL),
		.driveSel(driveSel),
		.dataOut(iwmDataOut),
		.insertDisk(seFDHD ? 2'b00 : insertDisk),
		.img800k(img800k),
		.diskTags(diskTags),
		.drive800k(drive800k),
		.mediaSides(mediaSides),
		.moof(moof),
		.disk_pwm(disk_pwm),
		.diskEject(iwmEject),
		.diskMotor(iwmMotor),
		.diskAct(iwmAct),

		.dskReadAddrInt(iwmReadAddrInt),
		.dskReadAckInt(dskReadAckInt && !seFDHD),
		.dskReadAddrExt(iwmReadAddrExt),
		.dskReadAckExt(dskReadAckExt && !seFDHD),
		.dskReadData(memoryDataIn[7:0]),

		.writeProtect(writeProtect),
		.dskWriteAddrInt(dskWriteAddrInt),
		.dskWriteDataInt(dskWriteDataInt),
		.dskWriteDsInt(dskWriteDsInt),
		.dskWriteReqInt(dskWriteReqInt),
		.dskWriteAckInt(dskWriteAckInt),
		.dskWriteAddrExt(dskWriteAddrExt),
		.dskWriteDataExt(dskWriteDataExt),
		.dskWriteDsExt(dskWriteDsExt),
		.dskWriteReqExt(dskWriteReqExt),
		.dskWriteAckExt(dskWriteAckExt),

		.dskCommitDoneInt(dskCommitDoneInt),
		.dskCommitAddrInt(dskCommitAddrInt),
		.dskCommitDoneExt(dskCommitDoneExt),
		.dskCommitAddrExt(dskCommitAddrExt),

		.dcd_sd_lba(dcd_sd_lba),
		.dcd_sd_rd(dcd_sd_rd),
		.dcd_sd_wr(dcd_sd_wr),
		.dcd_sd_ack(dcd_sd_ack),
		.dcd_sd_buff_addr(dcd_sd_buff_addr),
		.dcd_sd_buff_dout(dcd_sd_buff_dout),
		.dcd_sd_buff_din(dcd_sd_buff_din),
		.dcd_sd_buff_wr(dcd_sd_buff_wr),
		.dcd_img_mounted(dcd_img_mounted),
		.dcd_img_size(dcd_img_size),
		.dcd_img_readonly(dcd_img_readonly)
	);

	// SE FDHD uses a SWIM in the same address space as the SE's IWM.
	fdhd_swim fdhd (
		.clk(clk32),
		.cep(clk8_en_p),
		.cen(clk8_en_n),
		._reset(_cpuReset && seFDHD),
		.selectSWIM(selectIWM && seFDHD),
		._cpuRW(_cpuRW),
		._cpuUDS(_cpuUDS),
		._cpuLDS(_cpuLDS),
		.dataIn(cpuDataIn),
		.cpuAddrRegHi(cpuAddrRegHi),
		.SEL(SEL),
		.driveSel(driveSel),
		.dataOut(fdhdDataOut),
		.insertDisk(seFDHD ? insertDisk : 2'b00),
		.diskSides(img800k),
		.mediaSides(mediaSides),
		.diskTags(diskTags),
		.diskMoofBytes(diskMoofBytes),
		.diskMFM(diskMFM),
		.diskHD(diskHD),
		.diskEject(fdhdEject),
		.diskMotor(fdhdMotor),
		.diskAct(fdhdAct),
		.dskReadAddrInt(fdhdReadAddrInt),
		.dskReadAckInt(dskReadAckInt && seFDHD),
		.dskReadAddrExt(fdhdReadAddrExt),
		.dskReadAckExt(dskReadAckExt && seFDHD),
		.dskReadData(memoryDataIn[7:0])
	);

	// SCC
	scc s(
		.clk(clk32),
		.cep(clk8_en_p),
		.cen(clk8_en_n),
		.reset_hw(~_cpuReset),
		.cs(selectSCC && (_cpuLDS == 1'b0 || _cpuUDS == 1'b0)),
//		.cs(selectSCC && (_cpuLDS == 1'b0 || _cpuUDS == 1'b0) && cpuBusControl),
//		.we(!_cpuRW),
		.we(!_cpuLDS),
		.rs(cpuAddrRegLo), 
		.wdata(cpuDataIn[15:8]),
		.rdata(sccDataOut),
		._irq(_sccIrq),
		.dcd_a(mouseX1),
		.dcd_b(mouseY1),
		.wreq(sccWReq),
		.txd(serialOut),
		.rxd(serialIn),
		.cts(serialCTS),
		.rts(serialRTS)
		);
				
	// Video
	videoShifter vs(
		.clk32(clk32), 
		.pix_en(clk16_en_p),
		.memoryLatch(memoryLatch),
		.dataIn(memoryDataIn),
		.loadPixels(loadPixels), 
		.pixelOut(pixelOut));
	
endmodule
