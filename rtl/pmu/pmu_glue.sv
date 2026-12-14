// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

//
// pmu_glue.sv -- the Power Manager (m50753.sv) and its wiring to the rest
// of the Portable, as MAME's macprtb driver connects it (see docs/pmu.md).
//
// VIA side: port A is an 8-bit bus shared with PMU port 2, PB0 is PMREQ/
// to the PMU, PB1 reads PMACK/, CA2 takes the PMU's one-second clock and
// CB1 its PMINT/. The 68000 runs only while the PMU drives P3 bit 1 high;
// low holds it in reset, which also turns the ROM overlay back on.
//
// The PMU's own reset is separate from the Mac's: a 68000 RESET
// instruction or a VIA reset must not touch it. Only the MiSTer reset and
// loading its firmware reset it. Its RAM (the PRAM and clock) is not
// cleared by reset, as on the real part.
//
// ADB devices sit on P4 (rtl/adb_bus.sv, open collector).
//
// Power: the charger is always connected (P1 bit 3, CHRG ON/, low) and the
// A/D reads $FF on every channel, a full battery (see docs/pmu.md,
// "Battery"). The reset switch drives INT2 and reads back on P3 bit 0. Of
// the rails on P0, SYS_PWR/ blanks the display and SYS_PWR/ or SOUND PWR/
// mutes the sound; the others (HD, modem, serial, -5 V) change nothing here.
//

