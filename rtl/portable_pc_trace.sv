// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// A CPU sampler on the MiSTer UART, for finding where a hang spins on the
// real board (OSD Advanced > Serial port > CPU trace; read /dev/ttyS1 on the
// MiSTer at 115200 8N1).
//
// Every 400,000 clocks (12.8 ms at 31.3 MHz, so the samples drift across
// the 16.6 ms VBL frame) it sends one line of hex fields:
//
//   LLLLLL HHHHHH PPPPPP RRRRRR rrrr WWWWWW wwww i nn
//
//   LLLLLL, HHHHHH  the lowest and highest program-space fetch address of
//                   the window
//   PPPPPP          the last program-space fetch as the window closes: a
//                   sample, so the main loop dominates over many lines
//                   while interrupt handlers show up in a few
//   RRRRRR rrrr     the last I/O read ($F00000 and up): address, data
//   WWWWWW wwww     the last I/O write
//   i               the interrupt level on IPL2-0 as the window closes
//   nn              interrupt acknowledges in the window
//
// A window with no fetch at all (the 68000 halted or held) reports
// FFFFFF 000000. A line still being sent when the next window ends makes
// that window's line be skipped.
module portable_pc_trace (
	input clk, reset,
	input cpu_running,
	input as_n, rw,
	input [2:0] fc,
	input [23:0] addr,
	input [15:0] din,             // the read data the 68000 sees
	input [15:0] dout,            // the 68000's write data
	input [2:0] ipl_n,
	output tx
);
	localparam [18:0] WINDOW = 19'd399_999;

	// the bus cycle in progress, captured as it runs and taken at its end
	reg as_d;
	reg [23:0] cyc_addr;
	reg [15:0] cyc_data;
	reg cyc_rw;
	reg [2:0] cyc_fc;
	wire cyc_end = !as_d && as_n;  // AS high again after a low clock
	reg [23:0] pc_lo, pc_hi, pc_last, rd_addr, wr_addr;
	reg [15:0] rd_data, wr_data;
	reg [7:0] iacks;
	reg [18:0] window;

	function [7:0] hex(input [3:0] n);
		hex = n < 10 ? 8'h30 + {4'b0, n} : 8'h37 + {4'b0, n};
	endfunction

	function [47:0] hex6(input [23:0] v);
		hex6 = {hex(v[23:20]), hex(v[19:16]), hex(v[15:12]),
		        hex(v[11:8]), hex(v[7:4]), hex(v[3:0])};
	endfunction

	function [31:0] hex4(input [15:0] v);
		hex4 = {hex(v[15:12]), hex(v[11:8]), hex(v[7:4]), hex(v[3:0])};
	endfunction

	localparam CHARS = 50;
	wire [CHARS*8-1:0] line = {hex6(pc_lo), " ", hex6(pc_hi), " ",
		hex6(pc_last), " ", hex6(rd_addr), " ", hex4(rd_data), " ",
		hex6(wr_addr), " ", hex4(wr_data), " ", hex({1'b0, ~ipl_n}), " ",
		hex(iacks[7:4]), hex(iacks[3:0]), 8'h0a};

	reg [CHARS*8-1:0] serial_data;
	reg [5:0] chars_left;
	reg serial_write;
	wire serial_busy;

	always @(posedge clk) begin
		if (reset) begin
			as_d <= 1;
			pc_lo <= 24'hFFFFFF;
			pc_hi <= 0;
			pc_last <= 0;
			rd_addr <= 0;
			rd_data <= 0;
			wr_addr <= 0;
			wr_data <= 0;
			iacks <= 0;
			window <= 0;
			chars_left <= 0;
			serial_write <= 0;
		end else begin
			as_d <= as_n;
			serial_write <= 0;
			if (!as_n) begin
				cyc_addr <= addr;
				cyc_rw <= rw;
				cyc_fc <= fc;
				cyc_data <= rw ? din : dout;
			end
			if (cyc_end && cpu_running) begin
				if (cyc_fc[1:0] == 2'b10) begin
					pc_last <= cyc_addr;
					if (cyc_addr < pc_lo) pc_lo <= cyc_addr;
					if (cyc_addr > pc_hi) pc_hi <= cyc_addr;
				end else if (cyc_fc == 3'b111) begin
					if (iacks != 8'hFF) iacks <= iacks + 1'b1;
				end else if (cyc_addr[23:20] == 4'hF) begin
					if (cyc_rw) begin
						rd_addr <= cyc_addr;
						rd_data <= cyc_data;
					end else begin
						wr_addr <= cyc_addr;
						wr_data <= cyc_data;
					end
				end
			end
			if (window == WINDOW) begin
				window <= 0;
				if (chars_left == 0 && !serial_write) begin
					serial_data <= line;
					chars_left <= CHARS[5:0];
				end
				pc_lo <= 24'hFFFFFF;
				pc_hi <= 0;
				iacks <= 0;
			end else
				window <= window + 1'b1;
			if (!serial_write && !serial_busy && chars_left != 0) begin
				serial_write <= 1;
				chars_left <= chars_left - 1'b1;
			end
			if (serial_write)
				serial_data <= {serial_data[CHARS*8-9:0], 8'h00};
		end
	end

	// Match the MiSTer HPS UART at 115200 baud, 8N1.
	localparam [30:0] UART_SETUP = 31'h40000110;
	txuart #(.INITIAL_SETUP(UART_SETUP)) serial (
		.i_clk(clk), .i_reset(reset), .i_setup(UART_SETUP), .i_break(1'b0),
		.i_wr(serial_write), .i_data(serial_data[CHARS*8-1:CHARS*8-8]),
		.i_cts_n(1'b0), .o_uart_tx(tx), .o_busy(serial_busy)
	);
endmodule
