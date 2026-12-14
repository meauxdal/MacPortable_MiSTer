// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// The LCD interface uses its own 32 KiB of RAM. The FPGA raster uses one
// pixel per 31.3344 MHz system clock: 1220 x 427 totals give 60.1497 Hz.
module portableVideo(
	input clk,
	input selectVRAM,
	input [14:1] cpuAddr,
	input [15:0] cpuDataIn,
	input _cpuRW, _cpuUDS, _cpuLDS,
	output reg [15:0] cpuDataOut,
	input dispBlank,
	output reg hsync = 1'b1,
	output reg vsync = 1'b1,
	output reg _vblank = 1'b0,
	output reg de = 1'b0,
	output pixelOut
);
	localparam [10:0] H_ACTIVE = 640, H_TOTAL = 1220;
	localparam [8:0] V_ACTIVE = 400, V_TOTAL = 427;
	localparam [10:0] HSYNC_START = 720, HSYNC_END = 816;
	localparam [8:0] VSYNC_START = 412, VSYNC_END = 416;

	// A1-A14 index words. UDS writes the even (high) byte; LDS writes
	// the odd (low) byte. AS is already included in selectVRAM. Read on
	// the first selected clock, ahead of the CPU's data sampling edge.
	// A scan fetch coinciding with a CPU write to the same word may tear.
	(* ramstyle = "M10K, no_rw_check" *) reg [7:0] vram_hi [0:16383];
	(* ramstyle = "M10K, no_rw_check" *) reg [7:0] vram_lo [0:16383];
	always @(posedge clk) begin
		if (selectVRAM) begin
			if (_cpuRW)
				cpuDataOut <= {vram_hi[cpuAddr], vram_lo[cpuAddr]};
			else begin
				if (!_cpuUDS) vram_hi[cpuAddr] <= cpuDataIn[15:8];
				if (!_cpuLDS) vram_lo[cpuAddr] <= cpuDataIn[7:0];
			end
		end
	end

	reg [10:0] x = H_TOTAL - 3;
	reg [8:0] y = V_TOTAL - 1;
	wire endLine = x == H_TOTAL - 1;
	wire [10:0] nextX = endLine ? 11'd0 : x + 1'b1;
	wire [8:0] nextY = endLine ? (y == V_TOTAL - 1 ? 9'd0 : y + 1'b1) : y;

	always @(posedge clk) begin
		x <= nextX;
		y <= nextY;
		hsync <= !(nextX >= HSYNC_START && nextX < HSYNC_END);
		vsync <= !(nextY >= VSYNC_START && nextY < VSYNC_END);
		_vblank <= nextY < V_ACTIVE;
		de <= nextX < H_ACTIVE && nextY < V_ACTIVE;
	end

	// Fetch into a registered RAM output two clocks before the word's first
	// pixel. Word 0 of each row is fetched at the end of the previous line.
	// The 40 words per visible row are contiguous across row boundaries.
	wire nextLineActive = y < V_ACTIVE - 1 || y == V_TOTAL - 1;
	wire fetchWord = (nextLineActive && x == H_TOTAL - 2) ||
	                 (de && x < H_ACTIVE - 2 && x[3:0] == 4'd14);
	wire loadWord = (nextLineActive && endLine) ||
	                (de && x < H_ACTIVE - 1 && x[3:0] == 4'd15);
	reg [13:0] scanAddr = 0;
	reg [15:0] scanWord;
	reg [15:0] pixels = 16'hFFFF;
	always @(posedge clk) begin
		if (fetchWord) scanWord <= {vram_hi[scanAddr], vram_lo[scanAddr]};
		if (endLine && y == V_ACTIVE - 1)
			scanAddr <= 0;
		else if (loadWord)
			scanAddr <= scanAddr + 1'b1;

		if (loadWord) pixels <= scanWord;
		else pixels <= {pixels[14:0], 1'b1};
	end

	// VRAM stores black as 1, MSB first. PMU blanking leaves sync and DE running.
	assign pixelOut = de && !dispBlank && !pixels[15];
endmodule
