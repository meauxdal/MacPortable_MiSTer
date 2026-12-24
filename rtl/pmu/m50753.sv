// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

//
// m50753.sv -- Mitsubishi M50753 microcontroller: the Portable's Power
// Manager (PMU). A 740 CPU (m740.sv) with 192 bytes of RAM, 6K of mask ROM
// at $E800-$FFFF, five ports, three timers, an 8-channel A/D converter and
// a PWM output. Register behaviour follows MAME's m5074x.cpp (BSD-3-Clause,
// R. Belmont and Olivier Galibert), which is what the Portable driver runs.
//
// The part runs from a 3.93216 MHz crystal; a CPU cycle is four crystal
// clocks (983.04 kHz). With clk at 31.3344 MHz that is exactly 8/255 of
// clk, which the phase accumulator below produces.
//
// Not modelled (MAME doesn't either): serial I/O, the PWM waveform, and
// timer X modes other than free-running countdown.
//
// Register map (zero page):
//   $00-$BF RAM
//   $E0/$E1 P0 data/direction   $E2/$E3 P1   $E4/$E5 P2   $E8/$E9 P3
//   $EA/$EB P4 (4 bits)         $EE IN port (read only)
//   $EF A/D result (read clears the A/D request)
//   $F2 A/D start (write)
//   $F3 A/D control: bits 2-0 channel, bit 3 gives the shared request bit
//       to the A/D converter instead of timer 1
//   $F5 PWM enable (bit 0)
//   $F9 timer 1/2 prescaler     $FA timer 1     $FB timer 2
//   $FC timer X prescaler       $FD timer X
//   $FE interrupt control: 80 INT1 req, 40 INT1 enable, 20 timer 1/A-D
//       req, 10 enable, 08 timer 2 req, 04 enable, 02 INT2 req, 01 enable
//   $FF timer control: 80 timer X req, 40 enable, 20 halt, 0C mode
//

