// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// tb_pmu.sv -- run the Portable PMU firmware through pmu_glue.sv.
//
// Usage (ModelSim): see sim/pmu/run.ps1. The firmware image is not in git;
// pass it as +rom=<hex file> (one byte per line, $E800 first), made by
// sim/pmu/rom2hex.py from rom/PMU*.bin.
//
// Port inputs idle as pmu_glue.sv drives them: IN port $20 (normal boot),
// P1 $00 (charger connected), P2 floating high, P3 bit 7 = PMREQ/ high,
// P4 ADB line high with external pull-ups. INT1 is the 60.15 Hz tick.
// P1 bit 1 is "any key down"; +key=<ms> presses one, which wakes the PMU
// from its power-off loop.

`timescale 1ns/1ps

module tb_pmu;
	reg clk = 0;
	always #15.957 clk = ~clk;          // 31.3344 MHz

	reg reset = 1;
	reg int1 = 0;
	reg [7:0] p2_in = 8'hFF;
	reg       pmreq_n = 1'b1;
	reg       anykey = 1'b0;    // P1 bit 1: a key is down (+key=<ms>)
	reg       reset_sw = 1'b0;  // the programmer's reset switch
	reg [32:0] timestamp = 33'd0;
	integer   key_ms;

	wire [7:0] power;
	wire       cpu_run, disp_blank, sound_off;

	// .NVR image port, driven by +check_pram below
	reg        pram_we = 1'b0;
	reg  [7:0] pram_addr = 8'd0, pram_din = 8'd0;
	wire [7:0] pram_dout;
	wire       pram_changed;

	pmu_glue glue
	(
		.clk        ( clk ),
		.reset      ( reset ),
		.timestamp  ( timestamp ),
		.rom_wr     ( 1'b0 ),
		.rom_addr   ( 13'd0 ),
		.rom_data   ( 16'd0 ),
		.via_pa_o   ( p2_in ),
		.via_pa_oe  ( 8'hFF ),
		.via_pa_i   ( ),
		.pmreq_n    ( pmreq_n ),
		.pmack_n    ( ), .pmint_n ( ), .onesec ( ),
		.tick60     ( int1 ),
		.anykey     ( anykey ),
		.reset_sw   ( reset_sw ),
		.adb_host_n ( ),
		.adb_dev_n  ( 1'b1 ),
		.cpu_run    ( cpu_run ),
		.disp_blank ( disp_blank ),
		.sound_off  ( sound_off ),
		.power      ( power ),
		.pram_we      ( pram_we ),
		.pram_addr    ( pram_addr ),
		.pram_din     ( pram_din ),
		.pram_dout    ( pram_dout ),
		.pram_reading ( 1'b0 ),
		.pram_changed ( pram_changed )
	);

	// +check_pram: the .NVR image port against the firmware's own PRAM
	// check. A blank PMU stores its defaults ($4E $3E $C8 at image $42-$44)
	// with a matching sum at image byte 128; an image with a good sum
	// survives a PMU reset; one with a bad sum is replaced by the defaults.
	integer    pram_changes = 0;
	always @(posedge clk) if (pram_changed) pram_changes <= pram_changes + 1;

	reg [7:0] img [0:255];
	task automatic pram_read_all;
		integer a;
		for (a = 0; a < 256; a = a + 1) begin
			@(negedge clk) pram_addr = a;
			@(negedge clk) img[a] = pram_dout;
		end
	endtask
	task automatic pram_write(input integer a, input [7:0] d);
		@(negedge clk) begin pram_we = 1; pram_addr = a; pram_din = d; end
		@(negedge clk) pram_we = 0;
	endtask
	// the firmware's sum ($EF84): one CLC, then ADC over the block, so each
	// carry goes into the next byte's add
	function automatic [7:0] img_sum;
		integer a;
		reg [8:0] s;
		s = 0;
		for (a = 0; a < 128; a = a + 1) s = s[7:0] + img[a] + s[8];
		img_sum = s[7:0];
	endfunction
	task automatic pmu_restart;
		@(negedge clk) reset = 1;
		repeat (20) @(negedge clk);
		reset = 0;
		#50_000_000;
	endtask
	task automatic expect_defaults(input string when);
		integer a;
		pram_read_all;
		for (a = 0; a < 256; a = a + 1)
			if (img[a] !== ((a == 'h42) ? 8'h4E : (a == 'h43) ? 8'h3E :
			                (a == 'h44) ? 8'hC8 : (a == 128) ? 8'h55 : 8'h00))
				$fatal(1, "%s: image byte %0d = %02x, expected the firmware defaults",
				       when, a, img[a]);
	endtask

	reg pram_checked = 0;
	initial if ($test$plusargs("check_pram")) begin
		integer a;
		wait (!reset);
		#50_000_000;
		expect_defaults("blank PMU");
		if (pram_changes == 0) $fatal(1, "pram_changed never pulsed");

		for (a = 0; a < 128; a = a + 1) img[a] = a ^ 8'h5A;
		for (a = 0; a < 128; a = a + 1) pram_write(a, img[a]);
		pram_write(128, img_sum());
		pram_write(200, 8'hA5);              // outside the image: ignored
		pmu_restart;
		pram_read_all;
		for (a = 0; a < 128; a = a + 1)
			if (img[a] !== (a ^ 8'h5A))
				$fatal(1, "good image byte %0d = %02x after PMU reset", a, img[a]);
		for (a = 129; a < 256; a = a + 1)
			if (img[a] !== 8'h00)
				$fatal(1, "image byte %0d = %02x, expected 0", a, img[a]);

		pram_write(128, img_sum() ^ 8'h01);
		pmu_restart;
		expect_defaults("bad sum");
		pram_checked = 1;
		$display("PASS: PRAM image kept with a good sum, replaced by defaults with a bad one");
	end

	wire [7:0] p0_out = glue.p0_out, p1_out = glue.p1_out;
	wire [7:0] p2_out = glue.p2_out, p3_out = glue.p3_out;
	wire [7:0] p0_dir = glue.p0_dir, p1_dir = glue.p1_dir;
	wire [7:0] p2_dir = glue.p2_dir, p3_dir = glue.p3_dir;
	wire [3:0] p4_out = glue.p4_out, p4_dir = glue.p4_dir;

	localparam CHECK_UNIX_TIME = 32'd1700000000;
	localparam CHECK_MAC_TIME = 32'hE179A180;
	wire [31:0] pmu_time = {glue.pmu.ram['h25], glue.pmu.ram['h26],
	                       glue.pmu.ram['h27], glue.pmu.ram['h28]};
	reg clock_checked = 0;
	reg test_passed = 0;
	initial if ($test$plusargs("check_clock")) begin
		wait (!reset);
		@(negedge clk);
		timestamp = {1'b1, CHECK_UNIX_TIME};
		wait (power[7] === 1'b0);
		repeat (8) @(negedge clk);
		if (cpu_run || pmu_time !== CHECK_MAC_TIME)
			$fatal(1, "PMU clock at power-on: got %08x, expected %08x", pmu_time, CHECK_MAC_TIME);
		timestamp = {1'b0, CHECK_UNIX_TIME + 32'd50};
		repeat (8) @(negedge clk);
		if (pmu_time !== CHECK_MAC_TIME)
			$fatal(1, "Host timestamp update overwrote the running PMU clock");
		wait (cpu_run);
		clock_checked = 1;
		$display("PASS: PMU clock seeded once in big-endian order before 68000 release");
	end

	// +check_power (with a key press): after power-on the firmware reports
	// the charger connected and a full battery, the rails are on, and
	// the reset switch holds the 68000 in reset while down and releases it
	// afterwards without another key press.
	reg power_checked = 0;
	initial if ($test$plusargs("check_power")) begin
		wait (cpu_run);
		if (power[7] || sound_off || disp_blank)
			$fatal(1, "running with P0=%02x sound_off=%b disp_blank=%b",
			       power, sound_off, disp_blank);
		// the battery code ($EA5E) runs once a second, on the one-second
		// pulse (P3 bit 4 low)
		@(negedge glue.onesec);
		// the fast-charge state machine ($21) steps once a second too: a full
		// battery goes 0 -> 1 (HICHG on) -> 2 -> 3 (HICHG off)
		repeat (3) @(negedge glue.onesec);
		#200_000_000;
		// battery status ($1D): bit 0 charger connected, 3 dead, 4 low
		if (glue.pmu.ram['h1D][0] !== 1'b1 || glue.pmu.ram['h1D][4:3] !== 2'b00 ||
		    glue.pmu.ram['h1E] !== 8'hFF || glue.p1_out[5])
			$fatal(1, "battery status %02x, level %02x, HICHG %b",
			       glue.pmu.ram['h1D], glue.pmu.ram['h1E], glue.p1_out[5]);
		reset_sw = 1;
		#20_000_000;
		if (cpu_run) $fatal(1, "reset switch down, 68000 still running");
		#80_000_000;
		reset_sw = 0;
		#300_000_000;
		if (!cpu_run) $fatal(1, "68000 not restarted after the reset switch");
		if (power[7]) $fatal(1, "SYS_PWR/ high after the reset switch");
		power_checked = 1;
		$display("PASS: charger path, rails on, reset switch restarts the 68000");
	end

	// +check_sleep (no key press, about 4 s): in the power-off loop at
	// $F0EA, the same loop the sleep command ($7F) ends in, STOP CLK halts
	// the PMU until each 60 Hz edge, so its clock ($25-$28) advances one
	// second per second, the one-second output (P3 bit 4) toggles once per
	// second, and the PMU runs only a small fraction of its cycles.
	longint cycles = 0;
	always @(posedge clk) if (glue.pmu.cycle_ce) cycles <= cycles + 1;
	integer onesec_edges = 0;
	reg     onesec_d = 0;
	always @(posedge clk) begin
		onesec_d <= glue.onesec;
		if (glue.onesec && !onesec_d) onesec_edges <= onesec_edges + 1;
	end

	reg sleep_checked = 0;
	initial if ($test$plusargs("check_sleep")) begin
		reg [31:0] t0, t1;
		longint    c0, c1;
		integer    edges0;
		wait (!reset);
		#500_000_000;
		if (!power[7] || cpu_run) $fatal(1, "not powered off: P0=%02x", power);
		// measure from the first second onwards
		wait (pmu_time != 0);
		#100_000_000;
		t0 = pmu_time; c0 = cycles; edges0 = onesec_edges;
		#(64'd3_000_000_000);
		t1 = pmu_time; c1 = cycles;
		$display("power-off loop, 3 s: clock %0d -> %0d, %0d one-second edges, %0d PMU cycles (%0d free-running)",
		         t0, t1, onesec_edges - edges0, c1 - c0, 3 * 983040);
		if (t1 - t0 < 2 || t1 - t0 > 4)
			$fatal(1, "PMU clock advanced %0d s in 3 s", t1 - t0);
		if (onesec_edges - edges0 < 2 || onesec_edges - edges0 > 4)
			$fatal(1, "%0d one-second edges in 3 s", onesec_edges - edges0);
		if (c1 - c0 > 3 * 983040 / 10)
			$fatal(1, "PMU ran %0d cycles in 3 s: STOP CLK not stopping it", c1 - c0);
		sleep_checked = 1;
		$display("PASS: STOP CLK halts the PMU between 60 Hz ticks; clock keeps time");
	end

	string romfile;
	integer trace, ms;
	initial begin
		if (!$value$plusargs("rom=%s", romfile)) begin
			$display("need +rom=<hex>");
			$finish;
		end
		$readmemh(romfile, glue.pmu.rom);
		if (!$value$plusargs("ms=%d", ms)) ms = 20;
		if (!$value$plusargs("key=%d", key_ms)) key_ms = -1;
		trace = $fopen("pmu_trace.txt", "w");
		repeat (20) @(posedge clk);
		reset = 0;
	end

	// 60.15 Hz INT1: a short pulse every 16.625 ms
	always begin
		#16_625_000;
		int1 = 1;
		#10_000;
		int1 = 0;
	end

	// press a key at key_ms for 100 ms: the PMU's cue to power the Mac on
	initial begin
		wait (!reset);
		if (key_ms >= 0) begin
			#(key_ms * 1_000_000.0);
			anykey = 1;
			#100_000_000;
			anykey = 0;
		end
	end

	// trace each instruction fetch: cycle count, PC, A X Y S P

	always @(posedge clk)
		if (!reset && glue.pmu.cpu.state == 5'd2 && !(glue.pmu.cpu.irq && !glue.pmu.cpu.P[2]))
			$fdisplay(trace, "%0d %04X A=%02X X=%02X Y=%02X S=%02X P=%02X",
			          cycles, glue.pmu.cpu.PC, glue.pmu.cpu.A, glue.pmu.cpu.X, glue.pmu.cpu.Y,
			          glue.pmu.cpu.S, glue.pmu.cpu.P);
		else if (!reset && glue.pmu.cpu.state == 5'd2)
			$fdisplay(trace, "%0d IRQ vec=%04X", cycles, glue.pmu.irq_vector);

	// port output changes
	reg [7:0] last0, last1, last2, last3;
	reg [3:0] last4;
	always @(posedge clk) begin
		last0 <= p0_out & p0_dir; last1 <= p1_out & p1_dir;
		last2 <= p2_out & p2_dir; last3 <= p3_out & p3_dir;
		last4 <= p4_out & p4_dir;
		if (!reset && ((p0_out & p0_dir) != last0 || (p1_out & p1_dir) != last1 ||
		    (p2_out & p2_dir) != last2 || (p3_out & p3_dir) != last3 ||
		    (p4_out & p4_dir) != last4))
			$fdisplay(trace, "%0d PORTS P0=%02X/%02X P1=%02X/%02X P2=%02X/%02X P3=%02X/%02X P4=%X/%X",
			          cycles, p0_out, p0_dir, p1_out, p1_dir, p2_out, p2_dir,
			          p3_out, p3_dir, p4_out, p4_dir);
	end

	initial begin
		#1;
		wait (!reset);
		#(ms * 1_000_000.0);
		$fclose(trace);
		if ($test$plusargs("check_clock") && !clock_checked)
			$fatal(1, "PMU did not complete power-on in %0d ms", ms);
		if ($test$plusargs("check_power") && !power_checked)
			$fatal(1, "power check did not finish in %0d ms", ms);
		if ($test$plusargs("check_sleep") && !sleep_checked)
			$fatal(1, "sleep check did not finish in %0d ms", ms);
		if ($test$plusargs("check_pram") && !pram_checked)
			$fatal(1, "PRAM check did not finish in %0d ms", ms);
		test_passed = 1;
		$finish;
	end
endmodule
