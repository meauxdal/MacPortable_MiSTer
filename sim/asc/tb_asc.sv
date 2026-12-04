`timescale 1ns/1ps
module tb_asc;
	reg clk = 0;
	always #5 clk = ~clk;
	reg reset = 1;
	wire reset_n = !reset;
	reg as_n = 1, uds_n = 1, lds_n = 1, rw = 1;
	reg [23:0] addr = 0;
	reg [15:0] data_in = 0;
	wire asc_select, pds_select;
	reg powerbook100 = 0, portable_backlit = 0;
	wire [15:0] data_out;
	wire [2:0] ipl_n;
	wire signed [15:0] left, right, mix_l, mix_r;
	reg signed [15:0] cd_l = 0, cd_r = 0;
	reg [1:0] cd_vol = 0;
	reg via_n = 1, scc_n = 1;

	addrDecoder decode(.address(addr), ._cpuAS(as_n), .memoryOverlayOn(1'b0),
		.ramMB(4'd1), .selectASC(asc_select), .selectPDSID(pds_select));
	dataController_top dc (
		.clk32(clk), .selectASC(asc_select), .cpuAddrLow(addr[15:1]),
		.powerbook100(powerbook100), .portableBacklit(portable_backlit),
		.selectSWIM(1'b0), .selectVIA(1'b0), .selectSCC(1'b0),
		.interruptSwitch(1'b0),
		.selectSCSI(1'b0), .selectVRAM(1'b0), .selectPDSID(pds_select), .selectNone(1'b0),
		.cpuDataIn(data_in), .cpuDataOut(data_out), ._cpuIPL(ipl_n), ._cpuRW(rw),
		._cpuUDS(uds_n), ._cpuLDS(lds_n), .asc_l(left), .asc_r(right)
	);
	cd_mix mix(.mac_l_in(left), .mac_r_in(right), .cd_l_in(cd_l), .cd_r_in(cd_r),
		.cd_vol(cd_vol), .out_l(mix_l), .out_r(mix_r));

	task automatic write_bus(input [15:0] offset, value, input [1:0] lanes);
		@(negedge clk);
		addr = {8'hfb, offset};
		rw = 0;
		as_n = 0;
		// AS comes first. Hold both the strobe and AS for several clocks.
		repeat (2) @(negedge clk);
		data_in = value;
		{uds_n, lds_n} = ~lanes;
		repeat (3) @(negedge clk);
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	task automatic read_bus(input [15:0] offset, expected, mask, input [1:0] lanes,
		input [7:0] page = 8'hFB);
		@(negedge clk);
		addr = {page, offset};
		as_n = 0;
		rw = 1;
		{uds_n, lds_n} = ~lanes;
		repeat (3) @(negedge clk);
		if ((data_out & mask) !== expected)
			$fatal(1, "read %h = %h, expected %h masked by %h", addr, data_out, expected, mask);
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	task automatic sample(input integer l, r);
		do @(posedge clk); while (!dc.asc.sample_tick);
		repeat (2) @(negedge clk);
		if (left !== 16'(l) || right !== 16'(r))
			$fatal(1, "PCM (%0d, %0d), expected (%0d, %0d)", left, right, l, r);
	endtask

	initial begin
		// Unrelated peripherals are omitted from this fixture.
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
		read_bus('h0800, 0, 'hffff, 3);
		read_bus('h1800, 'hffff, 'hffff, 3);
		write_bus('h0000, 'h1234, 3);
		write_bus('h0001, 'hff56, 1);
		read_bus('h0000, 'h1256, 'hffff, 3);

		// The ROM's mode-2 sequence writes two consecutive 68K words for each
		// 24-bit increment. Unequal voice pairs still produce dual mono.
		for (integer voice = 0; voice < 4; voice = voice + 1) begin
			write_bus(16'h0814 + 8*voice, 16'hff00, 3);
			write_bus(16'h0816 + 8*voice, 16'h8000, 3);
			read_bus(16'h0816 + 8*voice, 16'h8000, 'hffff, 3);
			write_bus(16'h0200*voice, voice < 2 ? 'h808a : 'h807a, 3);
			write_bus(16'h0200*voice + 2, voice < 2 ? 'h9480 : 'h7480, 3);
		end
		write_bus('h0806, 'he000, 3);
		write_bus('h0802, 'h0200, 2);
		write_bus('h0801, 'hff02, 1);
		sample(448, 448);
		sample(896, 896);
		read_bus('h0810, 16'h0001, 'hffff, 3);
		read_bus('h0812, 0, 'hffff, 3);
		cd_l = 32767;
		cd_r = -32768;
		#1;
		if (mix_l !== 16'sh7fff || mix_r !== -16'sd31872) $fatal(1, "CD mix saturation");
		cd_vol = 2;
		cd_l = 100;
		cd_r = -200;
		#1;
		if (mix_l !== 16'sd946 || mix_r !== 16'sd796) $fatal(1, "CD stereo gain");
		write_bus('h0801, 0, 1);
		sample(896, 896);

		// One byte followed by a word exercises an odd FIFO write pointer.
		write_bus('h0802, 'h0280, 3);
		if (ipl_n !== 3'b111) $fatal(1, "FIFO clear raised IRQ");
		read_bus('h0804, 0, 'hff00, 2);
		write_bus('h0801, 'h0001, 1);
		sample(896, 896);
		write_bus('h0101, 'h0081, 1);
		write_bus('h0100, 'h8283, 3);
		write_bus('h0400, 'h7f7e, 3);
		write_bus('h0600, 'h7d00, 2);
		sample(224, -224);
		sample(448, -448);
		sample(672, -672);
		sample(672, -672);
		write_bus('h0000, 'h9900, 2);
		write_bus('h0802, 'h0080, 1);
		sample(672, -672);
		read_bus('h0804, 0, 'hff00, 2);

		// Fill both FIFOs faster than playback to cross the full threshold,
		// including a word that straddles the 512-byte RAM bank boundary.
		write_bus('h0000, 'h8080, 3);
		write_bus('h0000, 'h8000, 2);
		write_bus('h0400, 'h8080, 3);
		write_bus('h0400, 'h8000, 2);
		for (integer n = 0; n < 520; n = n + 1) begin
			write_bus('h0000, n == 254 ? 'h8485 : 'h8080, 3);
			write_bus('h0400, n == 254 ? 'h7675 : 'h8080, 3);
		end
		read_bus('h01fe, 'h8084, 'hffff, 3);
		read_bus('h0200, 'h8580, 'hffff, 3);
		read_bus('h05fe, 'h8076, 'hffff, 3);
		read_bus('h0600, 'h7580, 'hffff, 3);
		via_n = 0;
		if (ipl_n !== 3'b101) $fatal(1, "ASC must take level 2 over VIA");
		read_bus('h0805, 0, 'h00ff, 1);
		if (ipl_n !== 3'b101) $fatal(1, "odd lane acknowledged even register");
		read_bus('h0804, 'h0a00, 'hff00, 2);
		if (ipl_n !== 3'b110) $fatal(1, "ASC acknowledgement must reveal VIA");
		read_bus('h0804, 0, 'hff00, 2);
		// The two FIFOs can cross the threshold on adjacent ticks.
		repeat (520 * 1408) @(posedge clk);
		@(negedge clk);
		if (ipl_n !== 3'b101) $fatal(1, "half-empty must retrigger");
		scc_n = 0;
		read_bus('h0804, 'h0500, 'hff00, 2);
		if (ipl_n !== 3'b101) $fatal(1, "SCC stays at level 2");
		scc_n = 1;
		#1;
		if (ipl_n !== 3'b110) $fatal(1, "SCC release must reveal VIA");

		// Synchronize bursts to the sample clock so each 256-byte burst
		// followed by a tick adds exactly 255 bytes to the left FIFO.
		via_n = 1;
		write_bus('h0802, 'h0080, 3);
		sample(0, 0);
		repeat (3) begin
			repeat (128) write_bus('h0000, 'h8080, 3);
			sample(0, 0);
		end
		repeat (129) write_bus('h0000, 'h8080, 3);
		read_bus('h0804, 0, 'hff00, 2); // 1023 bytes
		write_bus('h0000, 'h8000, 2); // 1024 bytes
		if (ipl_n !== 3'b101) $fatal(1, "full FIFO must interrupt");
		read_bus('h0804, 'h0200, 'hff00, 2);
		write_bus('h0802, 'h0080, 1);
		sample(0, 0);
		repeat (2) begin
			repeat (128) write_bus('h0000, 'h8080, 3);
			sample(0, 0);
		end
		write_bus('h0000, 'h8080, 3);
		write_bus('h0000, 'h8000, 2); // 513 bytes
		read_bus('h0804, 0, 'hff00, 2);
		sample(0, 0); // 513 to 512
		if (ipl_n !== 3'b101) $fatal(1, "FIFO reaching 512 bytes must interrupt");
		write_bus('h0000, 'h8000, 2);
		read_bus('h0804, 'h0100, 'hff00, 2); // refilling leaves the flag latched
		write_bus('h0804, 'h0400, 2);
		write_bus('h0802, 'h0080, 1);
		if (ipl_n !== 3'b101) $fatal(1, "FIFO clear erased a pending IRQ");
		read_bus('h0804, 'h0400, 'hff00, 2);
		if (ipl_n !== 3'b111) $fatal(1, "FIFO IRQ did not clear on acknowledgement");
		$display("Portable ASC bus, wavetable, stereo FIFO, IPL and CD mix passed");
		$finish;
	end

	initial begin
		#10_000_000;
		$fatal(1, "ASC simulation timed out");
	end
endmodule
