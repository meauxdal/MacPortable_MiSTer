// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// tb_adb.sv -- check rtl/adb_bus.sv against an ADB host that bit-bangs the
// line with spec timings, as the PMU firmware does.
//
// Usage: see sim/adb/run.ps1. Prints PASS/FAIL per check and a summary.

`timescale 1ns/1ps

module tb_adb;
	reg clk = 0;
	always #15.957 clk = ~clk;          // 31.3344 MHz

	reg         reset = 1;
	reg         host_n = 1;
	wire        dev_n;
	wire        bus = host_n & dev_n;
	reg  [10:0] ps2_key = 0;
	reg  [24:0] ps2_mouse = 0;
	reg  [5:0] mouse_div_quarters = 6'd4;
	wire        capslock, anykey;

	adb_bus dut
	(
		.clk       ( clk ),
		.reset     ( reset ),
		.host_n    ( host_n ),
		.dev_n     ( dev_n ),
		.ps2_key   ( ps2_key ),
		.ps2_mouse ( ps2_mouse ),
		.mouseDivQuarters ( mouse_div_quarters ),
		.capslock  ( capslock ),
		.anykey    ( anykey )
	);

	integer errors = 0;

	task check(input [255:0] what, input ok);
		begin
			if (ok) $display("PASS %0s", what);
			else begin
				$display("FAIL %0s", what);
				errors = errors + 1;
			end
		end
	endtask

	// --- host side -----------------------------------------------------

	task low_high(input integer low_us, input integer high_us);
		begin
			host_n = 0; #(low_us * 1000);
			host_n = 1; #(high_us * 1000);
		end
	endtask

	task send_bit(input b);
		if (b) low_high(35, 65); else low_high(65, 35);
	endtask

	// SRQ seen: how long the line stayed low from the stop bit's start
	integer stop_low_us;

	task command(input [7:0] c);
		integer i;
		time t0;
		begin
			low_high(800, 65);                  // attention, sync
			for (i = 7; i >= 0; i = i - 1)
				send_bit(c[i]);
			// stop bit: 65 us low, then watch for a device holding it
			t0 = $time;
			host_n = 0; #65000;
			host_n = 1;
			wait (bus);
			stop_low_us = ($time - t0) / 1000;
		end
	endtask

	// listen data: turnaround, start bit, 16 bits, stop bit
	task listen_data(input [15:0] d);
		integer i;
		begin
			#200000;
			send_bit(1'b1);
			for (i = 15; i >= 0; i = i - 1)
				send_bit(d[i]);
			low_high(65, 300);
		end
	endtask

	// talk reply: wait up to 400 us for a start bit, then read 16 bits
	reg  [15:0] reply;
	reg         replied;

	task read_reply;
		integer i;
		time t_fall;
		begin
			replied = 0;
			reply = 16'hxxxx;
			fork : wait_start
				begin wait (!bus); replied = 1; disable wait_start; end
				begin #400000; disable wait_start; end
			join
			if (replied) begin
				for (i = 0; i < 17; i = i + 1) begin
					wait (!bus); t_fall = $time;
					wait (bus);
					if (i > 0) reply = {reply[14:0], ($time - t_fall) < 50000};
					else if (($time - t_fall) >= 50000) replied = 0; // start must be 1
				end
				wait (!bus); wait (bus);                // stop bit
				#200000;
			end
		end
	endtask

	task talk(input [7:0] c);
		begin
			command(c);
			read_reply;
		end
	endtask

	// --- PS/2 side -----------------------------------------------------

	task key(input [8:0] code, input press);
		begin
			ps2_key = {~ps2_key[10], press, code};
			#1000;
		end
	endtask

	task mouse_move(input signed [8:0] dx, input signed [8:0] dy, input btn);
		begin
			ps2_mouse = {~ps2_mouse[24], dy[7:0], dx[7:0], 2'b00, dy[8], dx[8],
			             3'b000, btn};
			#1000;
		end
	endtask

	task check_mouse_scale(input [5:0] div_quarters);
		reg [6:0] counts;
		begin
			command(8'h31); // Flush the mouse, including its fractional remainder.
			mouse_div_quarters = div_quarters;
			mouse_move(-9'sd27, -9'sd27, 1'b0);
			#10000;
			talk(8'h3C);
			counts = 60 / div_quarters;
			$display("Mouse divisor %0d/4", div_quarters);
			check("signed ADB X and Y motion", replied && reply == {1'b1, counts, 1'b1, -counts});
		end
	endtask

	initial begin
		#2000 reset = 0;
		#100000;

		talk(8'h2F);  // keyboard Talk R3
		check("kbd talk R3 = $6202", replied && reply == 16'h6202);
		talk(8'h3F);  // mouse Talk R3
		check("mouse talk R3 = $6301", replied && reply == 16'h6301);
		talk(8'h2C);  // keyboard Talk R0, no keys
		check("kbd talk R0 idle: no reply", !replied);
		check("no SRQ while idle", stop_low_us < 100);

		key(9'h01C, 1);   // 'A' down: ADB $00
		check("anykey with A down", anykey);
		talk(8'h3C);      // mouse Talk R0: keyboard has data -> SRQ
		check("SRQ from keyboard", stop_low_us >= 250 && stop_low_us <= 350);
		check("mouse talk R0 idle: no reply", !replied);
		talk(8'h2C);
		check("kbd talk R0 = A down $00FF", replied && reply == 16'h00FF);
		key(9'h01C, 0);
		check("anykey clear after release", !anykey);
		talk(8'h2C);
		check("kbd talk R0 = A up $80FF", replied && reply == 16'h80FF);
		talk(8'h2C);
		check("kbd queue empty", !replied);

		mouse_move(9'sd10, 9'sd0, 1'b0);  // x+10 counts, div 1: 5 ADB counts
		#10000;
		talk(8'h2C);
		check("SRQ from mouse", stop_low_us >= 250);
		talk(8'h3C);
		check("mouse talk R0 = $8085", replied && reply == 16'h8085);
		talk(8'h3C);
		check("mouse remainder < 1 count: no reply", !replied);
		mouse_move(9'sd0, 9'sd0, 1'b1);   // button down
		#10000;
		talk(8'h3C);
		check("mouse button down $0080", replied && reply == 16'h0080);

		check_mouse_scale(6'd1);
		check_mouse_scale(6'd2);
		check_mouse_scale(6'd3);
		for (int divisor = 1; divisor <= 12; divisor++)
			check_mouse_scale(6'(4 * divisor));

		command(8'h31);
		mouse_div_quarters = 6'd3;
		mouse_move(9'sd1, 9'sd1, 1'b0);
		#10000;
		talk(8'h3C);
		check("3/4 divisor retains sub-count input", !replied);
		mouse_move(9'sd1, 9'sd1, 1'b0);
		#10000;
		talk(8'h3C);
		check("3/4 divisor reports accumulated motion", replied && reply == 16'hFF81);

		// Motion during a reply must all reach the next one.
		command(8'h31);
		mouse_div_quarters = 6'd4;
		mouse_move(9'sd9, 9'sd0, 1'b0);
		#10000;
		command(8'h3C);
		fork
			read_reply;
			begin #1000000; mouse_move(9'sd18, 9'sd0, 1'b0); end
		join
		check("reply before new motion = 5", replied && reply == 16'h8085);
		talk(8'h3C);
		check("motion during a reply = 10", replied && reply == 16'h808A);

		command(8'h2B);   // keyboard Listen R3: move to address 5
		listen_data(16'h65FE);
		talk(8'h5F);
		check("kbd moved to address 5", replied && reply == 16'h6502);
		talk(8'h2F);
		check("nothing left at address 2", !replied);

		command(8'h5A);   // Listen R2: LEDs
		listen_data(16'hFFFA);
		talk(8'h5E);
		check("kbd R2 LEDs = 2", replied && reply[2:0] == 3'b010);

		key(9'h058, 1); key(9'h058, 0);   // Caps Lock locks
		talk(8'h5C);
		check("caps lock down", replied && reply == 16'h39FF && capslock);
		talk(8'h5C);
		check("caps lock release not sent", !replied);

		command(8'h00);   // SendReset
		#300000;
		talk(8'h2F);
		check("SendReset: keyboard back at 2", replied && reply == 16'h6202);

		$display("%0d errors", errors);
		if (errors) $fatal(1, "ADB regression failed");
		$finish;
	end
endmodule
