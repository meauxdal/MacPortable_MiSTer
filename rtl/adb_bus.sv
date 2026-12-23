// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

//
// adb_bus.sv -- the Portable's ADB devices at the bit level: a keyboard
// (address 2, handler 2, from MiSTer PS/2 key events) and a mouse standing
// in for the trackball (address 3, handler 1, from PS/2 mouse packets).
//
// The Power Manager bit-bangs the bus on P4 (bit 0 out, bit 1 in), so
// unlike the SE's VIA transceiver this side sees the raw line. The bus is
// open collector: dev_n low pulls it down, and the PMU reads the wired-AND
// of host_n and dev_n.
//
// Timing (Apple ADB spec, as MAME's adbhle.cpp decodes it):
//   attention  host low >= 500 us (nominal 800), then sync high ~65 us
//   bit cell   100 us: 1 = 35 low + 65 high, 0 = 65 low + 35 high
//   command    8 bits (address 4, op 2, register 2), then a stop bit
//   SRQ        a device with data that is not addressed holds the stop bit
//              low until 300 us after it began
//   talk       200 us after the line goes high again: start bit (1), 16
//              data bits, stop (70 us low)
//   listen     host sends start, 16 bits, stop after the same turnaround
//   reset      host low >= 3 ms resets every device
// Bit values are read from the low time (< 50 us = 1); cell lengths aren't
// checked, the host is the PMU's own firmware.
//
// Talk register 0 carries one key per reply (high byte, low byte $FF) so
// the order of two-key replies never matters. Register 3 answers with the
// real address: there is one device of each kind, so no collisions.
//
// anykey is "any key physically down", the line MAME's keyboard drives to
// PMU P1 bit 1 to wake the machine; it bypasses the ADB protocol.
//

module adb_bus
(
	input  wire        clk,          // 31.3344 MHz
	input  wire        reset,

	input  wire        host_n,       // PMU P4 bit 0 pin: 0 = host pulls low
	output reg         dev_n = 1'b1, // 0 = a device pulls the line low

	input  wire [10:0] ps2_key,
	input  wire [24:0] ps2_mouse,
	input  wire  [5:0] mouseDivQuarters, // OSD divisor in quarters

	output reg         capslock = 1'b0,
	output wire        anykey
);

