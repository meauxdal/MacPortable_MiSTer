// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps

module tb_memory_slot;
	reg clk = 0;
	always #5 clk = ~clk;
	reg as_n = 1, uds_n = 1, lds_n = 1, rw = 1;
	reg [23:0] addr = 24'h900002;
	reg load_req = 0;
	reg turbo = 1, powerbook100 = 0, fast_ram = 0, reset_n = 1;
	wire ready, latch, cpu_slot, rom_n, ram_oe_n, ram_we_n, load_ack;
	wire phi2, slow_phi2, timing_hold;

	addrController_top dut (
		.clk(clk), .ramMB(4'd1), .cpuAddr(addr), .memoryOverlayOn(1'b0),
		.cpuTurbo(turbo), .powerbook100(powerbook100), .fastRam(fast_ram),
		._cpuReset(reset_n),
		.clk16_en_n(phi2), .clk8_en_n(slow_phi2), .memoryTimingHold(timing_hold),
		._cpuAS(as_n), ._cpuUDS(uds_n), ._cpuLDS(lds_n), ._cpuRW(rw),
		.memoryReady(ready), .memoryLatch(latch), .cpuBusControl(cpu_slot),
		._romOE(rom_n), ._ramOE(ram_oe_n), ._ramWE(ram_we_n),
		.dskLoadReqInt(load_req), .dskLoadReqExt(1'b0), .dskLoadAckInt(load_ack),
		.dskLoadAddrInt(22'd0), .dskLoadAddrExt(22'd0),
		.dskFetchReqInt(1'b0), .dskFetchReqExt(1'b0),
		.dskFetchAddrInt(22'd0), .dskFetchAddrExt(22'd0)
	);

	task automatic check_completion;
		if (ready !== 1'b0) $fatal(1, "Memory ready before the slot finished");
		@(posedge clk);
		@(negedge clk);
		if (ready !== 1'b1) $fatal(1, "Completed memory cycle was not acknowledged");
	endtask

	task automatic read_timing(input [23:0] address, input integer expected_age);
		integer age;
		age = 0;
		@(negedge clk);
		addr = address;
		rw = 1;
		as_n = 0;
		{uds_n, lds_n} = 2'b00;
		#1;
		while (timing_hold && age <= 67) begin
			@(posedge clk);
			if (turbo ? phi2 : slow_phi2) age = age + 1;
			@(negedge clk);
		end
		if (timing_hold !== 1'b0 || age != expected_age)
			$fatal(1, "Memory hold at %h was %0d, expected %0d", address, age, expected_age);
		repeat (2) @(negedge clk);
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	initial begin
		// Arrive after the slot begins. The ROM command must wait for the next one.
		wait (cpu_slot);
		@(negedge clk);
		as_n = 0;
		{uds_n, lds_n} = 2'b00;
		#1;
		if ({ready, rom_n} !== 2'b01) $fatal(1, "Late ROM request used an active slot");
		wait (latch);
		if (rom_n !== 1'b0) $fatal(1, "ROM select missing from granted slot");
		check_completion;
		as_n = 1;
		{uds_n, lds_n} = 2'b11;

		@(negedge clk);
		addr = 24'h000010;
		as_n = 0;
		rw = 0;
		repeat (16) begin
			@(negedge clk);
			if ({ready, ram_we_n} !== 2'b01) $fatal(1, "Write started before its byte strobe");
		end
		lds_n = 0;
		load_req = 1;
		wait (latch);
		if ({ram_oe_n, ram_we_n} !== 2'b10) $fatal(1, "Wrong SDRAM command for a RAM write");
		check_completion;

		// A change of direction under AS must invalidate the previous acknowledgment.
		lds_n = 1;
		rw = 1;
		@(negedge clk);
		lds_n = 0;
		#1;
		if (ready !== 1'b0) $fatal(1, "New transfer inherited the previous acknowledgment");
		wait (latch);
		if ({ram_oe_n, ram_we_n} !== 2'b01) $fatal(1, "Wrong SDRAM command for a RAM read");
		check_completion;
		as_n = 1;
		lds_n = 1;
		wait (load_ack);
		if ({cpu_slot, rom_n, ram_oe_n, ram_we_n} !== 4'b0111)
			$fatal(1, "Floppy write conflicted with a CPU slot");
		load_req = 0;
		$display("PASS: SDRAM slot boundaries, late strobes, direction changes and floppy arbitration");

		read_timing(24'h000010, 2);
		read_timing(24'h900002, 3);
		read_timing(24'hFE0002, 0);
		read_timing(24'hFE0200, 0);
		read_timing(24'hF70000, 0);
		read_timing(24'h000010, 66);
		read_timing(24'h900002, 67);
		turbo = 0;
		read_timing(24'h900002, 65);
		turbo = 1;
		read_timing(24'hFE0000, 0);
		read_timing(24'h000010, 2);
		read_timing(24'hFE0002, 0);
		reset_n = 0;
		@(negedge clk);
		reset_n = 1;
		read_timing(24'h900002, 3);
		fast_ram = 1;
		read_timing(24'h000010, 0);
		read_timing(24'h900002, 3);
		fast_ram = 0;
		powerbook100 = 1;
		read_timing(24'hFE0002, 0);
		read_timing(24'h000010, 0);
		read_timing(24'h900002, 3);
		$display("PASS: Portable idle holds, normal speed restore, reset, Fast RAM, and PowerBook 100 nominal timing");
		$finish;
	end

	initial #10000 $fatal(1, "Memory bus test timed out");
endmodule
