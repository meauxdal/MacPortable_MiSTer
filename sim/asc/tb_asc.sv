// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps
// The Portable's ASC port: db0's se30_asc.v behind dataController_top's
// adapter (D8-D15, A0 = /UDS, the read buffer, one strobe per cycle, DTACK
// held until the byte is latched). The chip itself is db0's bench's job
// (MacSE30_MiSTer_db0/sim/asc); this checks the wiring around it.
module tb_asc;
	reg clk = 0;
	always #5 clk = ~clk;
	reg c16 = 0;
	always @(posedge clk) c16 <= !c16;
	reg reset = 1;
	wire reset_n = !reset;
	reg as_n = 1, uds_n = 1, lds_n = 1, rw = 1;
	reg [23:0] addr = 0;
	reg [15:0] data_in = 0;
	wire asc_select, pds_select, asc_hold;
	reg powerbook100 = 0, portable_backlit = 0;
	wire [15:0] data_out;
	wire [2:0] ipl_n;
	wire signed [15:0] left, right;
	reg via_n = 1, scc_n = 1;

	addrDecoder decode(.address(addr), ._cpuAS(as_n), .memoryOverlayOn(1'b0),
		.ramMB(4'd1), .selectASC(asc_select), .selectPDSID(pds_select));
	dataController_top dc (
		.clk32(clk), .clk16_en_p(c16), .asc_bus_hold(asc_hold),
		.selectASC(asc_select), .cpuAddrLow(addr[15:1]),
		.powerbook100(powerbook100), .portableBacklit(portable_backlit),
		.selectSWIM(1'b0), .selectVIA(1'b0), .selectSCC(1'b0),
		.pb030_io(1'b0), .pb030_reset_n(1'b0), .pb030_scsi_dma(1'b0),
		.interruptSwitch(1'b0),
		.selectSCSI(1'b0), .selectVRAM(1'b0), .selectPDSID(pds_select), .selectNone(1'b0),
		.cpuDataIn(data_in), .cpuDataOut(data_out), ._cpuIPL(ipl_n), ._cpuRW(rw),
		._cpuUDS(uds_n), ._cpuLDS(lds_n), .asc_l(left), .asc_r(right)
	);

	// Wait out DTACK the way the CPU would; give up after 16 clocks.
	task automatic await_dtack;
		integer n;
		n = 0;
		while (asc_select && asc_hold) begin
			@(negedge clk);
			n = n + 1;
			if (n > 16) $fatal(1, "DTACK withheld at %h", addr);
		end
	endtask

	// The 68000 drives a byte write on both halves.
	task automatic write_bus(input [15:0] offset, value, input [1:0] lanes);
		@(negedge clk);
		addr = {8'hfb, offset};
		rw = 0;
		as_n = 0;
		@(negedge clk);
		data_in = value;
		{uds_n, lds_n} = ~lanes;
		@(negedge clk);
		await_dtack;
		@(negedge clk);
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	task automatic write_byte(input [15:0] offset, input [7:0] value);
		write_bus(offset, {value, value}, offset[0] ? 2'b01 : 2'b10);
	endtask

	task automatic read_bus(input [15:0] offset, expected, mask, input [1:0] lanes,
		input [7:0] page = 8'hFB);
		@(negedge clk);
		addr = {page, offset};
		as_n = 0;
		rw = 1;
		{uds_n, lds_n} = ~lanes;
		@(negedge clk);
		await_dtack;
		@(negedge clk);
		if ((data_out & mask) !== expected)
			$fatal(1, "read %h = %h, expected %h masked by %h", addr, data_out, expected, mask);
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	task automatic expect_pcm(input integer l, r);
		repeat (3 * 1408) @(posedge clk);
		@(negedge clk);
		if (left !== 16'(l) || right !== 16'(r))
			$fatal(1, "PCM (%0d, %0d), expected (%0d, %0d)", left, right, l, r);
	endtask

	initial begin
		force dc._cpuReset = reset_n;
		force dc._viaIrq = via_n;
		force dc._sccIrq = scc_n;
		force dc.pmuSoundOff = 1'b0;
		repeat (2) @(negedge clk);
		reset = 0;
		read_bus('h0200, 'he1f7, 'hffff, 3, 'hfc);
		portable_backlit = 1;
		read_bus('h0200, 'ha500, 'hff00, 2, 'hfc);
		read_bus('h0200, 'ha5f7, 'hffff, 3, 'hfc);
		read_bus('h0201, 'h00f7, 'h00ff, 1, 'hfc);
		read_bus('h0202, 'hffff, 'hffff, 3, 'hfc);
		read_bus('h0000, 'hffff, 'hffff, 3, 'hfc);
		powerbook100 = 1;
		read_bus('h0200, 'hfff7, 'hffff, 3, 'hfc);
		$display("Portable LCD ID and absent SLIM adapter byte lanes passed");

		// Byte lanes: A0 is /UDS, the byte comes back on both halves.
		read_bus('h0800, 0, 'hffff, 3);           // version $00
		write_byte('h0000, 'h12);
		write_byte('h0001, 'h56);
		read_bus('h0000, 'h1212, 'hffff, 3);      // a word read: the even byte
		read_bus('h0001, 'h0056, 'h00ff, 1);
		write_byte('h0003, 'hab);
		write_bus('h0002, 'h3478, 3);             // a word write: the upper byte, to $0002
		read_bus('h0002, 'h3434, 'hffff, 3);
		read_bus('h0003, 'h00ab, 'h00ff, 1);  // untouched
		write_byte('h0807, 'h03);                 // an odd register
		read_bus('h0807, 'h0003, 'h00ff, 1);
		read_bus('h0806, 'h0000, 'hffff, 3);
		write_byte('h0807, 'h00);
		$display("ASC byte lanes passed");

		// Wavetable, phase and increment 0: every voice plays its byte 0.
		// Mono sums the four, ($30 + 3 * $20 - $80) x 252 = 4032.
		write_byte('h0000, 'h30);
		write_byte('h0200, 'h20);
		write_byte('h0400, 'h20);
		write_byte('h0600, 'h20);
		write_byte('h0806, 'he0);
		write_byte('h0801, 'h02);
		expect_pcm(4032, 4032);
		$display("ASC wavetable through the port passed");

		// FIFO mode, mono: a write anywhere in $000-$3FF appends to FIFO A.
		write_byte('h0801, 'h01);
		read_bus('h0804, 0, 'hffff, 3);
		write_byte('h0000, 'h81);
		expect_pcm(252, 252);
		if (ipl_n !== 3'b111) $fatal(1, "idle FIFO raised IRQ");
		for (integer n = 0; n < 1100; n = n + 1) write_byte('h0123, 'h80);
		if (ipl_n !== 3'b101) $fatal(1, "full FIFO must take level 2");
		via_n = 0;
		if (ipl_n !== 3'b101) $fatal(1, "ASC must take level 2 over VIA");
		// The read hands over the bits it clears: full A.
		read_bus('h0804, 'h0202, 'h0f0f, 3);
		if (ipl_n !== 3'b110) $fatal(1, "ASC acknowledgement must reveal VIA");
		read_bus('h0804, 0, 'hffff, 3);
		via_n = 1;
		// Draining past half empty raises it again.
		repeat (600 * 1408) @(posedge clk);
		@(negedge clk);
		if (ipl_n !== 3'b101) $fatal(1, "half empty must interrupt");
		scc_n = 0;
		read_bus('h0804, 'h0100, 'h0f00, 2);
		if (ipl_n !== 3'b101) $fatal(1, "SCC stays at level 2");
		scc_n = 1;
		#1;
		if (ipl_n !== 3'b111) $fatal(1, "level 2 did not clear");
		$display("ASC FIFO and IPL passed");

		$display("Portable ASC port passed");
		$finish;
	end

	initial begin
		#20_000_000;
		$fatal(1, "ASC simulation timed out");
	end
endmodule
