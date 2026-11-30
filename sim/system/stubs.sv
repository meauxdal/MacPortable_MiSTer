// stubs.sv -- sim-only stand-ins for the parts of the MiSTer framework that
// MacPortable.sv instantiates, so the real emu top runs under Verilator:
//
//   pll     clk_mem = the testbench clock, clk_sys = half of it
//   hps_io  plays the boot ROM downloads Main does at core load, from
//           boot0.hex / boot2.hex (one byte per line) in the run folder
//   sdram   a flat 16M-word array with rtl/sdram.v's 8-state timing
//   tg68k   inert: the harness runs the fx68k (CPU option 68000), and the
//           real TG68K is VHDL
//
// Nothing here is part of the FPGA build.

`timescale 1ps/1ps

module pll (
	input      refclk,
	input      rst,
	output     outclk_0,
	output reg outclk_1 = 1'b0,
	output     locked
);
	assign outclk_0 = refclk;
	always @(posedge refclk) outclk_1 <= ~outclk_1;

	reg [7:0] lock_cnt = 0;
	always @(posedge refclk) if (~&lock_cnt) lock_cnt <= lock_cnt + 1'd1;
	assign locked = &lock_cnt;
endmodule

module hps_io #(
	parameter CONF_STR = "",
	parameter VDNUM = 1,
	parameter WIDE = 0
) (
	input             clk_sys,
	inout      [45:0] HPS_BUS,

	output      [1:0] buttons,
	output reg [31:0] status,
	input      [15:0] status_menumask,

	input      [31:0] sd_lba[VDNUM],
	input [VDNUM-1:0] sd_rd,
	input [VDNUM-1:0] sd_wr,
	output [VDNUM-1:0] sd_ack,

	output     [12:0] sd_buff_addr,
	output     [15:0] sd_buff_dout,
	input      [15:0] sd_buff_din[VDNUM],
	output            sd_buff_wr,

	output [VDNUM-1:0] img_mounted,
	output     [63:0] img_size,
	output            img_readonly,

	output reg        ioctl_download = 0,
	output reg  [7:0] ioctl_index = 0,
	output reg        ioctl_wr = 0,
	output reg [24:0] ioctl_addr = 0,
	output reg [15:0] ioctl_dout = 0,
	input             ioctl_wait,

	output reg [32:0] TIMESTAMP = 0,

	output     [10:0] ps2_key,
	input       [2:0] ps2_kbd_led_use,
	input       [2:0] ps2_kbd_led_status,
	output     [24:0] ps2_mouse
);
	assign buttons      = 0;
	assign sd_ack       = 0;
	assign sd_buff_addr = 0;
	assign sd_buff_dout = 0;
	assign sd_buff_wr   = 0;
	assign img_mounted  = 0;
	assign img_size     = 0;
	assign img_readonly = 0;
	assign ps2_key      = 0;
	assign ps2_mouse    = 0;

	// Mac ROM (slot 0 or 1) and PMU firmware (slot 2), as bytes
	reg [7:0] mac_rom [0:262143];
	reg [7:0] pmu_rom [0:6143];

	integer model;
	initial begin
		// default: Power on Automatic (bit 21); override with +status=<hex>
		if (!$value$plusargs("status=%h", status)) status = 32'h0020_0000;
		model = status[19];
		$readmemh("boot0.hex", mac_rom);
		$readmemh("boot2.hex", pmu_rom);
		// 2026-11-29 12:00 UTC, with the bit 32 "new" toggle set
		TIMESTAMP = {1'b1, 32'd1796040000};
	end

	// The download engine: Main sends boot0, boot1, boot2 in turn at core
	// load. One word per write, the low byte first, ioctl_addr counting
	// bytes; it waits out ioctl_wait as the real hps_io does.
	localparam S_IDLE = 0, S_WR = 1, S_HOLD = 2, S_WAIT = 3, S_NEXT = 4,
	           S_DONE = 5;
	reg  [2:0] st = S_IDLE;
	reg  [1:0] file = 0;          // 0 = Mac ROM, 1 = PMU firmware
	reg [18:0] pos = 0;
	reg [15:0] delay = 16'd2000;
	reg  [2:0] hold = 0;
	wire [18:0] len = file == 0 ? 19'd262144 : 19'd6144;
	wire  [7:0] b0 = file == 0 ? mac_rom[pos] : pmu_rom[pos[12:0]];
	wire  [7:0] b1 = file == 0 ? mac_rom[pos + 1'd1] : pmu_rom[pos[12:0] + 1'd1];

	always @(posedge clk_sys) begin
		ioctl_wr <= 0;
		case (st)
		S_IDLE: if (delay) delay <= delay - 1'd1;
		        else begin
		        	ioctl_download <= 1;
		        	ioctl_index <= file == 0 ? {model[1:0], 6'd0} : 8'h80;
		        	pos <= 0;
		        	st <= S_WR;
		        end
		S_WR:   begin
		        	ioctl_addr <= {6'd0, pos};
		        	if (pos[15:0] == 0)
		        		$display("[%0t ps] hps_io: file %0d at byte %0d", $time, file, pos);
		        	ioctl_dout <= {b1, b0};
		        	ioctl_wr <= 1;
		        	hold <= 3'd4;
		        	st <= S_HOLD;
		        end
		S_HOLD: if (hold) hold <= hold - 1'd1; else st <= S_WAIT;
		S_WAIT: if (!ioctl_wait) st <= S_NEXT;
		S_NEXT: if (pos + 19'd2 < len) begin
		        	pos <= pos + 19'd2;
		        	st <= S_WR;
		        end
		        else begin
		        	ioctl_download <= 0;
		        	$display("[%0t ps] hps_io: %s loaded (%0d bytes)", $time,
		        	         file == 0 ? "Mac ROM" : "PMU firmware", len);
		        	if (file == 0) begin
		        		file <= 1;
		        		delay <= 16'd2000;
		        		st <= S_IDLE;
		        	end
		        	else st <= S_DONE;
		        end
		default: ;
		endcase
	end
endmodule

module sdram (
	output              sd_clk,
	inout      [15:0]   sd_data,
	output     [12:0]   sd_addr,
	output     [1:0]    sd_dqm,
	output     [1:0]    sd_ba,
	output              sd_cs,
	output              sd_we,
	output              sd_ras,
	output              sd_cas,

	input               init,
	input               clk_64,
	input               clk_8,

	input      [15:0]   din,
	output reg [15:0]   dout,
	input      [23:0]   addr,
	input      [1:0]    ds,
	input               oe,
	input               we
);
	assign sd_clk = clk_64;
	assign sd_data = 16'hZZZZ;
	assign {sd_addr, sd_dqm, sd_ba} = 0;
	assign {sd_cs, sd_we, sd_ras, sd_cas} = 4'hF;

	reg [15:0] mem [0:(1<<24)-1];

	// rtl/sdram.v: t counts 0..7 per clk_8 cycle, restarting after its
	// rising edge; the command is latched at 0, issued at 2 (CAS) and read
	// data lands in dout at 5.
	reg [2:0] t = 0;
	always @(posedge clk_64)
		if ((t == 3'd7 && !clk_8) || (t == 3'd0 && clk_8) || (t != 3'd7 && t != 3'd0))
			t <= t + 3'd1;

	reg oe_l = 0, we_l = 0;
	reg [15:0] rd;
	always @(posedge clk_64) begin
		if (t == 3'd0) {oe_l, we_l} <= {oe, we};
		if (t == 3'd2 && we_l) begin
			if (ds[1]) mem[addr][15:8] <= din[15:8];
			if (ds[0]) mem[addr][7:0]  <= din[7:0];
		end
		if (t == 3'd2 && oe_l && !we_l) rd <= mem[addr];
		if (t == 3'd5 && oe_l) dout <= rd;
	end
endmodule

module tg68k (
	input         clk,
	input         reset,
	input         phi1,
	input         phi2,
	input   [1:0] cpu,
	input         dtack_n,
	output        rw_n,
	output        as_n,
	output        uds_n,
	output        lds_n,
	output  [2:0] fc,
	output        reset_n,
	output        E,
	input         E_div,
	output        E_PosClkEn,
	output        E_NegClkEn,
	output        vma_n,
	input         vpa_n,
	input         br_n,
	output        bg_n,
	input         bgack_n,
	input   [2:0] ipl,
	input         berr,
	input  [15:0] din,
	output [15:0] dout,
	output [31:0] addr
);
	assign {rw_n, as_n, uds_n, lds_n, reset_n, vma_n, bg_n} = 7'h7F;
	assign {fc, E, E_PosClkEn, E_NegClkEn, dout, addr} = 0;
endmodule
