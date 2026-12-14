// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps
module tb_scc;
	reg clk = 0;
	always #5 clk = ~clk;
	reg reset_n = 0;
	reg [1:0] phase = 0;
	always @(posedge clk) phase <= phase + 1'b1;
	reg as_n = 1, uds_n = 1, lds_n = 1, rw = 1;
	reg [23:0] addr = 0;
	reg [15:0] data_in = 0;
	wire selected, hold_bus;
	wire [15:0] data_out;
	wire [2:0] ipl_n;
	reg via_n = 1, switch_irq = 0;
	integer b_writes = 0;
	always @(posedge clk) if (dc.s.dat_wr && !dc.s.a1) b_writes <= b_writes + 1;

	addrDecoder decode(.address(addr), ._cpuAS(as_n), .memoryOverlayOn(1'b0),
		.ramMB(4'd1), .selectSCC(selected));
	dataController_top dc(
		.clk32(clk), .clk8_en_p(phase == 3), .selectSCC(selected),
		.cpuAddrRegLo(addr[2:1]), .cpuDataIn(data_in), .cpuDataOut(data_out),
		._cpuUDS(uds_n), ._cpuLDS(lds_n), ._cpuRW(rw), .scc_bus_hold(hold_bus),
		.selectSWIM(1'b0), .selectVIA(1'b0), .selectSCSI(1'b0), .selectVRAM(1'b0),
		.pb030_io(1'b0), .pb030_reset_n(1'b0), .pb030_scsi_dma(1'b0),
		.selectPDSID(1'b0), .selectASC(1'b0), .selectNone(1'b0),
		.interruptSwitch(switch_irq), ._cpuIPL(ipl_n),
		.serialIn(1'b1), .serialCTS(1'b1)
	);

	task automatic cycle(input [23:0] address, input read_bus, input [7:0] value,
		input [1:0] lanes, input integer expected_ticks, output reg [7:0] result);
		integer ticks;
		ticks = 0;
		@(negedge clk);
		as_n = 0;
		addr = address;
		rw = read_bus;
		#1;
		if (hold_bus !== 1'b1) $fatal(1, "SCC acknowledged before data strobe");
		repeat (2) @(negedge clk);
		{uds_n, lds_n} = ~lanes;
		data_in = {value, value};
		#1;
		while (hold_bus && ticks < 60) begin
			@(negedge clk);
			ticks = ticks + 1;
		end
		if (hold_bus !== 1'b0 || (expected_ticks >= 0 && ticks != expected_ticks))
			$fatal(1, "SCC wait at %h was %0d, expected %0d", address, ticks, expected_ticks);
		result = data_out[15:8];
		repeat (8) @(negedge clk);
		if (read_bus && data_out[15:8] !== result) $fatal(1, "SCC read changed before AS released");
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	reg [7:0] result;
	task automatic write_reg(input channel_a, input [3:0] index, input [7:0] value);
		reg [23:0] address;
		address = channel_a ? 24'hFD8002 : 24'hFD8000;
		cycle(address, 0, {4'b0, index}, 2, -1, result);
		cycle(address, 0, value, 2, 55, result);
	endtask

	task automatic expect_ipl(input [2:0] expected);
		#1;
		if (ipl_n !== expected) $fatal(1, "IPL pins %b, expected %b", ipl_n, expected);
	endtask

	initial begin
		force dc._cpuReset = reset_n;
		force dc._viaIrq = via_n;
		force dc.ascIrq = 1'b0;
		repeat (8) @(negedge clk);
		reset_n = 1;
		expect_ipl(3'b111);
		via_n = 0;
		expect_ipl(3'b110);
		switch_irq = 1;
		expect_ipl(3'b010);
		via_n = 1;
		expect_ipl(3'b011);
		switch_irq = 0;

		// An odd byte cannot disturb the selected register or start a recovery.
		cycle(24'hFD8002, 0, 8'h02, 2, 1, result);
		cycle(24'hFD8003, 0, 8'hFF, 1, 0, result);
		cycle(24'hFD8002, 0, 8'hA0, 2, 44, result);
		cycle(24'hFD8002, 0, 8'h02, 2, 55, result);
		cycle(24'hFD0002, 1, 8'h00, 2, 55, result);
		if (result !== 8'hA0) $fatal(1, "SCC high byte and register pointer");

		cycle(24'hFD8004, 0, 8'h35, 2, 55, result);
		write_reg(0, 8, 8'h59);
		if (b_writes != 2 || dc.s.chb.tbuf !== 8'h59)
			$fatal(1, "Direct and indirect B data writes must strobe once each");

		// The ROM's calibration order ($902416): the BRG runs before Zero
		// Count is enabled, since Zero Count reads 1 while the BRG is off,
		// and Reset Ext/Status reopens the latch.
		write_reg(0, 12, 8'hFF);
		write_reg(0, 13, 8'hFF);
		write_reg(0, 14, 8'h01);  // BRG from the board's RTxCB pin.
		write_reg(0, 15, 8'h02);
		cycle(24'hFD8000, 0, 8'h10, 2, 55, result);
		write_reg(0, 1, 8'h01);
		write_reg(0, 9, 8'h08);
		via_n = 0;
		expect_ipl(3'b110);
		repeat (261000) @(negedge clk);
		expect_ipl(3'b110);
		repeat (1200) @(negedge clk);
		expect_ipl(3'b101);
		switch_irq = 1;
		expect_ipl(3'b001);
		switch_irq = 0;
		cycle(24'hFD8000, 0, 8'h02, 2, 1, result);
		cycle(24'hFD0000, 1, 8'h00, 2, 55, result);
		if (result !== 8'hA2) $fatal(1, "SCC B external/status vector %h", result);
		cycle(24'hFD8000, 0, 8'h10, 2, 55, result);
		expect_ipl(3'b110);
		$display("PASS: SCC lane, bus recovery, register strobes, B baud clock and interrupt levels");
		$finish;
	end
endmodule
