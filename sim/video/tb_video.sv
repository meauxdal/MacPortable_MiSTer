`timescale 1ns/1ps

module tb_video;
	reg clk = 0;
	always #15.957 clk = ~clk;

	localparam [23:0] VRAM_BASE = 24'hFA8000;
	reg [23:0] addr = 0;
	reg [15:0] data_in = 0;
	reg as_n = 1, rw = 1, uds_n = 1, lds_n = 1;
	reg blank = 1;
	wire select_vram, ram_we_n;
	wire [15:0] data_out;
	wire hs, vs, active_v, de, white;

	addrController_top bus_model (
		.clk(clk), .turbo(1'b1), .ramMB(4'd4), .memoryOverlayOn(1'b0),
		.clk8(), .clk8_en_p(), .clk8_en_n(), .clk16_en_p(), .clk16_en_n(),
		.cpuAddr(addr), ._cpuAS(as_n), ._cpuRW(rw), ._cpuUDS(uds_n), ._cpuLDS(lds_n),
		.memoryAddr(), ._memoryUDS(), ._memoryLDS(), ._romOE(), ._ramOE(), ._ramWE(ram_we_n),
		.dioBusControl(), .cpuBusControl(), .memoryLatch(),
		.selectSCSI(), .selectSCC(), .selectIWM(), .selectVIA(), .selectRAM(), .selectROM(),
		.selectOverlayOff(), .selectVRAM(select_vram), .selectASC(), .selectPDSID(), .selectNone(),
		._audio_vblank(), .snd_alt(1'b0), .loadSound(), .snd_advance(),
		.dskReadAddrInt(22'd0), .dskReadAckInt(), .dskReadAddrExt(22'd0), .dskReadAckExt(),
		.dskLoadAddrInt(22'd0), .dskLoadAddrExt(22'd0),
		.dskLoadReqInt(1'b0), .dskLoadReqExt(1'b0), .dskLoadAckInt(), .dskLoadAckExt(),
		.dskLoadWrEn(), .dskLoadSelExt(),
		.dskFetchAddrInt(22'd0), .dskFetchAddrExt(22'd0),
		.dskFetchReqInt(1'b0), .dskFetchReqExt(1'b0), .dskFetchAckInt(), .dskFetchAckExt(),
		.dskLoadRdEn()
	);
	portableVideo dut (
		.clk(clk), .selectVRAM(select_vram), .cpuAddr(addr[14:1]),
		.cpuDataIn(data_in), ._cpuRW(rw), ._cpuUDS(uds_n), ._cpuLDS(lds_n),
		.cpuDataOut(data_out), .dispBlank(blank), .hsync(hs), .vsync(vs),
		._vblank(active_v), .de(de), .pixelOut(white)
	);

	function automatic [15:0] pattern(input integer index);
		pattern = 16'h91A7 ^ (index * 16'h7C15);
	endfunction

	task automatic write_bus(input [23:0] a, input [15:0] data,
	                         input [1:0] lanes, input bit assert_as);
		@(negedge clk);
		addr = a;
		data_in = data;
		rw = 0;
		as_n = !assert_as;
		{uds_n, lds_n} = ~lanes;
		@(posedge clk);
		if (ram_we_n !== 1'b1) $fatal(1, "VRAM transaction wrote SDRAM at %h", a);
		#1;
		as_n = 1;
		{uds_n, lds_n} = 2'b11;
	endtask

	task automatic check_read(input [23:0] a, input [15:0] expected);
		@(negedge clk);
		addr = a;
		rw = 1;
		as_n = 0;
		// The first selected system clock delivers data before the CPU sample.
		@(posedge clk);
		#1;
		if (!select_vram || data_out !== expected)
			$fatal(1, "Read at %h returned %h, expected %h", a, data_out, expected);
		as_n = 1;
	endtask

	reg test_passed = 0;
	initial begin
		write_bus(VRAM_BASE, 16'h1234, 2'b11, 1);
		write_bus(VRAM_BASE, 16'hABCD, 2'b10, 1);
		check_read(VRAM_BASE, 16'hAB34);
		write_bus(VRAM_BASE + 1, 16'h5678, 2'b01, 1);
		check_read(VRAM_BASE + 1, 16'hAB78);
		write_bus(VRAM_BASE, 16'h0000, 2'b00, 1);
		write_bus(VRAM_BASE, 16'h0000, 2'b11, 0);
		write_bus(24'hFA0000, 16'h0000, 2'b11, 1);
		write_bus(24'hFB8000, 16'h0000, 2'b11, 1);
		check_read(VRAM_BASE, 16'hAB78);
		write_bus(24'hFAFFFE, 16'hC0DE, 2'b11, 1);
		write_bus(24'hFAFFFF, 16'h0023, 2'b01, 1);
		check_read(24'hFAFFFE, 16'hC023);
		check_read(VRAM_BASE, 16'hAB78);

		for (integer i = 0; i < 16000; i++)
			write_bus(VRAM_BASE + 24'(i * 2), pattern(i), 2'b11, 1);
		@(negedge active_v);
		blank = 0;
		@(posedge active_v);

		fork
			begin
				repeat (25) @(negedge clk);
				check_read(24'hFAFFFE, 16'hC023);
				check_read(VRAM_BASE + 24'd80, pattern(40));
			end
			begin
				reg [15:0] word_data;
				reg expected_de, expected_white;
				for (integer y = 0; y < 427; y++) begin
					for (integer x = 0; x < 1220; x++) begin
						@(negedge clk);
						blank = y == 17 && x >= 32 && x < 125;
						#1;
						expected_de = y < 400 && x < 640;
						word_data = pattern(y * 40 + x / 16);
						expected_white = expected_de && !blank && !word_data[15 - x % 16];
						if (de !== expected_de || active_v !== (y < 400) ||
						    hs !== !(x >= 720 && x < 816) || vs !== !(y >= 412 && y < 416))
							$fatal(1, "Raster timing mismatch at (%0d,%0d)", x, y);
						if (white !== expected_white)
							$fatal(1, "Pixel mismatch at (%0d,%0d): %b expected %b", x, y, white, expected_white);
					end
				end
			end
		join
		@(negedge clk);
		if (!de || !active_v || white !== 1'b0) $fatal(1, "Frame restart failed");
		$display("PASS: VRAM decode, byte writes, CPU reads, 640x400 scanout, PMU blanking and frame restart");
		test_passed = 1;
		$finish;
	end

	initial begin
		#35000000;
		$fatal(1, "Video simulation timeout");
	end
endmodule