module pmu_glue
(
	input  wire        clk,          // 31.3344 MHz
	input  wire        reset,        // MiSTer reset or firmware load
	input  wire [32:0] timestamp,    // local Unix seconds and MiSTer update toggle

	// firmware load from the ioctl bus: one 16-bit word per strobe, low
	// byte at the even address; byte addresses 0-$17FF = PMU $E800-$FFFF
	input  wire        rom_wr,
	input  wire [12:0] rom_addr,
	input  wire [15:0] rom_data,

	// VIA port A <-> PMU port 2
	input  wire [7:0]  via_pa_o,
	input  wire [7:0]  via_pa_oe,
	output wire [7:0]  via_pa_i,

	// handshake
	input  wire        pmreq_n,      // VIA PB0
	output wire        pmack_n,      // VIA PB1
	output wire        pmint_n,      // VIA CB1
	output wire        onesec,       // VIA CA2

	input  wire        tick60,       // 60.15 Hz, rising edge = INT1
	input  wire        anykey,       // a key is down: wakes the PMU
	input  wire        reset_sw,     // 1 = the programmer's reset switch is down

	// ADB, open collector: the PMU's pin out, the devices' pull-down in
	output wire        adb_host_n,   // P4 bit 0, 0 = PMU pulls low
	input  wire        adb_dev_n,    // 0 = a device pulls low

	output wire        cpu_run,      // 0 = hold the 68000 in reset
	output wire        disp_blank,   // 1 = backlight / display off
	output wire        sound_off,    // 1 = sound amplifier unpowered
	output wire [7:0]  power,        // P0 pins (SYS_PWR/ = 7)

	// PRAM image (.NVR) port; see "PRAM" below. pram_dout is the byte at
	// pram_addr one clock after the address is presented.
	input  wire        pram_we,
	input  wire [7:0]  pram_addr,    // image byte offset
	input  wire [7:0]  pram_din,
	output wire [7:0]  pram_dout,
	input  wire        pram_reading, // a save is reading: keep the port's
	                                 // address steady
	output wire        pram_changed  // pulse: the firmware wrote PRAM
);

	// -------------------------------------------------------------------
	// firmware load: split each word into two byte writes

	reg        hi_pending = 1'b0;
	reg [12:0] hi_addr;
	reg  [7:0] hi_data;
	reg        pmu_rom_wr;
	reg [12:0] pmu_rom_addr;
	reg  [7:0] pmu_rom_data;

	always @(posedge clk) begin
		pmu_rom_wr <= 1'b0;
		if (rom_wr) begin
			pmu_rom_wr   <= rom_addr < 13'h1800;
			pmu_rom_addr <= {rom_addr[12:1], 1'b0};
			pmu_rom_data <= rom_data[7:0];
			hi_pending   <= 1'b1;
			hi_addr      <= {rom_addr[12:1], 1'b1};
			hi_data      <= rom_data[15:8];
		end else if (hi_pending) begin
			pmu_rom_wr   <= hi_addr < 13'h1800;
			pmu_rom_addr <= hi_addr;
			pmu_rom_data <= hi_data;
			hi_pending   <= 1'b0;
		end
	end

	// -------------------------------------------------------------------
	// the PMU

	wire [7:0] p0_out, p1_out, p2_out, p3_out;
	wire [7:0] p0_dir, p1_dir, p2_dir, p3_dir;
	wire [3:0] p4_out, p4_dir;

	// pins that neither side drives float high
	wire [7:0] pmu_p2 = (p2_out | ~p2_dir);
	wire [7:0] via_pa = (via_pa_o | ~via_pa_oe);
	wire [7:0] p2_bus = pmu_p2 & via_pa;

	wire [7:0] p3_pin = p3_out | ~p3_dir;
	wire [3:0] p4_pin = p4_out | ~p4_dir;

	// MiSTer sends time at core load. Keep it advancing while the PMU waits
	// for a key and across PMU resets, then snapshot it on SYS_PWR/ assertion.
	reg        timestamp_toggle = 1'b0;
	reg        time_valid = 1'b0;
	reg [24:0] second_divider = 25'd0;
	reg [31:0] mac_seconds;
	wire       timestamp_update = timestamp[32] != timestamp_toggle;
	wire       second_elapsed = second_divider == 25'd31_334_399;
	wire [31:0] next_second = mac_seconds + 1'b1;
	always @(posedge clk) begin
		if (timestamp_update) begin
			timestamp_toggle <= timestamp[32];
			time_valid <= 1'b1;
			second_divider <= 25'd0;
			mac_seconds <= timestamp[31:0] + 32'd2082844800;
		end else if (time_valid) begin
			if (second_elapsed) begin
				second_divider <= 25'd0;
				mac_seconds <= next_second;
			end else begin
				second_divider <= second_divider + 1'b1;
			end
		end
	end

	// PRAM. The firmware keeps the 128 PRAM bytes at RAM $2F-$AE and their
	// sum at $AF (routine $EF84: one CLC, then ADC over the block, so each
	// carry feeds the next add). It checks them only at its reset:
	// a mismatch, or a matching sum over all-zero PRAM, makes it zero the
	// block and store its own defaults. Commands $31 (PRAM write) and $32
	// (XPRAM write) store at $2F + address and then refresh $AF; classic
	// PRAM bytes share XPRAM's offsets ($08-$0B, $10-$1F). The Mac OS maps
	// XPRAM $00-$1F, $40-$5F, $70-$8F and $E0-$FF onto $00-$7F.
	//
	// The .NVR image holds the block as the firmware stores it: image
	// bytes 0-127 are $2F-$AE and byte 128 is the sum at $AF. Bytes
	// 129-255 read as zero and ignore writes. Keeping the sum lets the
	// firmware reject a damaged image at its next reset.
	wire       pram_in_image = pram_addr <= 8'd128;
	reg        pram_in_image_q = 1'b0;
	wire [7:0] ext_q;
	always @(posedge clk) pram_in_image_q <= pram_in_image;
	assign pram_dout = pram_in_image_q ? ext_q : 8'h00;

	wire       cpu_ram_wr;
	wire [7:0] cpu_ram_addr;
	assign pram_changed = cpu_ram_wr && cpu_ram_addr >= 8'h2F && cpu_ram_addr <= 8'hAF;

	// Firmware owns the clock once seeded. Write the four big-endian bytes
	// only once per assertion, or when the first timestamp arrives during it.
	// The seed shares the outside port with the PRAM image: image writes go
	// first, and the seed waits while a save reads.
	reg        clock_seeded = 1'b0;
	reg [2:0]  clock_bytes_left = 3'd0;
	reg [31:0] clock_seed;
	wire       ram_wr = clock_bytes_left != 0;
	wire       ram_ready = !pram_we && !pram_reading;
	wire       seed_we = ram_wr && ram_ready;
	wire       ext_we = pram_we ? pram_in_image : seed_we;
	wire [7:0] ext_addr = seed_we ? 8'h29 - {5'd0, clock_bytes_left}
	                              : 8'h2F + pram_addr;
	wire [7:0] ext_din = seed_we ? clock_seed[31:24] : pram_din;
	always @(posedge clk) begin
		if (reset || power[7]) begin
			clock_seeded <= 1'b0;
		end else if (!clock_seeded && time_valid && !timestamp_update && !ram_wr) begin
			clock_seeded <= 1'b1;
			clock_bytes_left <= 3'd4;
			clock_seed <= second_elapsed ? next_second : mac_seconds;
		end
		if (ram_wr && ram_ready) begin
			clock_bytes_left <= clock_bytes_left - 1'b1;
			clock_seed <= {clock_seed[23:0], 8'd0};
		end
	end

	// ADB is open collector. P4 bit 0 drives the bus through an inverter: 1
	// pulls it low (the firmware idles the pin at 0 and sends ~800 us high
	// pulses as attention). An undriven pin leaves the bus alone. P4 bit 1
	// reads the wired-AND.
	wire adb_pull = p4_dir[0] & p4_out[0];
	wire adb_line = ~adb_pull & adb_dev_n;

	// STOP CLK (P1 bit 2). The power-off and sleep loop at $F0EA calls the
	// 60 Hz tick routine ($EB97: RTC, one-second clock), then pulses the
	// pin low and high ($F0F2-$F0F4). The rising edge stops the PMU's own
	// 3.9 MHz clock; the next rising edge of the 60 Hz clock restarts it,
	// and it carries on from where it stopped (Portable Developer Notes,
	// pp. 6-2-6-3). Without this the loop would run the tick routine
	// thousands of times per second and race the clock. The pin idles low
	// ($E8AD), so the restore of P1 at wake ($F11E) can't stop the clock.
	wire stop_pin = p1_dir[2] & p1_out[2];
	reg  stop_pin_d = 1'b0, tick60_d = 1'b0, clk_stop = 1'b0;
	always @(posedge clk) begin
		stop_pin_d <= stop_pin;
		tick60_d   <= tick60;
		if (reset || (tick60 && !tick60_d)) clk_stop <= 1'b0;
		else if (stop_pin && !stop_pin_d)   clk_stop <= 1'b1;
	end

	m50753 pmu
	(
		.clk        ( clk ),
		.reset      ( reset ),

		.rom_wr     ( pmu_rom_wr ),
		.rom_addr   ( pmu_rom_addr ),
		.rom_data   ( pmu_rom_data ),
		.rom_bank(1'b0), .rom_write_bank(1'b0),
		.ext_we     ( ext_we ),
		.ext_addr   ( ext_addr ),
		.ext_din    ( ext_din ),
		.ext_q      ( ext_q ),
		.cpu_ram_wr   ( cpu_ram_wr ),
		.cpu_ram_addr ( cpu_ram_addr ),

		.p0_in      ( 8'hFF ),
		// P1 bit 3 is CHRG ON/: low = charger connected. MAME drives it high,
		// which the firmware takes as running on the battery ($EA83).
		.p1_in      ( {4'b0000, 1'b0, 1'b0, anykey, 1'b0} ),
		.p2_in      ( p2_bus ),
		// P3 bit 0 is RESET/, the reset switch's level: the INT2 handler
		// ($F325) holds the 68000 in reset until it reads high again
		.p3_in      ( {pmreq_n, 6'h3F, ~reset_sw} ),
		.p4_in      ( {2'b11, adb_line, 1'b1} ),
		.p0_out     ( p0_out ), .p1_out ( p1_out ), .p2_out ( p2_out ),
		.p3_out     ( p3_out ), .p4_out ( p4_out ),
		.p0_dir     ( p0_dir ), .p1_dir ( p1_dir ), .p2_dir ( p2_dir ),
		.p3_dir     ( p3_dir ), .p4_dir ( p4_dir ),
		.in_port    ( 8'h20 ),    // bit 5 high: no target disk mode
		// the firmware reads channel 1 (battery voltage, to $1E: low-battery
		// warning below PRAM $71, shutdown below $72, charge done at $D0+)
		// and channel 0 (to $1F, compared with $73 but the result unused)
		.ad_channel (  ),
		.ad_value   ( 8'hFF ),
		.int1       ( tick60 ),
		.int2       ( reset_sw ),
		.clk_stop   ( clk_stop ),
		.cycle_ce   (  )
	);

	assign via_pa_i   = p2_bus;
	assign onesec     = p3_pin[4];
	assign pmint_n    = p3_pin[5];
	assign pmack_n    = p3_pin[6];

	// reset is held unless the PMU actively drives the line high
	assign cpu_run    = p3_dir[1] & p3_out[1];

	assign adb_host_n = ~adb_pull;
	assign disp_blank = ~p4_pin[2] | power[7];
	assign sound_off  = power[5] | power[7];
	assign power      = p0_out | ~p0_dir;

endmodule