`include "adb_keymap.vh"

	// -------------------------------------------------------------------
	// 1 us tick from 31.3344 MHz: add 10000, wrap at 313344

	reg  [18:0] us_acc = 19'd0;
	wire [18:0] us_next = us_acc + 19'd10000;
	wire        us_tick = us_next >= 19'd313344;

	always @(posedge clk)
		us_acc <= us_tick ? us_next - 19'd313344 : us_next;

	// -------------------------------------------------------------------
	// line timing

	wire bus = host_n & dev_n;

	reg        host_d = 1'b1;
	wire       host_rise = host_n & ~host_d;
	wire       host_fall = ~host_n & host_d;
	reg [11:0] low_us  = 12'd0;      // host low, saturating
	reg [9:0]  high_us = 10'd0;      // bus high, saturating

	always @(posedge clk) begin
		host_d <= host_n;

		if (host_n)
			low_us <= 12'd0;
		else if (us_tick && low_us != 12'hFFF)
			low_us <= low_us + 1'd1;

		if (!bus)
			high_us <= 10'd0;
		else if (us_tick && high_us != 10'h3FF)
			high_us <= high_us + 1'd1;
	end

	wire bus_reset = !host_n && us_tick && low_us == 12'd2999;

	// -------------------------------------------------------------------
	// device state

	localparam [3:0] KBD_ADDR = 4'd2, MOUSE_ADDR = 4'd3;

	reg  [3:0] kbd_addr, mouse_addr;
	reg  [7:0] kbd_handler, mouse_handler;
	reg        kbd_srq_en, mouse_srq_en;
	reg  [2:0] kbd_leds;

	// keyboard: an 8-deep queue of ADB key events (bit 7 = released)
	reg  [7:0] kbd_fifo[8];
	reg  [2:0] kbd_rd, kbd_wr;
	wire       kbd_has_data = kbd_rd != kbd_wr;

	// physical key state, for anykey and Talk register 2
	reg [127:0] held = 128'd0;
	assign anykey = |held;

	// mouse: queued deltas drained into 7-bit ADB counts
	reg  [6:0] mouse_x, mouse_y;
	reg        btn_rep;              // button state last reported
	wire       mouse_button = ps2_mouse[0];
	wire       mouse_has_data = mouse_x != 7'd0 || mouse_y != 7'd0 ||
	                            mouse_button != btn_rep;

	// -------------------------------------------------------------------
	// bus protocol

	localparam [2:0] S_IDLE = 3'd0, S_CMD = 3'd1, S_STOP = 3'd2,
	                 S_STOP_LOW = 3'd3, S_LISTEN = 3'd4, S_TALK_WAIT = 3'd5,
	                 S_TX = 3'd6;

	reg  [2:0] state = S_IDLE;
	reg  [7:0] cmd;
	reg  [4:0] bits;
	reg [15:0] rx_data;

	reg        srq = 1'b0;
	reg  [8:0] srq_us;

	// what the decoded command asks for, acted on once the stop bit ends
	reg        do_listen, do_talk;
	reg        tgt_mouse;            // 0 = keyboard, 1 = mouse
	reg  [1:0] tgt_reg;
	reg [15:0] tx_data;

	reg  [4:0] tx_cell;              // 0 start, 1-16 data, 17 stop
	reg  [6:0] tx_us;
	wire       tx_bit = tx_cell == 5'd0 ? 1'b1 :
	                    tx_cell == 5'd17 ? 1'b0 : tx_data[5'd16 - tx_cell];
	wire [6:0] tx_low = tx_cell == 5'd17 ? 7'd70 : tx_bit ? 7'd35 : 7'd65;

	// one-cycle strobes into the device logic
	reg        dev_reset, kbd_flush, mouse_flush;
	reg        kbd_listen3, mouse_listen3, kbd_listen2;
	reg        kbd_talked, mouse_talked;

	wire [3:0] c_addr = cmd[7:4];
	wire [1:0] c_op   = cmd[3:2];
	wire [1:0] c_reg  = cmd[1:0];
	wire       c_kbd   = c_addr == kbd_addr;
	wire       c_mouse = !c_kbd && c_addr == mouse_addr;

	// Talk register 2 of the Extended Keyboard: 0 = key down / LED on
	wire [15:0] kbd_reg2 = {1'b1, ~held[7'h33], ~capslock, 1'b1,
	                        ~(held[7'h36] | held[7'h7D]),
	                        ~(held[7'h38] | held[7'h7B]),
	                        ~(held[7'h3A] | held[7'h7C]),
	                        ~held[7'h37], ~held[7'h47], 1'b1, 3'b111,
	                        kbd_leds};

	always @(posedge clk) begin
		dev_reset     <= 1'b0;
		kbd_flush     <= 1'b0;
		mouse_flush   <= 1'b0;
		kbd_listen3   <= 1'b0;
		mouse_listen3 <= 1'b0;
		kbd_listen2   <= 1'b0;
		kbd_talked    <= 1'b0;
		mouse_talked  <= 1'b0;

		if (srq && us_tick) begin
			srq_us <= srq_us + 1'd1;
			if (srq_us == 9'd299)
				srq <= 1'b0;
		end

		if (reset || bus_reset) begin
			state     <= S_IDLE;
			srq       <= 1'b0;
			dev_reset <= 1'b1;
		end else if (state != S_TX && host_rise && low_us >= 12'd500) begin
			// attention: a command follows the sync
			state <= S_CMD;
			bits  <= 5'd0;
		end else begin
			case (state)
			S_CMD: begin
				if (host_rise) begin
					cmd  <= {cmd[6:0], low_us < 12'd50};
					bits <= bits + 1'd1;
					if (bits == 5'd7)
						state <= S_STOP;
				end else if (high_us > 10'd400)
					state <= S_IDLE;
			end

			S_STOP: begin
				if (host_fall) begin
					// stop bit begins: decode
					state     <= S_STOP_LOW;
					do_listen <= 1'b0;
					do_talk   <= 1'b0;
					tgt_mouse <= c_mouse;
					tgt_reg   <= c_reg;

					if (cmd[3:0] == 4'h0)
						dev_reset <= 1'b1;            // SendReset
					else begin
						if ((kbd_has_data && kbd_srq_en && !c_kbd) ||
						    (mouse_has_data && mouse_srq_en && !c_mouse)) begin
							srq    <= 1'b1;
							srq_us <= 9'd0;
						end

						if (cmd[3:0] == 4'h1) begin   // Flush
							kbd_flush   <= c_kbd;
							mouse_flush <= c_mouse;
						end else if (c_op == 2'b10)   // Listen
							do_listen <= c_kbd || c_mouse;
						else if (c_op == 2'b11) begin // Talk
							if (c_kbd) case (c_reg)
								2'd0: begin
									do_talk <= kbd_has_data;
									tx_data <= {kbd_fifo[kbd_rd], 8'hFF};
								end
								2'd2: begin
									do_talk <= 1'b1;
									tx_data <= kbd_reg2;
								end
								2'd3: begin
									do_talk <= 1'b1;
									tx_data <= {2'b01, kbd_srq_en, 1'b0,
									            kbd_addr, kbd_handler};
								end
								default: ;
							endcase
							if (c_mouse) case (c_reg)
								2'd0: begin
									do_talk <= mouse_has_data;
									tx_data <= {~mouse_button, mouse_y,
									            1'b1, mouse_x};
								end
								2'd3: begin
									do_talk <= 1'b1;
									tx_data <= {2'b01, mouse_srq_en, 1'b0,
									            mouse_addr, mouse_handler};
								end
								default: ;
							endcase
						end
					end
				end else if (high_us > 10'd400)
					state <= S_IDLE;
			end

			S_STOP_LOW: begin
				// wait for the line to rise (host stop bit and any SRQ)
				if (bus) begin
					bits  <= 5'd0;
					state <= do_talk ? S_TALK_WAIT :
					         do_listen ? S_LISTEN : S_IDLE;
				end
			end

			S_LISTEN: begin
				// start bit, then 16 data bits; the stop bit is ignored
				if (host_rise) begin
					rx_data <= {rx_data[14:0], low_us < 12'd50};
					bits    <= bits + 1'd1;
					if (bits == 5'd16) begin
						state <= S_IDLE;
						if (tgt_reg == 2'd3) begin
							kbd_listen3   <= !tgt_mouse;
							mouse_listen3 <= tgt_mouse;
						end else if (tgt_reg == 2'd2)
							kbd_listen2   <= !tgt_mouse;
					end
				end else if (high_us > 10'd400)
					state <= S_IDLE;
			end

			S_TALK_WAIT: begin
				if (!host_n)
					state <= S_IDLE;                  // host gave up
				else if (high_us >= 10'd200) begin
					state   <= S_TX;
					tx_cell <= 5'd0;
					tx_us   <= 7'd0;
				end
			end

			S_TX: begin
				if (us_tick) begin
					tx_us <= tx_us + 1'd1;
					if (tx_cell == 5'd17 && tx_us == 7'd69) begin
						state        <= S_IDLE;
						kbd_talked   <= !tgt_mouse && tgt_reg == 2'd0;
						mouse_talked <= tgt_mouse && tgt_reg == 2'd0;
					end else if (tx_us == 7'd99) begin
						tx_us   <= 7'd0;
						tx_cell <= tx_cell + 1'd1;
					end
				end
			end

			default: ;
			endcase
		end

		dev_n <= ~(srq || (state == S_TX && tx_us < tx_low));
	end

	// -------------------------------------------------------------------
	// keyboard

	reg        kstb = 1'b0;
	wire       key_event = kstb ^ ps2_key[10];
	wire       press = ps2_key[9];
	wire [6:0] key_code = ps2_to_adb(ps2_key[8:0]);
	wire       caps_key = ps2_key[8:0] == 9'h058;

	always @(posedge clk) begin
		kstb <= ps2_key[10];

		if (key_event && key_code != 7'h7F) begin
			held[key_code] <= press;

			// Caps Lock locks: one press goes down, the next comes up
			if (caps_key && press)
				capslock <= ~capslock;
			if (!(caps_key && capslock)) begin
				kbd_fifo[kbd_wr] <= {~press, key_code};
				if (kbd_wr + 1'd1 != kbd_rd)
					kbd_wr <= kbd_wr + 1'd1;
			end
		end

		if (kbd_talked)
			kbd_rd <= kbd_rd + 1'd1;

		if (kbd_listen2)
			kbd_leds <= rx_data[2:0];

		if (kbd_listen3) case (rx_data[7:0])
			8'h00: begin
				kbd_addr   <= rx_data[11:8];
				kbd_srq_en <= rx_data[13];
			end
			8'hFE: kbd_addr <= rx_data[11:8];
			8'h01, 8'h02, 8'h03: kbd_handler <= rx_data[7:0];
			default: ;
		endcase

		if (reset || dev_reset || kbd_flush) begin
			kbd_rd <= 3'd0;
			kbd_wr <= 3'd0;
		end

		if (reset || dev_reset) begin
			kbd_addr    <= KBD_ADDR;
			kbd_handler <= 8'h02;
			kbd_srq_en  <= 1'b1;
			kbd_leds    <= 3'b111;
		end
	end

	// -------------------------------------------------------------------
	// mouse
	//
	// ADB mouse is 100 cpi vs the Plus's 180: one ADB count = 9*div/5 host
	// counts. In units of 1/20 host count, a guest count costs 9*divQuarters.
	// Host deltas queue per axis and drain into mouse_x/y,
	// except while a Talk register 0 is on its way out, or in the clock after,
	// when mouse_talked clears the counts.

	reg mstb = 1'b0;
	wire       mouse_strobe = mstb ^ ps2_mouse[24];
	wire [8:0] ps2_x = {ps2_mouse[4], ps2_mouse[15:8]};
	wire [8:0] ps2_y = {ps2_mouse[5], ps2_mouse[23:16]};

	wire [5:0] divq = (mouseDivQuarters == 0) ? 6'd4 : mouseDivQuarters;
	wire signed [17:0] unit = $signed({12'd0, divq}) * 18'sd9;
	wire signed [17:0] add_x = mouse_strobe ? $signed(ps2_x) * 18'sd20 : 18'sd0;
	wire signed [17:0] add_y = mouse_strobe ? -($signed(ps2_y) * 18'sd20) : 18'sd0;
	reg  signed [17:0] bx, by;

	wire mouse_busy = mouse_talked || tgt_mouse && tgt_reg == 2'd0 &&
	                  (state == S_STOP_LOW || state == S_TALK_WAIT ||
	                   state == S_TX);
	wire x_up = !mouse_busy && bx >=  unit && mouse_x != 7'h3F;
	wire x_dn = !mouse_busy && bx <= -unit && mouse_x != 7'h40;
	wire y_up = !mouse_busy && by >=  unit && mouse_y != 7'h3F;
	wire y_dn = !mouse_busy && by <= -unit && mouse_y != 7'h40;

	// saturate so a Mac that stops polling cannot wrap the backlog
	function signed [17:0] sat(input signed [18:0] v);
		sat = (v > 19'sd65532) ? 18'sd65532 :
		      (v < -19'sd65532) ? -18'sd65532 : v[17:0];
	endfunction

	always @(posedge clk) begin
		mstb <= ps2_mouse[24];

		bx <= sat(bx + add_x - (x_up ? unit : 18'sd0) + (x_dn ? unit : 18'sd0));
		by <= sat(by + add_y - (y_up ? unit : 18'sd0) + (y_dn ? unit : 18'sd0));
		if (x_up) mouse_x <= mouse_x + 1'd1;
		if (x_dn) mouse_x <= mouse_x - 1'd1;
		if (y_up) mouse_y <= mouse_y + 1'd1;
		if (y_dn) mouse_y <= mouse_y - 1'd1;

		if (mouse_talked) begin
			mouse_x <= 7'd0;
			mouse_y <= 7'd0;
			btn_rep <= ~tx_data[15];     // the button state just sent
		end

		if (mouse_listen3) case (rx_data[7:0])
			8'h00: begin
				mouse_addr   <= rx_data[11:8];
				mouse_srq_en <= rx_data[13];
			end
			8'hFE: mouse_addr <= rx_data[11:8];
			8'h01: mouse_handler <= 8'h01;
			default: ;
		endcase

		if (reset || dev_reset || mouse_flush) begin
			mouse_x <= 7'd0;
			mouse_y <= 7'd0;
			bx      <= 18'sd0;
			by      <= 18'sd0;
			btn_rep <= mouse_button;
		end

		if (reset || dev_reset) begin
			mouse_addr    <= MOUSE_ADDR;
			mouse_handler <= 8'h01;
			mouse_srq_en  <= 1'b1;
		end
	end

endmodule
