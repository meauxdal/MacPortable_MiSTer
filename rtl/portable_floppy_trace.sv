// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`ifdef PORTABLE_FLOPPY_TRACE
// One disk event, the ensuing eject strobe, and the first disk-present poll
// after that strobe. Each snapshot is buffered while UART sends earlier ones.
module portable_floppy_trace (
	input clk, reset, cpu_running,
	input bus_ack, cpu_read,
	input [2:0] cpu_fc,
	input [23:0] cpu_addr,
	input [15:0] cpu_data,
	input swim_read, cstin_read,
	input [15:0] drive,
	input trap,
	input [31:0] d0,
	input [6:0] mount,
	input [31:0] image_size,
	output tx
);
	reg [6:0] mounts_seen;
	reg disk_seen;
	reg [31:0] floppy_size;
	reg [23:0] trap_fetch;
	reg [31:0] last_swim, last_cstin;
	reg swim_read_d, lstrb_d;
	wire new_swim_read = cpu_running && swim_read && !swim_read_d;
	wire new_cstin_read = new_swim_read && cstin_read;
	wire [31:0] swim_sample = {3'b0, cpu_addr[12:9], 1'b1, cpu_data[7:0], drive};
	// Observe the strobe even if the internal mechanism ignores it.
	wire eject_strobe = drive[12] && !lstrb_d && !drive[13] && drive[11:9] == 3'b111;

	reg [175:0] snapshots [0:2];
	reg [1:0] captured, sent;
	wire capture = cpu_running && ((captured == 0 && trap) ||
		(captured == 1 && eject_strobe) || (captured == 2 && new_cstin_read));
	wire [175:0] snapshot = {d0, trap_fetch,
		new_swim_read ? swim_sample : last_swim,
		new_cstin_read ? swim_sample : last_cstin,
		drive, disk_seen | drive[4], mounts_seen | mount,
		mount[6] ? image_size : floppy_size};

	always @(posedge clk) begin
		if (reset) begin
			mounts_seen <= 0;
			disk_seen <= 0;
			floppy_size <= 0;
			trap_fetch <= 0;
			last_swim <= 0;
			last_cstin <= 0;
			swim_read_d <= 0;
			lstrb_d <= 0;
			captured <= 0;
		end else begin
			swim_read_d <= swim_read;
			lstrb_d <= drive[12];
			mounts_seen <= mounts_seen | mount;
			disk_seen <= disk_seen | drive[4];
			// HPS slot 6 is the internal floppy.
			if (mount[6]) floppy_size <= image_size;
			if (cpu_running && bus_ack && cpu_read && cpu_fc[1:0] == 2'b10 && cpu_data == 16'hA02F)
				trap_fetch <= cpu_addr;
			if (new_swim_read) last_swim <= swim_sample;
			if (new_cstin_read) last_cstin <= swim_sample;
			if (capture) begin
				snapshots[captured] <= snapshot;
				captured <= captured + 1'b1;
			end
		end
	end

	reg [175:0] serial_data;
	reg [5:0] chars_left;
	reg [7:0] serial_byte;
	reg serial_write;
	wire serial_busy;
	wire [3:0] digit = serial_data[175:172];

	always @(posedge clk) begin
		if (reset) begin
			sent <= 0;
			chars_left <= 0;
			serial_write <= 0;
		end else begin
			serial_write <= 0;
			if (!serial_write && !serial_busy) begin
				if (chars_left != 0) begin
					serial_byte <= chars_left == 1 ? 8'h0a :
						(digit < 10 ? 8'h30 + {4'b0, digit} : 8'h37 + {4'b0, digit});
					serial_data <= {serial_data[171:0], 4'b0};
					chars_left <= chars_left - 1'b1;
					serial_write <= 1;
				end else if (sent < captured) begin
					case (sent)
						0: serial_byte <= "D";
						1: serial_byte <= "E";
						2: serial_byte <= "P";
						default: serial_byte <= "?";
					endcase
					serial_data <= snapshots[sent];
					chars_left <= 45;
					sent <= sent + 1'b1;
					serial_write <= 1;
				end
			end
		end
	end

	// Match the MiSTer HPS UART at 115200 baud, 8N1.
	localparam [30:0] UART_SETUP = 31'h40000110;
	txuart #(.INITIAL_SETUP(UART_SETUP)) serial (
		.i_clk(clk), .i_reset(reset), .i_setup(UART_SETUP), .i_break(1'b0),
		.i_wr(serial_write), .i_data(serial_byte), .i_cts_n(1'b0),
		.o_uart_tx(tx), .o_busy(serial_busy)
	);
endmodule
`endif