module m50753 #(parameter DUAL_ROM = 0)
(
	input  wire        clk,          // 31.3344 MHz
	input  wire        reset,        // synchronous, active high

	// mask ROM load: byte address 0-$17FF = $E800-$FFFF
	input  wire        rom_wr,
	input  wire [12:0] rom_addr,
	input  wire [7:0]  rom_data,
	input  wire        rom_bank,
	input  wire        rom_write_bank,

	// second RAM port for the outside world (clock seed, PRAM image):
	// ext_q is ram[ext_addr] one clock after the address is presented.
	// Writes to $C0 and up are ignored.
	input  wire        ext_we,
	input  wire [7:0]  ext_addr,
	input  wire [7:0]  ext_din,
	output reg  [7:0]  ext_q,

	// the CPU's own RAM writes, for observers: a one-clock pulse
	output wire        cpu_ram_wr,
	output wire [7:0]  cpu_ram_addr,
	output wire [7:0]  cpu_ram_data,
	output wire        cpu_rom_rd,
	output wire [15:0] cpu_addr,

	// ports: pin value read = (pin_in & ~dir) | (latch & dir)
	input  wire [7:0]  p0_in, p1_in, p2_in, p3_in,
	input  wire [3:0]  p4_in,
	output reg  [7:0]  p0_out, p1_out, p2_out, p3_out,
	output reg  [3:0]  p4_out,
	output reg  [7:0]  p0_dir, p1_dir, p2_dir, p3_dir,
	output reg  [3:0]  p4_dir,
	input  wire [7:0]  in_port,      // $EE

	// A/D: the selected channel's value
	output wire [2:0]  ad_channel,
	input  wire [7:0]  ad_value,

	// external interrupts, request latched on the rising edge
	input  wire        int1,
	input  wire        int2,

	input  wire        clk_stop,     // 1 = oscillator stopped

	output wire        cycle_ce      // CPU cycle strobe, for observers
);

	// -------------------------------------------------------------------
	// clock: 8/255 of clk. clk_stop freezes the part (CPU, timers, A/D) as
	// a stopped crystal would; external interrupt edges are still latched.

	reg  [7:0] phase = 8'd0;
	reg        ce = 1'b0;
	always @(posedge clk) begin
		if (phase >= 8'd247) begin
			phase <= phase + 8'd8 - 8'd255;
			ce    <= !clk_stop;
		end else begin
			phase <= phase + 8'd8;
			ce    <= 1'b0;
		end
	end
	assign cycle_ce = ce;

	// -------------------------------------------------------------------
	// CPU

	wire [15:0] addr;
	wire [7:0]  dout;
	wire        re, we;
	reg  [7:0]  din;
	wire        irq;
	reg  [15:0] irq_vector;

	m740 cpu
	(
		.clk        ( clk        ),
		.ce         ( ce         ),
		.reset      ( reset      ),
		.irq        ( irq        ),
		.irq_vector ( irq_vector ),
		.addr       ( addr       ),
		.dout       ( dout       ),
		.re         ( re         ),
		.we         ( we         ),
		.din        ( din        ),
		.waiting    (            )
	);

	// -------------------------------------------------------------------
	// memories

	reg  [7:0] rom [0:6143];
	// The CPU consumes RAM data on a later CE, after its write has settled.
	// The host likewise reads PRAM separately from its image writes.
	(* ramstyle = "M10K, no_rw_check" *) reg [7:0] ram [0:191];
	reg  [7:0] rom_q, ram_q;

	// Seed the firmware countdown once at power-up. A zero count wraps
	// to $FF and delays the first battery and charger update. PowerBook
	// v2/v3 use $25 and reload $5B at startup (as in MAME macpwrbk030).
	// Portable v1 uses $24 and refreshes on the first tick.
	integer i;
	initial begin
		for (i = 0; i < 192; i = i + 1) ram[i] = 8'd0;
		if (DUAL_ROM) ram[8'h25] = 8'h5b;
		else ram[8'h24] = 8'd1;
	end

	wire [12:0] rom_index = addr[12:0] - 13'h0800;   // $E800 -> 0
	wire        sel_rom   = addr >= 16'hE800;
	wire        sel_ram   = addr[15:8] == 8'h00 && addr[7:0] < 8'hC0;
	wire        sel_sfr   = addr[15:8] == 8'h00 && addr[7:5] == 3'b111;

	always @(posedge clk) begin
		if (rom_wr && (!DUAL_ROM || !rom_write_bank))
			rom[rom_addr] <= rom_data;
		rom_q <= rom[rom_index];
	end
	wire [7:0] selected_rom_q;
	generate if (DUAL_ROM) begin : second_rom
		reg [7:0] rom_hi [0:6143];
		reg [7:0] rom_hi_q;
		always @(posedge clk) begin
			if (rom_wr && rom_write_bank) rom_hi[rom_addr] <= rom_data;
			rom_hi_q <= rom_hi[rom_index];
		end
		assign selected_rom_q = rom_bank ? rom_hi_q : rom_q;
	end else begin : single_rom
		assign selected_rom_q = rom_q;
	end endgenerate

	// True dual-port: port A is the CPU's (one address for its reads and
	// writes), port B the outside world's. Both may write in the same
	// clock; only the same address at once is undefined, and the users
	// keep apart (the CPU leaves PRAM alone while the 68000, which asks
	// for PRAM changes, is held in reset for an image load).
	assign cpu_ram_wr   = we && sel_ram;
	assign cpu_ram_addr = addr[7:0];
	assign cpu_ram_data = dout;
	assign cpu_rom_rd   = re && sel_rom;
	assign cpu_addr     = addr;
	always @(posedge clk) begin
		if (cpu_ram_wr)
			ram[addr[7:0]] <= dout;
		ram_q <= ram[addr[7:0]];
	end
	always @(posedge clk) begin
		if (ext_we && ext_addr < 8'hC0)
			ram[ext_addr] <= ext_din;
		ext_q <= ram[ext_addr];
	end

	// -------------------------------------------------------------------
	// registers

	reg  [7:0] intctrl, tmrctrl;
	reg  [7:0] tmr12pre, tmrxpre;
	reg  [7:0] tmr1, tmr2, tmrx, tmr1latch, tmr2latch, tmrxlatch;
	reg  [3:0] ad_control;
	reg        pwm_enable;
	reg  [6:0] ad_busy;          // CPU cycles left in a conversion
	// An $FF prescaler divides by 257, so its reload is 256.
	reg  [8:0] pre12_cnt, prex_cnt;
	reg  [1:0] div4;
	reg        int1_d, int2_d;

	assign ad_channel = ad_control[2:0];

	wire [7:0] p0_pin = (p0_in & ~p0_dir) | (p0_out & p0_dir);
	wire [7:0] p1_pin = (p1_in & ~p1_dir) | (p1_out & p1_dir);
	wire [7:0] p2_pin = (p2_in & ~p2_dir) | (p2_out & p2_dir);
	wire [7:0] p3_pin = (p3_in & ~p3_dir) | (p3_out & p3_dir);
	wire [3:0] p4_pin = (p4_in & ~p4_dir) | (p4_out & p4_dir);

	reg  [7:0] sfr_q;
	reg  [1:0] rsel;             // 0 ROM, 1 RAM, 2 SFR, 3 open bus

	// interrupt sources in priority order (MAME recalc_irqs)
	wire req_int1 = intctrl[7] & intctrl[6];
	wire req_tmrx = tmrctrl[7] & tmrctrl[6];
	wire req_tmr1 = intctrl[5] & intctrl[4];
	wire req_tmr2 = intctrl[3] & intctrl[2];
	wire req_int2 = intctrl[1] & intctrl[0];

	assign irq = req_int1 | req_tmrx | req_tmr1 | req_tmr2 | req_int2;

	always @(*) begin
		if      (req_int1) irq_vector = 16'hFFFC;
		else if (req_tmrx) irq_vector = 16'hFFFA;
		else if (req_tmr1) irq_vector = 16'hFFF8;
		else if (req_tmr2) irq_vector = 16'hFFF6;
		else if (req_int2) irq_vector = 16'hFFF4;
		else               irq_vector = 16'hFFFC;
	end

	// timer prescalers run from the crystal / 16, i.e. CPU cycles / 4,
	// dividing by prescaler + 2 (MAME recalc_timer)
	wire tick16  = ce && div4 == 2'd3;
	wire tick12  = tick16 && pre12_cnt == 9'd0;
	wire tickx   = tick16 && prex_cnt == 9'd0;
	wire tmrx_run = !tmrctrl[5] && tmrctrl[3:2] == 2'b00;

	always @(posedge clk) begin
		if (reset) begin
			p0_out <= 0; p1_out <= 0; p2_out <= 0; p3_out <= 0; p4_out <= 0;
			p0_dir <= 0; p1_dir <= 0; p2_dir <= 0; p3_dir <= 0; p4_dir <= 0;
			intctrl    <= 0;
			tmrctrl    <= 0;
			tmr12pre   <= 0;
			tmrxpre    <= 0;
			tmr1 <= 0; tmr2 <= 0; tmrx <= 0;
			tmr1latch <= 0; tmr2latch <= 0; tmrxlatch <= 0;
			ad_control <= 0;
			pwm_enable <= 0;
			ad_busy    <= 0;
			pre12_cnt  <= 0;
			prex_cnt   <= 0;
			div4       <= 0;
			int1_d     <= 0;
			int2_d     <= 0;
		end else begin
			// external interrupt edges
			int1_d <= int1;
			int2_d <= int2;
			if (int1 && !int1_d) intctrl[7] <= 1'b1;
			if (int2 && !int2_d) intctrl[1] <= 1'b1;

			// prescalers
			if (ce) div4 <= div4 + 2'd1;
			if (tick16) begin
				pre12_cnt <= (pre12_cnt == 9'd0) ? {1'b0, tmr12pre} + 9'd1 : pre12_cnt - 9'd1;
				prex_cnt  <= (prex_cnt  == 9'd0) ? {1'b0, tmrxpre}  + 9'd1 : prex_cnt  - 9'd1;
			end

			// timers 1 and 2 fire when they count past 1 (MAME: <= 0
			// after the decrement) and reload from the latch
			if (tick12) begin
				if (tmr1 <= 8'd1) begin
					tmr1 <= tmr1latch;
					if (!ad_control[3]) intctrl[5] <= 1'b1;
				end else
					tmr1 <= tmr1 - 8'd1;
				if (tmr2 <= 8'd1) begin
					tmr2 <= tmr2latch;
					intctrl[3] <= 1'b1;
				end else
					tmr2 <= tmr2 - 8'd1;
			end

			// timer X fires when it reaches 0
			if (tickx && tmrx_run) begin
				if (tmrx == 8'd1) begin
					tmrx <= tmrxlatch;
					tmrctrl[7] <= 1'b1;
				end else
					tmrx <= tmrx - 8'd1;
			end

			// A/D conversion: 72 us, about 71 CPU cycles. Its request shares
			// the timer 1 bit, and control bit 3 selects the converter as
			// the source: every PMU firmware sets bit 3 before it starts a
			// conversion and polls the request, on channels 0, 1, 5 and 7
			// alike. MAME tests bit 2, a channel bit, so on channels 0-3
			// the firmware waited for timer 1, up to 1.6 ms with the
			// backlight dim. That nearly outlasts the 140 ROM's wait for
			// the battery status, and the ROM ignores the error.
			if (ce && ad_busy != 7'd0) begin
				ad_busy <= ad_busy - 7'd1;
				if (ad_busy == 7'd1 && ad_control[3])
					intctrl[5] <= 1'b1;
			end

			// CPU reads with side effects
			if (re && addr == 16'h00EF)
				intctrl[5] <= 1'b0;

			// CPU writes
			if (we && sel_sfr) case (addr[7:0])
				8'hE0: p0_out <= dout;
				8'hE1: p0_dir <= dout;
				8'hE2: p1_out <= dout;
				8'hE3: p1_dir <= dout;
				8'hE4: p2_out <= dout;
				8'hE5: p2_dir <= dout;
				8'hE8: p3_out <= dout;
				8'hE9: p3_dir <= dout;
				8'hEA: p4_out <= dout[3:0];
				8'hEB: p4_dir <= dout[3:0];
				8'hF2: ad_busy <= 7'd71;
				8'hF3: ad_control <= dout[3:0];
				8'hF5: pwm_enable <= dout[0];
				8'hF9: tmr12pre <= dout;
				8'hFA: begin tmr1 <= dout; tmr1latch <= dout; end
				8'hFB: begin tmr2 <= dout; tmr2latch <= dout; end
				8'hFC: tmrxpre <= dout;
				8'hFD: begin tmrx <= dout; tmrxlatch <= dout; end
				// request bits INT1 and INT2 can only be cleared
				8'hFE: intctrl <= dout & (intctrl | 8'h7D);
				8'hFF: tmrctrl <= dout & (tmrctrl | 8'h7F);
				default: ;
			endcase
		end
	end

	// read data, one clk after re
	always @(posedge clk) begin
		rsel <= sel_rom ? 2'd0 : sel_ram ? 2'd1 : sel_sfr ? 2'd2 : 2'd3;
		case (addr[7:0])
			8'hE0: sfr_q <= p0_pin;
			8'hE1: sfr_q <= p0_dir;
			8'hE2: sfr_q <= p1_pin;
			8'hE3: sfr_q <= p1_dir;
			8'hE4: sfr_q <= p2_pin;
			8'hE5: sfr_q <= p2_dir;
			8'hE8: sfr_q <= p3_pin;
			8'hE9: sfr_q <= p3_dir;
			8'hEA: sfr_q <= {4'h0, p4_pin};
			8'hEB: sfr_q <= {4'h0, p4_dir};
			8'hEE: sfr_q <= in_port;
			8'hEF: sfr_q <= ad_value;
			8'hF3: sfr_q <= {4'h0, ad_control};
			8'hF5: sfr_q <= {7'd0, pwm_enable};
			8'hF9: sfr_q <= tmr12pre;
			8'hFA: sfr_q <= tmr1;
			8'hFB: sfr_q <= tmr2;
			8'hFC: sfr_q <= tmrxpre;
			8'hFD: sfr_q <= tmrx;
			8'hFE: sfr_q <= intctrl;
			8'hFF: sfr_q <= tmrctrl;
			default: sfr_q <= 8'hFF;
		endcase
	end

	always @(*) begin
		case (rsel)
			2'd0: din = selected_rom_q;
			2'd1: din = ram_q;
			2'd2: din = sfr_q;
			default: din = 8'hFF;
		endcase
	end

endmodule
