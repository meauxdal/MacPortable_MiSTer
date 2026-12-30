//============================================================================
//  Macintosh Plus
//
//  Port to MiSTer
//  Copyright (C) 2017-2019 Sorgelig
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

// SDRAM region map: RAM, boot ROMs, floppy image staging
`include "rtl/sdram_map.vh"
`include "rtl/pb030_bus.vh"

`ifdef MAC_POWERBOOK_030
`ifndef MAC_TV525
`define MAC_NIAGARA_VIDEO
`endif
`endif

`ifdef PORTABLE_DEBUG
`ifndef MAC_POWERBOOK_030
`ifndef PORTABLE_FLOPPY_TRACE
`define PORTABLE_CPU_SAMPLER
`endif
`endif
`endif

module emu
(
	`include "sys/emu_ports.vh"
);

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;

assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;

assign LED_USER  = dio_download || flp_busy || |flp_motor;
assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;
assign VGA_SCALER= 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

wire [2:0] pb030_monitor;
wire [82:0] vsc_timing;
wire [7:0] vsc_pixel_index;
wire [23:0] vsc_rgb;
wire vsc_video_clk, vsc_vblank_toggle, vsc_active, vsc_monitor_pending;
wire [1:0] vsc_portrait;
wire [3:0] video_options = {status[12:11], status[8:7]};
`ifdef MAC_TV525
wire clk_tv525;
// The OSD settings are written in clk_sys and consumed by video_freak.
(* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS", preserve, dont_merge *) reg [3:0] video_options_meta=0, video_options_sync=0;
always @(posedge clk_tv525) begin
	video_options_meta <= video_options;
	video_options_sync <= video_options_meta;
end
wire [1:0] ar = video_options_sync[1:0];
wire [1:0] scale_mode = video_options_sync[3:2];
`else
wire [1:0] ar = video_options[1:0];
wire [1:0] scale_mode = video_options[3:2];
`endif
wire [11:0] display_arx = !vsc_active ? 12'd8 :
                          vsc_portrait[1] ? 12'd320 : vsc_portrait[0] ? 12'd64 : 12'd4;
wire [11:0] display_ary = !vsc_active ? 12'd5 :
                          vsc_portrait[1] ? 12'd409 : vsc_portrait[0] ? 12'd87 : 12'd3;
video_freak video_freak
(
	.*,
	.VGA_DE_IN(VGA_DE),
	.VGA_DE(),

	.ARX(ar == 0 ? display_arx : (ar - 1'd1)),
	.ARY(ar == 0 ? display_ary : 12'd0),
	.CROP_SIZE(0),
	.CROP_OFF(0),
	.SCALE(scale_mode)
);

`include "build_id.v" 
localparam CONF_STR = {
	`ifdef MAC_POWERBOOK_160
	"MacPowerBook160;UART115200;",
	`else
	"MacPortable;UART115200;",
	`endif
	`ifdef MAC_POWERBOOK_030
	"S6,DSKIM*DC*,Floppy;",
	`else
	"S6,DSKIM*DC*,Floppy 1;",
	"S8,DSKIM*DC*,Floppy 2;",
	`endif
	// Live, and off by default to keep images safe. Bit 36 held the opposite
	// option, Floppy Write Protect.
	"O[50],Floppy write,Off,On;",
	"-;",
	"SC0,IMGVHDHDA,HDD 0;",
	"SC1,IMGVHDHDA,HDD 1;",
	// SCSI ID 3: data CDs and audio CDs alike. CUE/BIN/CHD/TOAST are
	// flattened host-side by Main_MiSTer's support/mac to 2048-byte sectors;
	// audio tracks are played by rtl/cd_audio.sv. The extension list must
	// match MacLC.sv's.
	"SC4,ISOTO*CUEBINCHD,CD;",
	"-;",
	// Model, Portable LCD, Memory, Internal floppy and Fast RAM are sampled
	// at reset.
	// Model picks the Mac ROM: v1 (boot0.rom, Portable M5120 and backlit
	// M5126) or v2 (boot1.rom, the PowerBook 100's patched ROM). Memory is
	// the 1 MB on the board plus an expansion card, up to 9 MB (MAME offers
	// all but 3 MB); bits 1-4, where the Plus model list was. Bits 13-14
	// held the old 68000/68010/68020 choice and are free; a saved config
	// may still have them set, so a new option there must treat that as
	// harmless.
	`ifdef MAC_POWERBOOK_180
	"O[40:39],Model,PowerBook 160,PowerBook 165,PowerBook 180;",
	`elsif MAC_POWERBOOK_160
	"O[40:39],Model,PowerBook 160,PowerBook 165;",
	`elsif MAC_POWERBOOK_030
	"O[41:39],Model,Default (140),PowerBook 140,PowerBook 145,PowerBook 145B,PowerBook 170,PowerBook 160,PowerBook 165,PowerBook 180;",
	`else
	"OJ,Model,Portable,PowerBook 100;",
	"O14,Memory,1 MB,2 MB,3 MB,4 MB,5 MB,6 MB,7 MB,8 MB,9 MB;",
	`endif
	"-;",

	// Each page's items follow its header: with all pages expanded (` or
	// Select), Main lists items in CONF_STR order.
	"P1,Audio & Video;",
	"P1-;",
	`ifndef MAC_POWERBOOK_030
	// D4: greyed out for the PowerBook 100 (status_menumask bit 4)
	"D4P1OU,Portable LCD,Original,Backlit;",
	`endif
	`ifdef MAC_TV525
	"P1OQR,Deflicker,Strong,Mild,Off;",
	`elsif MAC_NIAGARA_VIDEO
	"H5P1O[45:43],Monitor,Off,12-inch RGB,13-inch RGB,VGA,SVGA,Portrait,16-inch RGB;",
	`endif
	"P1O78,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P1OBC,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"P1-;",
	// index 0 = Full: `status` defaults to zero. Independent of the Mac's own
	// volume, as the drive's knob was
	"P1OFG,CD volume,Full,3/4,1/2,Off;",

	"P2,Input;",
	"P2-;",
	// MacII and MacIIci menu; bits 35:32 held the retired divisor setting
	"P2O[49:48],Mouse speed,Normal,/2,/4,/8;",
	// bit 17, not the freed bit 6: a saved "Floppy Write On" left bit 6 set
	"P2OH,Swap Alt/Win keys,No,Yes;",

	"P3,Advanced;",
	"P3-;",
	// the PMU's 128 PRAM bytes, kept across core loads (PRAM image block
	// below);
	"P3SC2,NVR,PRAM;",
	`ifdef MAC_POWERBOOK_030
	"P3R[42],Clear PRAM and reset;",
	`else
	// bit 20 has never been used: a momentary option on a bit an old saved
	// config left set would fire at every core load
	"P3RK,Clear PRAM and reset;",
	// the programmer's switches on the Portable's left side (bits 28-29,
	// never used before)
	"P3RT,Interrupt (NMI);",
	"P3RS,Reset switch;",
	`endif
	"P3-;",
	"P3OI,CD-ROM drive,Enabled,Disabled;",
	"P3-;",
	// The Portable has no power switch: after a PMU reset it waits for a key
	// press, as the real machine does. Automatic presses one for you.
	"P3OL,Power on,Key press,Automatic;",
	"P3OV,Internal floppy,Connected,Unplugged;",
	// no RAM wait state (the original Portable's SRAM has one); bit 37, a
	// fresh bit, since a stale 68010 setting may still be in bit 13
	`ifndef MAC_POWERBOOK_030
	"P3O[37],Fast RAM,Off,On;",
	`endif

	`ifdef PORTABLE_DEBUG
	`ifdef MAC_POWERBOOK_160
	"P4,Debug;",
	"P4-;",
	"P4O[47:46],Boot trace,Off,Live,Hold;",
	`elsif PORTABLE_CPU_SAMPLER
	"P4,Debug;",
	"P4-;",
	"P4O[38],Serial port,Modem,CPU trace;",
	`endif
	`endif

	`ifdef MAC_POWERBOOK_160
	"H6-,Check boot0.rom;",
	"H7-,Check boot2.rom;",
	`else
	"H6-,Check selected system ROM;",
	"H7-,Check boot2.rom;",
	`endif
	// The notice takes the blank row's place, so nothing moves
	"H2-;",
	"h2-,Changes pending;",
	"R0,Apply and reset;",

	"v,1;", // [optional] config version 0-99.
	        // If CONF_STR options are changed in incompatible way, then change version number too,
			// so all options will get default values on first start.
	"V,v",`BUILD_DATE
};

// OSD items greyed out; see status_menumask below
wire [15:0] status_menumask;

////////////////////   CLOCKS   ///////////////////

wire clk_sys, clk_mem;
wire pll_locked;

pll pll
(
	.refclk(CLK_50M),
	.outclk_0(clk_mem),
	.outclk_1(clk_sys),
	.locked(pll_locked)
);

reg       status_model = 0;  // 0 = v1 ROM, 1 = v2 ROM
// Separate from the saved Portable/PB100 choice on bit 19.
reg [2:0] status_pb030_model = 0;
wire pb030_enable, pb030_model_niagara, pb030_model_fpu, pb030_model_active_matrix;
wire [1:0] pb030_model_clock;
wire [3:0] pb030_model_ram;
`ifdef MAC_POWERBOOK_030
assign pb030_enable = 1'b1;
`ifdef MAC_POWERBOOK_160
// The 180 needs the 68882, which MAC_POWERBOOK_180 builds in. Anything not
// on the menu is a 160.
`ifdef MAC_POWERBOOK_180
localparam PB160_FPU = 1;
`else
localparam PB160_FPU = 0;
`endif
wire [2:0] pb030_model = status_pb030_model[1:0] == 2'd1 ? 3'd6 :
                         status_pb030_model[1:0] == 2'd2 && PB160_FPU ? 3'd7 : 3'd5;
`else
wire [2:0] pb030_model = status_pb030_model == 0 ? 3'd1 : status_pb030_model;
`endif
`else
assign pb030_enable = 1'b0;
wire [2:0] pb030_model = 3'd0;
`endif
pb030_models pb_models (
	.model(pb030_model), .enabled(), .niagara(pb030_model_niagara),
	.fpu_present(pb030_model_fpu), .active_matrix(pb030_model_active_matrix),
	.clock_id(pb030_model_clock), .ram_mb(pb030_model_ram)
);
reg       status_backlit;
reg       status_floppy_disconnected;
reg [3:0] status_mem;    // Memory index: ramMB - 1
reg       status_fast_ram;
wire      pram_hold;   // a PRAM image load holds the Mac in reset
wire system_ready, pmu_ready;
wire firmware_ready = system_ready && pmu_ready;
reg       n_reset = 0;
always @(posedge clk_sys) begin
	reg [15:0] rst_cnt;

	if (clk8_en_p) begin
		// Sample the requested ROM even while missing firmware holds reset.
		if (!n_reset) status_model <= status[19];
		// various sources can reset the mac
		if(~pll_locked || status[0] || buttons[1] || RESET ||
		   (!pb030_enable && (~_cpuReset_o || pram_hold || !firmware_ready))) begin
			rst_cnt <= '1;
			n_reset <= 0;
		end
		else if(rst_cnt) begin
			rst_cnt    <= rst_cnt - 1'd1;
			status_mem <= status[4:1];
			status_pb030_model <= status[41:39];
			status_backlit <= status[30];
			status_floppy_disconnected <= status[31];
			status_fast_ram <= status[37];
		end
		else begin
			n_reset <= 1;
		end
	end
end

// The Power Manager has its own reset: the 68000's RESET instruction and
// the PRAM hold (both in n_reset) must not touch it, or the Mac would
// power itself off at boot. It restarts in its power-off loop and waits
// for a key press, as the real machine does after a battery swap. The
// OSD's Clear PRAM is that battery swap, so it does reset the PMU (PRAM
// image block below).
//
// Its firmware download is under DOWNLOADING below.
reg  pmu_reset = 1'b1;
wire pmu_rom_wr;
wire pmu_disp_blank;           // the PMU's DISP BLANK/, for the 640x400 video

///////////////////////////////////////////////////

// SCSI targets: index 0/1 the disks at IDs 0/1, index 2 the CD-ROM at ID 3
// (se30_scsi's device order, not the hps_io slot order; see below)
localparam SCSI_DEVS   = 3;
localparam SCSI_CD_DEV = 2;
// hps_io slots, in MacLC's layout, which Main's Mac code expects: 0/1 SCSI
// disks, 2 PRAM image, 3 BlueSCSI Toolbox (unused here), 4 CD-ROM, 5 CD
// changer (unused here), 6 internal floppy, 8 external floppy (Portable
// only). Slot 7 must stay empty: Main's mount notice uses bit 7 as read-only.
// Slot 8 needs a Main that sends mount notices as 16 bits.
localparam VDNUM = 9;
localparam VD_PRAM = 2;
localparam VD_FLOPPY_INT = 6;
localparam VD_FLOPPY_EXT = 8;

// The Portable's PMU PRAM and the 68030 PowerBooks' RTC PRAM share slot 2.
// Only one of them exists in a build; pb030_enable picks its side.
wire        pb030_pram_sd_rd, pb030_pram_sd_wr, pb030_pram_pending;
wire [15:0] pb030_pram_din;

// the status register is controlled by the on screen display (OSD)
wire [127:0] status;
wire  [1:0] buttons;
wire [31:0] sd_lba[VDNUM];
wire  [VDNUM-1:0] sd_rd;
wire  [VDNUM-1:0] sd_wr;
wire  [VDNUM-1:0] sd_ack;
// 13 bits: CD-DA frames are 1176 words; 512-byte consumers slice [7:0]
wire           [12:0] sd_buff_addr;
wire signed    [15:0] cd_snd_l, cd_snd_r;   // CD-DA pair, summed in by cd_mix
wire           [15:0] sd_buff_dout;
wire           [15:0] sd_buff_din[VDNUM];
wire                  sd_buff_wr;
wire  [VDNUM-1:0] img_mounted;
wire           [63:0] img_size;
wire                  img_readonly;

// SCSI device index -> hps_io slot: 0 -> 0 (ID 0), 1 -> 1 (ID 1), 2 -> 4
// (CD-ROM, ID 3)
wire [31:0] scsi_sd_lba[SCSI_DEVS];
wire [15:0] scsi_sd_buff_din[SCSI_DEVS];
wire [SCSI_DEVS-1:0] scsi_sd_rd, scsi_sd_wr;
// a SCSI write request's blocks - 1 (scsi.v's write ring sends up to 32 at
// once); 0 for every other slot
wire  [5:0] scsi_sd_blk_cnt[SCSI_DEVS];
wire  [5:0] sd_blk_cnt[VDNUM];
assign sd_blk_cnt[0] = scsi_sd_blk_cnt[0];
assign sd_blk_cnt[1] = scsi_sd_blk_cnt[1];
assign sd_blk_cnt[2] = 6'd0;
assign sd_blk_cnt[3] = 6'd0;
assign sd_blk_cnt[4] = scsi_sd_blk_cnt[SCSI_CD_DEV];
assign sd_blk_cnt[5] = 6'd0;
assign sd_blk_cnt[6] = 6'd0;
assign sd_blk_cnt[7] = 6'd0;
assign sd_blk_cnt[8] = 6'd0;
assign sd_lba[0] = scsi_sd_lba[0];
assign sd_lba[1] = scsi_sd_lba[1];
assign sd_lba[4] = scsi_sd_lba[SCSI_CD_DEV];
assign sd_buff_din[0] = scsi_sd_buff_din[0];
assign sd_buff_din[1] = scsi_sd_buff_din[1];
assign sd_buff_din[4] = scsi_sd_buff_din[SCSI_CD_DEV];

// Slots 3, 5 and 7 are unused.
assign sd_lba[3] = 0;
assign sd_buff_din[3] = 0;
assign sd_lba[5] = 0;
assign sd_buff_din[5] = 0;
assign sd_lba[7] = 0;
assign sd_buff_din[7] = 0;

// CD-ROM drive present; disabled (status[18]) makes the target never answer
wire cd_enable = ~status[18];

// slots 6/8 (sd_lba, sd_buff_din) are the floppies': rtl/portable_floppy.sv

wire        ioctl_write;
reg         ioctl_wait = 0;

wire [10:0] ps2_key;

// OSD Swap Alt/Win keys: Alt is Command and Win is Option by default (both
// keyboard paths). Swapped, Alt becomes Option and Win becomes Command. Right
// Win has no mapping of its own, so swapped, right Alt joins left as Option.
wire       swap_altwin = status[17];
reg [10:0] ps2_key_mac;
always @(*) begin
	ps2_key_mac = ps2_key;
	if (swap_altwin) begin
		case (ps2_key[8:0])
			9'h011: ps2_key_mac[8:0] = 9'h11f; // left Alt  -> Option
			9'h111: ps2_key_mac[8:0] = 9'h11f; // right Alt -> Option
			9'h11f: ps2_key_mac[8:0] = 9'h011; // left Win  -> Command
			9'h127: ps2_key_mac[8:0] = 9'h111; // right Win -> Command
			default: ;
		endcase
	end
end

wire [24:0] ps2_mouse;
wire        capslock;

wire [26:0] ioctl_addr;
wire [15:0] ioctl_data;

wire [32:0] TIMESTAMP;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(VDNUM), .WIDE(1)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),

	.buttons(buttons),
	.status(status),
	.status_menumask(status_menumask),

	.sd_lba(sd_lba),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_blk_cnt(sd_blk_cnt),

	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din),
	.sd_buff_wr(sd_buff_wr),
	
	.img_mounted(img_mounted),
	.img_size(img_size),
	.img_readonly(img_readonly),

	.ioctl_download(dio_download),
	.ioctl_index(dio_index),
	.ioctl_wr(ioctl_write),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_data),
	.ioctl_wait(ioctl_wait),

	.TIMESTAMP(TIMESTAMP),

	.ps2_key(ps2_key),
	.ps2_kbd_led_use(3'b001),
	.ps2_kbd_led_status({2'b00, capslock}),

	.ps2_mouse(ps2_mouse)
);

`ifdef MAC_TV525
wire tv_pll_locked;
wire [23:0] tv_rgb;
wire tv_hs, tv_vs, tv_de, tv_field;
wire [1:0] tv_filter_mode = status[27:26] == 2'd0 ? 2'd2 :
                            status[27:26] == 2'd1 ? 2'd1 :
                            status[27:26] == 2'd2 ? 2'd0 : 2'd2;
(* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS", preserve, dont_merge *) reg [1:0] tv_filter_meta=2, tv_filter_sync=2;
always @(posedge clk_sys) begin
	tv_filter_meta <= tv_filter_mode;
	tv_filter_sync <= tv_filter_meta;
end

pll_tv tv525_pll (
	.refclk(CLK_50M), .rst(1'b0), .outclk_0(clk_tv525), .locked(tv_pll_locked)
);
reg [1:0] tv_reset_pipe = 2'b11;
always @(posedge clk_tv525 or negedge tv_pll_locked) begin
	if (!tv_pll_locked) tv_reset_pipe <= 2'b11;
	else tv_reset_pipe <= {tv_reset_pipe[0], 1'b0};
end

reg source_de_d=0, source_first_line=0;
wire tv_source_line = vid_de && !source_de_d;
wire tv_source_frame = tv_source_line && source_first_line;
always @(posedge clk_sys) begin
	if (!n_reset) begin
		source_de_d <= 1'b0;
		source_first_line <= 1'b0;
	end else begin
		source_de_d <= vid_de;
		if (!_vblank) source_first_line <= 1'b1;
		else if (tv_source_line) source_first_line <= 1'b0;
	end
end

reg tv_mem_reset_meta=1, tv_mem_reset=1;
always @(posedge clk_mem) begin
	tv_mem_reset_meta <= !pll_locked;
	tv_mem_reset <= tv_mem_reset_meta;
end

tv525_pipeline #(.FILTER_ENABLE(1), .SOURCE_WIDTH(640), .SOURCE_HEIGHT(400)) crt_tv (
	.clk_source(clk_sys), .source_reset(!n_reset), .source_ce(1'b1),
	.source_de(vid_de), .source_line(tv_source_line), .source_frame(tv_source_frame),
	.source_width(10'd640), .source_height(9'd400),
	.source_rgb({3{lcd_luma}}), .filter_mode(tv_filter_sync),
	.clk_mem(clk_mem), .inhibit(tv_mem_reset),
	.clk_tv(clk_tv525), .reset_tv(tv_reset_pipe[1]),
	.rgb(tv_rgb), .hs(tv_hs), .vs(tv_vs), .de(tv_de), .field_id(tv_field), .csync_n(),
	.address(DDRAM_ADDR), .burstcount(DDRAM_BURSTCNT), .writedata(DDRAM_DIN),
	.byteenable(DDRAM_BE), .read(DDRAM_RD), .write(DDRAM_WE),
	.waitrequest(DDRAM_BUSY), .readdatavalid(DDRAM_DOUT_READY), .readdata(DDRAM_DOUT),
	.published(), .dropped(), .repeated(), .overflows(), .underruns()
);
assign DDRAM_CLK = clk_mem;
assign CLK_VIDEO = clk_tv525;
assign CE_PIXEL = 1'b1;
assign vsc_video_clk = clk_sys;
assign {vsc_active, vsc_portrait, vsc_vblank_toggle, vsc_pixel_index} = 0;
assign {VGA_R, VGA_G, VGA_B} = tv_rgb;
assign VGA_DE = tv_de;
assign VGA_VS = tv_vs;
assign VGA_HS = tv_hs;
assign VGA_F1 = tv_field;
`elsif MAC_NIAGARA_VIDEO
assign DDRAM_CLK = clk_mem;
assign vsc_video_clk = clk_mem;
wire vsc_ce, vsc_de, vsc_hs, vsc_vs, vsc_pixel_valid;
assign CLK_VIDEO = clk_mem;

// The two clocks are outputs of the same PLL at a fixed 2:1 ratio.
// Sample on alternate memory-clock edges, producing one CE per LCD pixel.
reg lcd_ce = 0;
reg [10:0] lcd_video;
always @(posedge clk_mem) begin
	lcd_ce <= !lcd_ce;
	if (!lcd_ce) lcd_video <= {vid_de, vsync, hsync, lcd_luma};
end

assign CE_PIXEL = vsc_active ? vsc_ce : lcd_ce;
assign {VGA_DE, VGA_VS, VGA_HS} = vsc_active ? {vsc_de, vsc_vs, vsc_hs} : lcd_video[10:8];
assign {VGA_R, VGA_G, VGA_B} = vsc_active ?
                            (vsc_pixel_valid ? vsc_rgb : 24'd0) : {3{lcd_video[7:0]}};
assign VGA_F1 = 0;
`else
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = 0;
assign {vsc_video_clk, vsc_active, vsc_portrait, vsc_vblank_toggle, vsc_pixel_index} = 0;
assign CLK_VIDEO = clk_sys;
assign CE_PIXEL = 1'b1;
assign {VGA_R, VGA_G, VGA_B} = {3{lcd_luma}};
assign {VGA_DE, VGA_VS, VGA_HS} = {vid_de, vsync, hsync};
assign VGA_F1 = 0;
`endif
assign VGA_SL = 0;

wire signed [15:0] asc_l, asc_r;
wire signed [15:0] mix_l, mix_r;
cd_mix cd_mix_inst (
	.mac_l_in   ( asc_l                ),
	.mac_r_in   ( asc_r                ),
	.cd_l_in    ( cd_snd_l             ),
	.cd_r_in    ( cd_snd_r             ),
	.cd_vol     ( status[16:15]        ),
	.out_l      ( mix_l                ),
	.out_r      ( mix_r                )
);

assign AUDIO_L = mix_l;
assign AUDIO_R = mix_r;
assign AUDIO_S = 1;
assign AUDIO_MIX = 0;


// ------------------------------ Plus Too Bus Timing ---------------------------------
// for stability and maintainability reasons the whole timing has been simplyfied:
//                00           01             10           11
//    ______ _____________ _____________ _____________ _____________ ___
//    ______X_idle________X__cpu_cycle__X__IO_cycle___X__cpu_cycle__X___
//                        ^      ^    ^                      ^    ^
//                        |      |    |                      |    |
//                               | CPU|                      | CPU|
//                       read   write read                  write read



// boot0.rom: v1 ROM 96CA3846; boot1.rom: v2 ROM 96645F9C; boot2.rom: PMU
wire [1:0] romSlot     = {1'b0, status_model};

/////////////////////////////  PRAM image  /////////////////////////////
// PRAM persistence, after MacLC.sv. The Portable keeps its 128 PRAM bytes
// in the Power Manager's RAM, and sector 0 of a .NVR image on slot 2 holds
// them as the PMU stores them: bytes 0-127 the PRAM, byte 128 its checksum
// (rtl/pmu/pmu_glue.sv). The rest of the 512-byte sector is padding.
//   load: when the image mounts. The Mac is held in reset until the load
//         ends, so it boots on the loaded PRAM; an image auto-mounted at
//         core start after the Mac is already up restarts it once. The
//         PMU keeps running (resetting it would power the Mac off); its
//         firmware checks the loaded checksum at its next reset.
//   OSD mount while the Mac runs: waits for the next reset, with Changes
//         pending shown meanwhile. The running Mac's PRAM is not saved
//         into the newly mounted file.
//   save: about 2 s after the PMU firmware's last PRAM write, and when
//         the OSD opens.
//   clear (OSD): zero PRAM and the image with the PMU held in reset, as
//         pulling the battery would. The PMU then finds all-zero PRAM,
//         stores its own defaults (saved 2 s later) and waits in its
//         power-off loop for a key press, or for the Automatic power-on.
//         The Mac then finds no $A8 validity byte (nor 'NuMc' in XPRAM)
//         and writes its defaults.
// Stage incoming words until the sector completes, then copy the image
// bytes to the PMU's RAM. Saves read the PMU's RAM through its second port.

// In the 68030 PowerBook builds se30_pram owns slot 2: hide its mounts and
// transfers from this block, or it would hold the Mac in reset for them.
wire       pram_mounted = !pb030_enable && img_mounted[VD_PRAM];
wire       pram_ack = !pb030_enable && sd_ack[VD_PRAM];
reg        pram_sd_rd = 0, pram_sd_wr = 0;
assign     sd_lba[VD_PRAM] = 0;

// For saves, alternate the two RTC bytes of the word at sd_buff_addr.
// hps_io holds the address long enough for both registered reads.
reg        pram_ld_we = 0;
reg  [7:0] pram_ld_addr, pram_ld_data;
reg        pram_rd_ph = 0, pram_rd_ph_d = 0;
reg  [7:0] pram_rd_lo, pram_rd_hi;
wire [7:0] pram_host_dout;
wire       pram_guest_wr;
wire [7:0] pram_host_addr = pram_ld_we ? pram_ld_addr : {sd_buff_addr[6:0], pram_rd_ph};
assign     sd_buff_din[VD_PRAM] = pb030_enable ? pb030_pram_din : {pram_rd_hi, pram_rd_lo};

localparam [2:0] P_IDLE = 0, P_LD_RD = 1, P_LD_KICK = 2, P_LD_DAT = 3,
                 P_SV_WR = 4, P_SV_DAT = 5, P_CLR = 6, P_LD_CPY = 7;
reg  [2:0] pram_st = P_IDLE;
reg        pram_ena = 0;            // the selected image can be saved
reg        pram_image_mounted = 0;
reg        pram_copy_stale = 0;
reg        pram_sector_complete = 0;
reg        pram_dirty = 0;          // the Mac wrote PRAM since the last save
reg        pram_load_pending = 0, pram_save_pending = 0;
reg        pram_mount_deferred = 0; // OSD mount waiting for the next reset
reg        pram_clr_pending = 0, pram_clearing = 0, old_clr = 0;
reg  [7:0] pram_cnt;
reg        old_pack = 0, old_osd = 0, old_pmnt = 0;
reg        old_n_reset = 0, pram_session_started = 0;
wire       pram_mount = pram_mounted && !old_pmnt;
wire       pram_clear_req = status[20] && !old_clr;
reg [25:0] pram_settle = 0;         // save timer, restarts on every write
reg [24:0] osd_recent = 0;          // OSD open, or closed under ~1 s ago
reg [24:0] pram_wd = 0;             // ~1 s watchdog per SD request
reg  [1:0] pram_try = 0;

assign pram_hold = pram_load_pending | pram_clr_pending | pram_clearing |
                   pram_ld_we | (pram_st == P_LD_RD) | (pram_st == P_LD_KICK) |
                   (pram_st == P_LD_DAT) | (pram_st == P_LD_CPY);

reg [15:0] pram_sector [0:127];
reg [15:0] pram_sector_q;
wire [7:0] pram_next_byte = pram_cnt + 1'd1;
// Prefetch the following word while copying the current word's high byte.
wire [6:0] pram_sector_addr = pram_st == P_LD_CPY ? pram_next_byte[7:1] : 7'd0;
wire       pram_sector_we = !pram_mount && (pram_st == P_LD_RD || pram_st == P_LD_DAT) &&
                            pram_ack && sd_buff_wr && sd_buff_addr < 13'd128;
always @(posedge clk_sys) begin
	if (pram_sector_we) pram_sector[sd_buff_addr[6:0]] <= sd_buff_dout;
	pram_sector_q <= pram_sector[pram_sector_addr];
end

always @(posedge clk_sys) begin
	old_pack <= pram_ack;
	old_osd  <= OSD_STATUS;
	old_pmnt <= pram_mounted;
	old_clr  <= status[20];
	old_n_reset <= n_reset;
	if (n_reset) pram_session_started <= 1;

	// read side of the host port
	pram_rd_ph   <= ~pram_rd_ph;
	pram_rd_ph_d <= pram_rd_ph;
	if (pram_rd_ph_d) pram_rd_hi <= pram_host_dout;
	else              pram_rd_lo <= pram_host_dout;

	pram_ld_we <= 0;
	// hps_io sends each sector's words in ascending address order.
	if (pram_sector_we && sd_buff_addr == 13'd127) pram_sector_complete <= 1;

	// A file picked in the OSD shows up just after the OSD closes, hence
	// osd_recent.
	if (OSD_STATUS)      osd_recent <= '1;
	else if (osd_recent) osd_recent <= osd_recent - 1'd1;

	if (pram_guest_wr) begin
		pram_dirty  <= 1;
		pram_settle <= 26'd62_668_800;      // 2 s of clk_sys
	end
	else if (pram_settle) begin
		pram_settle <= pram_settle - 1'd1;
		if (pram_settle == 1) pram_save_pending <= 1;
	end
	if (OSD_STATUS && !old_osd) pram_save_pending <= 1;

	if (pram_mount) begin
		pram_image_mounted <= (img_size != 0);
		if (pram_st == P_LD_CPY) pram_copy_stale <= 1;
		pram_ena <= 0;
		pram_mount_deferred <= 0;
		pram_load_pending <= 0;
		pram_save_pending <= 0;
		if (img_size != 0) begin
			if ((pram_session_started || n_reset) && (OSD_STATUS || osd_recent))
				pram_mount_deferred <= 1;
			else
				pram_load_pending <= 1;
		end
	end
	else if (pram_mount_deferred && old_n_reset && !n_reset) begin
		pram_mount_deferred <= 0;
		pram_load_pending <= 1;
	end

	if (pram_clear_req) begin
		pram_clr_pending <= 1;
		pram_mount_deferred <= 0;
		pram_load_pending <= 0;
		pram_save_pending <= 0;
	end

	// Main changes slot ownership at mount. Drop superseded requests,
	// but finish a complete sector's copy once it has started.
	if (pram_mount && pram_st != P_CLR && pram_st != P_LD_CPY) begin
		pram_sd_rd <= 0;
		pram_sd_wr <= 0;
		pram_wd <= 0;
		pram_st <= P_IDLE;
	end
	else case (pram_st)
	P_IDLE: begin
		pram_clearing <= 0;
		if (pram_clr_pending) begin
			pram_clr_pending <= 0;
			pram_mount_deferred <= 0;
			pram_load_pending <= 0;
			pram_save_pending <= 0;
			pram_ena <= pram_image_mounted;
			pram_clearing <= 1;
			pram_cnt <= 0;
			pram_wd <= 0;
			pram_st <= P_CLR;
		end
		else if (pram_load_pending && !pram_ack && !pram_clear_req) begin
			pram_load_pending <= 0;
			pram_sd_rd <= 1;
			pram_wd <= 0;
			pram_try <= 0;
			pram_sector_complete <= 0;
			pram_st <= P_LD_RD;
		end
		else if (pram_save_pending && !pram_ack && !pram_clear_req) begin
			pram_save_pending <= 0;
			if (pram_ena && pram_dirty) begin
				pram_dirty <= 0;            // writes during the save re-dirty
				pram_sd_wr <= 1;
				pram_wd <= 0;
				pram_st <= P_SV_WR;
			end
		end
		else if (pram_ack && (pram_load_pending || pram_save_pending)) begin
			// An abandoned ACK must not hold a pending load in reset.
			if (&pram_wd) begin
				pram_load_pending <= 0;
				pram_save_pending <= 0;
			end
			else pram_wd <= pram_wd + 1'd1;
		end
	end

	P_CLR: begin
		pram_ld_we   <= 1;
		pram_ld_addr <= pram_cnt;
		pram_ld_data <= 0;
		if (!(&pram_cnt)) pram_cnt <= pram_cnt + 1'd1;
		else if (!pram_ena || pram_mount) begin
			pram_dirty <= 0;
			pram_st <= P_IDLE;
		end
		else if (!pram_ack) begin
			pram_dirty <= 0;
			pram_sd_wr <= 1;
			pram_wd <= 0;
			pram_st <= P_SV_WR;
		end
		else if (&pram_wd) begin
			pram_dirty <= 1;
			pram_st <= P_IDLE;
		end
		else pram_wd <= pram_wd + 1'd1;
	end

	// The HPS is busiest at core start (ROM, every slot mounting): re-kick
	// an unanswered read up to three times, then boot without the image.
	P_LD_RD:
		if (pram_ack) begin
			pram_sd_rd <= 0;
			pram_wd <= 0;
			pram_st <= P_LD_DAT;
		end
		else if (&pram_wd) begin
			pram_sd_rd <= 0;
			pram_wd <= 0;
			if (pram_try == 3) pram_st <= P_IDLE;
			else begin
				pram_try <= pram_try + 1'd1;
				pram_st <= P_LD_KICK;
			end
		end
		else pram_wd <= pram_wd + 1'd1;
	P_LD_KICK: begin
		pram_sd_rd <= 1;
		pram_st <= P_LD_RD;
	end
	P_LD_DAT:
		if (old_pack && !pram_ack) begin
			if (pram_sector_complete) begin
				pram_cnt <= 0;
				pram_copy_stale <= 0;
				pram_st <= P_LD_CPY;
			end
			else pram_st <= P_IDLE;
		end
		else if (&pram_wd) pram_st <= P_IDLE;
		else pram_wd <= pram_wd + 1'd1;

	P_LD_CPY: begin
		pram_ld_we   <= 1;
		pram_ld_addr <= pram_cnt;
		pram_ld_data <= pram_cnt[0] ? pram_sector_q[15:8] : pram_sector_q[7:0];
		pram_cnt <= pram_next_byte;
		if (&pram_cnt) begin
			pram_dirty <= 0;
			if (!pram_copy_stale && !pram_mount) pram_ena <= 1;
			pram_st <= P_IDLE;
		end
	end

	P_SV_WR:
		if (pram_ack) begin
			pram_sd_wr <= 0;
			pram_wd <= 0;
			pram_st <= P_SV_DAT;
		end
		else if (&pram_wd) begin
			pram_sd_wr <= 0;
			pram_dirty <= 1;                // retry on the next trigger
			pram_st <= P_IDLE;
		end
		else pram_wd <= pram_wd + 1'd1;
	P_SV_DAT:
		if (old_pack && !pram_ack) pram_st <= P_IDLE;
		else if (&pram_wd) pram_st <= P_IDLE;
		else pram_wd <= pram_wd + 1'd1;

	default: pram_st <= P_IDLE;
	endcase
end

// Bit set = item unavailable, which is what uppercase D reads as.
// Bit 2 shows "Changes pending" until reset latches the hardware settings
// or loads a PRAM image mounted from the OSD.
wire osd_pending = (status[31] != status_floppy_disconnected) |
`ifdef MAC_POWERBOOK_160
                   vsc_monitor_pending | pb030_pram_pending |
                   (status[40:39] != status_pb030_model[1:0]);
`elsif MAC_POWERBOOK_030
                   vsc_monitor_pending | pb030_pram_pending |
                   (status[41:39] != status_pb030_model);
`else
                   pram_mount_deferred |
                   (status[19] != status_model) |
                   (!status[19] && (status[30] != status_backlit)) |
                   (status[4:1] != status_mem) | (status[37] != status_fast_ram);
`endif

// Bit 4 greys out the Portable LCD choice for the PowerBook 100.
assign status_menumask = {8'd0, pmu_ready, system_ready, !(pb030_enable && pb030_model_niagara), status[19], 1'b0, osd_pending, 2'b00};
			  
//
// Serial Ports
//
wire serialOut;
wire serialIn;
wire serialCTS;
wire serialRTS;

/*
assign serialIn = ~status[10] ? 0 : UART_RXD;
assign UART_TXD = serialOut;
assign serialCTS = UART_CTS;
assign UART_RTS = serialRTS;
assign UART_DTR = UART_DSR;
*/

//assign serialIn = ~status[10] ? 0 : UART_RXD;
assign serialIn =  UART_RXD;
`ifdef PORTABLE_FLOPPY_TRACE
assign UART_TXD = floppy_trace_tx;
`elsif PORTABLE_CPU_SAMPLER
// OSD Serial port: the SCC's modem port, or the CPU sampler
// (rtl/portable_pc_trace.sv)
wire pc_trace_tx;
assign UART_TXD = !pb030_enable && status[38] ? pc_trace_tx : serialOut;
`else
assign UART_TXD = serialOut;
`endif
//assign UART_RTS = UART_CTS;
assign UART_RTS = serialRTS ;
assign UART_DTR = UART_DSR;

//assign {UART_RTS, UART_TXD, UART_DTR} = 0;
/*
	input         UART_CTS,
	output        UART_RTS,
	input         UART_RXD,
	output        UART_TXD,
	output        UART_DTR,
	input         UART_DSR,
*/


// interconnects
// CPU
wire clk8, _cpuReset, _cpuReset_o, _cpuUDS, _cpuLDS, _cpuRW, _cpuAS;
wire clk8_en_p;
wire clk16_en_p, clk16_en_n;
wire _cpuVMA, _cpuVPA, _cpuDTACK;
wire E_rising, E_falling;
wire [2:0] _cpuIPL;
wire [2:0] cpuFC;
wire [7:0] cpuAddrHi;
wire [23:0] cpuAddr;

// The programmer's switches. The OSD's momentary bit holds the reset switch
// down for 100 ms; the PMU (INT2) holds the 68000 in reset until it is let
// go, then restarts it without a key press, PRAM and clock intact. The
// interrupt switch requests level 4 until the 68000 acknowledges it.
reg        reset_switch = 0;
reg        interrupt_switch = 0;
reg [21:0] reset_switch_count = 0;
reg        old_reset_sw = 0, old_interrupt_sw = 0;
wire       switch_iack = cpuFC == 3'b111 && !_cpuAS &&
                         cpuAddr[3] && cpuAddr[3:1] != 3'd7;
always @(posedge clk_sys) begin
	old_reset_sw     <= status[28];
	old_interrupt_sw <= status[29];
	if (status[28] && !old_reset_sw) reset_switch_count <= 22'd3_133_440;
	else if (reset_switch_count) reset_switch_count <= reset_switch_count - 1'd1;
	reset_switch <= reset_switch_count != 0;
	if (status[29] && !old_interrupt_sw) interrupt_switch <= 1'b1;
	else if (switch_iack || !_cpuReset) interrupt_switch <= 1'b0;
end
wire [15:0] cpuDataOut;

// RAM/ROM
wire _romOE;
wire _ramOE, _ramWE;
wire _memoryUDS, _memoryLDS;
wire dioBusControl;
wire [23:0] memoryAddr;
wire [15:0] memoryDataOut;
wire memoryLatch, memoryReady;
wire memory_timing_hold;

// peripherals
wire pixelOut, _vblank, vid_de, hsync, vsync;
wire mono_pixel, mono_vblank_n, mono_de, mono_hs, mono_vs;
wire jaws_lcd_select, jaws_lcd_read, jaws_lcd_blank;
wire [13:0] jaws_lcd_addr;
wire [15:0] jaws_lcd_wdata;
wire [1:0] jaws_lcd_bytes;
wire pb030_vblank_n, pb030_de, pb030_hs, pb030_vs;
wire [7:0] pb030_luma;
wire [7:0] lcd_luma = pb030_enable ? pb030_luma : {8{mono_pixel}};
assign pixelOut = lcd_luma[7];
assign {_vblank, vid_de, hsync, vsync} = pb030_enable ?
       {pb030_vblank_n, pb030_de, pb030_hs, pb030_vs} :
       {mono_vblank_n, mono_de, mono_hs, mono_vs};
wire [15:0] vramDataOut;
wire memoryOverlayOn, selectSCSI, selectSCC, selectSWIM, selectVIA, selectRAM, selectROM, selectOverlayOff;
wire selectVRAM, selectASC, selectPDSID, selectNone;

// Installed RAM in megabytes. The OSD Memory option still offers the Plus
// sizes, so 1MB/4MB until it gets the Portable's 1-9MB choices.
// 1-9 MB; a stale index past 9MB counts as 9MB
wire [3:0] ramMB = (status_mem > 4'd8) ? 4'd9 : status_mem + 4'd1;
wire        scsi_bus_hold; // SCSI access not done: the GLU's DRQ handshake
wire        scc_bus_hold;
wire        asc_bus_hold;
wire [15:0] dataControllerDataOut;

// the floppy stack (rtl/portable_floppy.sv) on SDRAM extra slot 3: one
// write or read in flight at a time, on the drive's own channel
wire [21:0] flp_load_addr, flp_fetch_addr;
wire [15:0] flp_load_data;
wire        flp_load_req_int, flp_load_req_ext, flp_load_ack_int, flp_load_ack_ext;
wire        flp_fetch_req_int, flp_fetch_req_ext, flp_fetch_ack_int, flp_fetch_ack_ext;
wire        dskLoadWrEn;
wire        dskLoadSelExt;
wire        dskLoadRdEn;
wire  [1:0] flp_motor;
wire        flp_busy;
wire [15:0] flpDataOut;
wire        swimReady;
wire        flp_hdsel, flp_drvsel;

wire pb030_storage_active, pb030_storage_reset, pb030_floppy_head;
wire [3:0] pb030_storage_target;
wire [15:0] pb030_storage_addr;
wire pb030_storage_read, pb030_scsi_irq, pb030_scc_irq;
wire [7:0] pb030_storage_wdata;
wire pb030_cpu_reset_n, pb030_capslock, legacy_capslock;
wire signed [15:0] pb030_audio_l, pb030_audio_r, legacy_audio_l, legacy_audio_r;
wire shared_scsi = pb030_enable ? pb030_storage_active &&
                  (pb030_storage_target == `PB030_SCSI || pb030_storage_target == `PB030_SCSI_DMA) : selectSCSI;
wire shared_scc = pb030_enable ? pb030_storage_active && pb030_storage_target == `PB030_SCC : selectSCC;
wire shared_swim = pb030_enable ? pb030_storage_active && pb030_storage_target == `PB030_SWIM : selectSWIM;
wire shared_uds_n = pb030_enable ? !pb030_storage_active : _cpuUDS;
wire shared_lds_n = pb030_enable ? 1'b1 : _cpuLDS;
wire [15:0] shared_addr = pb030_enable ? pb030_storage_addr : cpuAddr[15:0];
wire [15:0] shared_wdata = pb030_enable ? {2{pb030_storage_wdata}} : cpuDataOut;
wire pb030_storage_ready = shared_scsi ? !scsi_bus_hold : shared_scc ? !scc_bus_hold : swimReady;
assign capslock = pb030_enable ? pb030_capslock : legacy_capslock;
assign asc_l = pb030_enable ? pb030_audio_l : legacy_audio_l;
assign asc_r = pb030_enable ? pb030_audio_r : legacy_audio_r;
wire cpu_mem_slot;

// The VIA model uses the CPU's synchronous E-clock cycle. Interrupt
// acknowledges also use VPA for autovectors.
wire vpa_cycle = selectVIA || cpuFC == 3'b111;
assign _cpuVPA = !vpa_cycle;

wire memory_access = selectRAM || (selectROM && _cpuRW);
assign _cpuDTACK = _cpuAS || vpa_cycle || memory_timing_hold ||
                   (memory_access && !memoryReady) ||
                   (selectSWIM && !swimReady) || scsi_bus_hold || scc_bus_hold ||
                   asc_bus_hold;

`ifdef PORTABLE_FLOPPY_TRACE
wire [31:0] floppy_trace_d0;
wire        floppy_trace_event, floppy_trace_tx;
wire [15:0] floppy_trace_drive;
wire        floppy_trace_cstin;
`endif

`ifdef MAC_POWERBOOK_030
assign {_cpuAS, _cpuRW, _cpuUDS, _cpuLDS, _cpuVMA, _cpuReset_o} = '1;
assign {E_rising, E_falling, cpuFC, cpuAddr[23:1], cpuDataOut} = 0;
`ifdef PORTABLE_FLOPPY_TRACE
assign {floppy_trace_d0, floppy_trace_event} = 0;
`endif
`else
fx68k fx68k (
	.clk        ( clk_sys ),
	.extReset   ( !_cpuReset || pb030_enable ),
	.pwrUp      ( !_cpuReset || pb030_enable ),
	.enPhi1     ( clk16_en_p ),
	.enPhi2     ( clk16_en_n ),

	.eRWn       ( _cpuRW ),
	.ASn        ( _cpuAS ),
	.LDSn       ( _cpuLDS ),
	.UDSn       ( _cpuUDS ),
	.E          ( ),
	.E_div      ( 1'b1 ),
	.E_PosClkEn ( E_falling ),
	.E_NegClkEn ( E_rising ),
	.VMAn       ( _cpuVMA ),
	.FC0        ( cpuFC[0] ),
	.FC1        ( cpuFC[1] ),
	.FC2        ( cpuFC[2] ),
	.BGn        ( ),
	.oRESETn    ( _cpuReset_o ),
	.oHALTEDn   ( ),
	.DTACKn     ( _cpuDTACK ),
	.VPAn       ( _cpuVPA ),
	.HALTn      ( 1'b1 ),
	.BERRn      ( 1'b1 ),
	.BRn        ( 1'b1 ),
	.BGACKn     ( 1'b1 ),
	.IPL0n      ( _cpuIPL[0] ),
	.IPL1n      ( _cpuIPL[1] ),
	.IPL2n      ( _cpuIPL[2] ),
	.iEdb       ( dataControllerDataOut ),
	.oEdb       ( cpuDataOut ),
	.eab        ( cpuAddr[23:1] )
`ifdef PORTABLE_FLOPPY_TRACE
	, .trace_d0(floppy_trace_d0), .trace_disk_event(floppy_trace_event)
`endif
);
`endif

portableVideo lcd (
	.clk(clk_sys),
	.selectVRAM(pb030_enable ? jaws_lcd_select : selectVRAM),
	.cpuAddr(pb030_enable ? jaws_lcd_addr : cpuAddr[14:1]),
	.cpuDataIn(pb030_enable ? jaws_lcd_wdata : cpuDataOut),
	._cpuRW(pb030_enable ? jaws_lcd_read : _cpuRW),
	._cpuUDS(pb030_enable ? !jaws_lcd_bytes[1] : _cpuUDS),
	._cpuLDS(pb030_enable ? !jaws_lcd_bytes[0] : _cpuLDS),
	.cpuDataOut(vramDataOut),
	.dispBlank(pb030_enable ? jaws_lcd_blank : pmu_disp_blank),
	.hsync(mono_hs), .vsync(mono_vs), ._vblank(mono_vblank_n), .de(mono_de),
	.pixelOut(mono_pixel)
);

addrController_top ac0
(
	.clk(clk_sys),
	.clk8(clk8),
	.clk8_en_p(clk8_en_p),
	.clk8_en_n(),
	.clk16_en_p(clk16_en_p),
	.clk16_en_n(clk16_en_n),
	.cpuAddr(cpuAddr), 
	._cpuUDS(_cpuUDS),
	._cpuLDS(_cpuLDS),
	._cpuRW(_cpuRW),
	._cpuAS(_cpuAS),
	._cpuReset(_cpuReset),
	.ramMB(ramMB),
	.cpuTurbo(1'b1),
	.powerbook100(status_model),
	.fastRam(status_fast_ram),
	.memoryAddr(memoryAddr),
	.memoryLatch(memoryLatch),
	.memoryReady(memoryReady),
	.memoryTimingHold(memory_timing_hold),
	._memoryUDS(_memoryUDS),
	._memoryLDS(_memoryLDS),
	._romOE(_romOE), 
	._ramOE(_ramOE), 
	._ramWE(_ramWE),
	.dioBusControl(dioBusControl),	
	.cpuBusControl(cpu_mem_slot),
	.selectSCSI(selectSCSI),
	.selectSCC(selectSCC),
	.selectSWIM(selectSWIM),
	.selectVIA(selectVIA),
	.selectRAM(selectRAM),
	.selectROM(selectROM),
	.selectOverlayOff(selectOverlayOff),
	.selectVRAM(selectVRAM),
	.selectASC(selectASC),
	.selectPDSID(selectPDSID),
	.selectNone(selectNone),
	.memoryOverlayOn(memoryOverlayOn),

	.dskLoadAddrInt(flp_load_addr),
	.dskLoadReqInt(flp_load_req_int),
	.dskLoadAckInt(flp_load_ack_int),
	.dskLoadAddrExt(flp_load_addr),
	.dskLoadReqExt(flp_load_req_ext),
	.dskLoadAckExt(flp_load_ack_ext),
	.dskLoadWrEn(dskLoadWrEn),
	.dskLoadSelExt(dskLoadSelExt),

	.dskFetchAddrInt(flp_fetch_addr),
	.dskFetchReqInt(flp_fetch_req_int),
	.dskFetchAckInt(flp_fetch_ack_int),
	.dskFetchAddrExt(flp_fetch_addr),
	.dskFetchReqExt(flp_fetch_req_ext),
	.dskFetchAckExt(flp_fetch_ack_ext),
	.dskLoadRdEn(dskLoadRdEn)
);


dataController_top #(.SCSI_DEVS(SCSI_DEVS), .SCSI_CD_DEV(SCSI_CD_DEV)) dc0
(
	.clk32(clk_sys), 
	.clk8_en_p(clk8_en_p),
	.clk16_en_p(clk16_en_p),
	.E_rising(E_rising),
	.E_falling(E_falling),
	._systemReset(n_reset),
	.pmuReset(pmu_reset),
	.pmuTimestamp(TIMESTAMP),
	.autoPowerOn(status[21]),
	.pmuRomWr(pmu_rom_wr),
	.pmuRomAddr(ioctl_addr[12:0]),
	.pmuRomData(ioctl_data),
	.resetSwitch(reset_switch),
	.interruptSwitch(interrupt_switch),
	.dispBlank(pmu_disp_blank),
	._cpuReset(_cpuReset),
	._cpuIPL(_cpuIPL),
	._cpuUDS(shared_uds_n),
	._cpuLDS(shared_lds_n),
	._cpuRW(pb030_enable ? pb030_storage_read : _cpuRW),
	._cpuVMA(_cpuVMA),
	.cpuDataIn(shared_wdata),
	.cpuDataOut(dataControllerDataOut), 	
	.scsi_bus_hold(scsi_bus_hold),
	.scc_bus_hold(scc_bus_hold),
	.asc_bus_hold(asc_bus_hold),
	.cpuAddrRegHi(shared_addr[12:9]),
	.cpuAddrRegMid(shared_addr[6:4]),  // for SCSI
	.cpuAddrRegLo(shared_addr[2:1]),
	.selectSCSI(shared_scsi),
	.selectSCC(shared_scc),
	.selectSWIM(shared_swim),
	.selectVIA(selectVIA),
	.selectOverlayOff(selectOverlayOff),
	.selectVRAM(selectVRAM),
	.vramDataOut(vramDataOut),
	.pb030_io(pb030_enable), .pb030_reset_n(pb030_storage_reset),
	.pb030_scsi_dma(pb030_storage_target == `PB030_SCSI_DMA ||
	                (pb030_storage_read ? (shared_addr[6:4] == 3'd6 && shared_addr[12:0] >= 13'h260) :
	                                     (shared_addr[6:4] == 3'd0 && shared_addr[12:0] >= 13'h200))),
	.pb030_scsi_irq(pb030_scsi_irq), .pb030_scc_irq(pb030_scc_irq),
	.selectASC(selectASC),
	.cpuAddrLow(cpuAddr[15:1]),
	.selectPDSID(selectPDSID),
	.powerbook100(status_model),
	.portableBacklit(status_backlit),
	.selectNone(selectNone),
	.memoryDataOut(memoryDataOut),
	.memoryDataIn(sdram_out),
	.memoryLatch(memoryLatch),

	// peripherals
	.ps2_key(ps2_key_mac),
	.capslock(legacy_capslock),
	.ps2_mouse(ps2_mouse),
	.mouseSpeed(status[49:48]),
	// serial uart
	.serialIn(serialIn),
	.serialOut(serialOut),
	.serialCTS(serialCTS),
	.serialRTS(serialRTS),

	// PRAM image, in the PMU's RAM
	.pram_host_we(pram_ld_we),
	.pram_host_addr(pram_host_addr),
	.pram_host_din(pram_ld_data),
	.pram_host_dout(pram_host_dout),
	.pram_host_reading(pram_st == P_SV_WR || pram_st == P_SV_DAT),
	.pram_guest_wr(pram_guest_wr),

	// video
	._vblank(mono_vblank_n),

	.memoryOverlayOn(memoryOverlayOn),

	.asc_l(legacy_audio_l),
	.asc_r(legacy_audio_r),

	.swimDataOut(flpDataOut),
	.hdsel(flp_hdsel),
	.drvsel(flp_drvsel),

	// block device interface for scsi disk
	.img_mounted({img_mounted[4], img_mounted[1:0]}),
	.img_size(img_size[40:9]),
	.cd_enable(cd_enable),
	.io_lba(scsi_sd_lba),
	.io_rd(scsi_sd_rd),
	.io_wr(scsi_sd_wr),
	.io_blk_cnt(scsi_sd_blk_cnt),
	.io_ack({sd_ack[4], sd_ack[1:0]}),

	.sd_buff_addr(sd_buff_addr[7:0]),
	.sd_buff_addr_hi(sd_buff_addr[12:8]),   // CD whole-frame bursts
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(scsi_sd_buff_din),
	.sd_buff_wr(sd_buff_wr),

	// CD-DA pair, mixed with the ASC stereo output above.
	.cd_snd_l(cd_snd_l),
	.cd_snd_r(cd_snd_r)
);

// Block requests use the same slot numbering as sd_lba and sd_buff_din.
wire [1:0] flp_sd_rd, flp_sd_wr;
assign sd_rd = {flp_sd_rd[1], 1'b0, flp_sd_rd[0], 1'b0, scsi_sd_rd[SCSI_CD_DEV], 1'b0,
                pb030_enable ? pb030_pram_sd_rd : pram_sd_rd, scsi_sd_rd[1:0]};
assign sd_wr = {flp_sd_wr[1], 1'b0, flp_sd_wr[0], 1'b0, scsi_sd_wr[SCSI_CD_DEV], 1'b0,
                pb030_enable ? pb030_pram_sd_wr : pram_sd_wr, scsi_sd_wr[1:0]};

// The SWIM, its FDHDs and their image chains, from the SE/30 core.
`ifdef MAC_POWERBOOK_030
portable_floppy #(.EXT_DRIVE(0)) flp
`else
portable_floppy #(.EXT_DRIVE(1)) flp
`endif
(
	.clk(clk_sys),
	.c16_en(clk16_en_p),
	.reset_n(pll_locked),     // power-up only: a reset keeps the disk in
	.mac_reset_n(pb030_enable ? pb030_storage_reset : _cpuReset),

	.selectSWIM(shared_swim),
	._cpuUDS(shared_uds_n),
	._cpuLDS(shared_lds_n),
	.cpuAddrRegHi(shared_addr[12:9]),
	.dataIn(shared_wdata),
	.dataOut(flpDataOut),
	.bus_ready(swimReady),
	.hdsel(pb030_enable ? pb030_floppy_head : flp_hdsel),
	.drvsel(flp_drvsel),
	.pb030_drive_select(pb030_enable),
	.disconnect_internal(status_floppy_disconnected),

	.img_mounted({img_mounted[VD_FLOPPY_EXT], img_mounted[VD_FLOPPY_INT]}),
	.img_size(img_size),
	// Each drive samples the host's read-only flag at its own mount.
	.img_readonly(img_readonly),
	.floppy_write(status[50]),
	.sd_lba_int(sd_lba[VD_FLOPPY_INT]),
	.sd_lba_ext(sd_lba[VD_FLOPPY_EXT]),
	.sd_rd(flp_sd_rd),
	.sd_wr(flp_sd_wr),
	.sd_ack({sd_ack[VD_FLOPPY_EXT], sd_ack[VD_FLOPPY_INT]}),
	.sd_buff_addr(sd_buff_addr[7:0]),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din_int(sd_buff_din[VD_FLOPPY_INT]),
	.sd_buff_din_ext(sd_buff_din[VD_FLOPPY_EXT]),
	.sd_buff_wr(sd_buff_wr),

	.load_addr(flp_load_addr),
	.load_data(flp_load_data),
	.load_req_int(flp_load_req_int),
	.load_req_ext(flp_load_req_ext),
	.load_ack_int(flp_load_ack_int),
	.load_ack_ext(flp_load_ack_ext),
	.fetch_addr(flp_fetch_addr),
	.fetch_req_int(flp_fetch_req_int),
	.fetch_req_ext(flp_fetch_req_ext),
	.fetch_ack_int(flp_fetch_ack_int),
	.fetch_ack_ext(flp_fetch_ack_ext),
	.fetch_data(sdram_out),

	.motor(flp_motor),
	.busy(flp_busy)
`ifdef PORTABLE_FLOPPY_TRACE
	, .trace_drive(floppy_trace_drive), .trace_cstin_read(floppy_trace_cstin)
`endif
);

`ifdef PORTABLE_CPU_SAMPLER
portable_pc_trace pc_trace (
	.clk(clk_sys), .reset(!pll_locked), .cpu_running(_cpuReset),
	.as_n(_cpuAS), .rw(_cpuRW), .fc(cpuFC), .addr({cpuAddr[23:1], 1'b0}),
	.din(dataControllerDataOut), .dout(cpuDataOut), .ipl_n(_cpuIPL),
	.tx(pc_trace_tx)
);
`undef PORTABLE_CPU_SAMPLER
`endif

`ifdef PORTABLE_FLOPPY_TRACE
portable_floppy_trace floppy_trace (
	.clk(clk_sys), .reset(!pll_locked), .cpu_running(_cpuReset),
	.bus_ack(!_cpuDTACK), .cpu_read(_cpuRW), .cpu_fc(cpuFC),
	.cpu_addr({cpuAddr[23:1], 1'b0}), .cpu_data(dataControllerDataOut),
	.swim_read(swimReady && _cpuRW), .cstin_read(floppy_trace_cstin),
	.drive(floppy_trace_drive), .trap(floppy_trace_event), .d0(floppy_trace_d0),
	.mount(img_mounted[6:0]), .image_size(img_size[31:0]), .tx(floppy_trace_tx)
);
`endif

// word written into SDRAM when dskLoadWrEn is high (held for the grant)
wire [15:0] slot3_wr_data = flp_load_data;
wire  [1:0] slot3_wr_ds   = 2'b11;

//////////////////////// DOWNLOADING ///////////////////////////

// include ROM download helper
wire dio_download;
wire [23:0] dio_addr = ioctl_addr[24:1];
wire [15:0] dio_index;

wire firmware_loading, pb030_rom_write, pb030_pmu_write, pb030_niagara;
wire [18:0] pb030_rom_word_addr;
wire [12:0] pb030_pmu_byte_addr;
wire portable_rom_write;
`ifdef MAC_POWERBOOK_160
assign portable_rom_write = 0;
assign pmu_rom_wr = 0;
assign pb030_niagara = 1;
assign pb030_rom_word_addr = ioctl_addr[19:1];
assign pb030_pmu_byte_addr = ioctl_addr[12:0];
mac_raw_firmware firmware (
	.clk(clk_sys), .download(dio_download), .index(dio_index), .pb100(1'b0),
	.write_word(ioctl_write), .byte_addr(ioctl_addr), .loading(firmware_loading),
	.rom_write(pb030_rom_write), .pmu_write(pb030_pmu_write),
	.system_ready(system_ready), .pmu_ready(pmu_ready)
);
`else
assign pb030_rom_write = 0;
assign pb030_niagara = 0;
assign pb030_rom_word_addr = 0;
mac_raw_firmware #(.PORTABLE(1)) firmware (
	.clk(clk_sys), .download(dio_download), .index(dio_index), .pb100(status_model),
	.write_word(ioctl_write), .byte_addr(ioctl_addr), .loading(firmware_loading),
	.rom_write(portable_rom_write), .pmu_write(pmu_rom_wr),
	.system_ready(system_ready), .pmu_ready(pmu_ready)
);
`endif

// word address within the ROM region: slot number, then word offset
wire [20:0] dio_rom_addr  = {1'b0, dio_index[7:6], dio_addr[17:0]};
wire [20:0] rom_read_addr = {1'b0, romSlot,        memoryAddr[18:1]};

always @(posedge clk_sys)
	pmu_reset <= ~pll_locked || status[0] || buttons[1] || RESET || !firmware_ready ||
	             pram_clr_pending || pram_clearing;

// ROM slots are 512KB apart in the ROM region (rtl/sdram_map.vh)
reg [20:0] dio_a;
reg [15:0] dio_data;
reg        dio_write;
reg        old_cyc = 0;   // module scope, not a static local with an initializer

always @(posedge clk_sys) begin
	if(pb030_rom_write || portable_rom_write) begin
		dio_data <= {ioctl_data[7:0], ioctl_data[15:8]};
		dio_a <= pb030_rom_write ? {1'b1, pb030_niagara, pb030_rom_word_addr} : dio_rom_addr;
		ioctl_wait <= 1;
	end

	old_cyc <= dioBusControl;
	if(~dioBusControl) dio_write <= ioctl_wait;
	if(old_cyc & ~dioBusControl & dio_write) ioctl_wait <= 0;
end


// sdram used for ram/rom maps directly into 68k address space
wire download_cycle = firmware_loading && dioBusControl;

////////////////////////// SDRAM /////////////////////////////////

// region bases from rtl/sdram_map.vh
wire dsk_cycle = dskLoadWrEn || dskLoadRdEn;
wire pb030_slot_req, pb030_slot_read;
wire [24:0] pb030_slot_addr;
wire [15:0] pb030_slot_wdata;
wire [1:0] pb030_slot_bytes;
wire vsc_slot_request, vsc_slot_done;
wire [15:0] vsc_slot_rdata;
`ifdef MAC_NIAGARA_VIDEO
reg [2:0] vsc_monitor_setting = 0;
always @(posedge clk_sys) if (!n_reset) vsc_monitor_setting <= status[45:43];
assign vsc_monitor_pending = pb030_model_niagara && status[45:43] != vsc_monitor_setting;
assign pb030_monitor = pb030_model_niagara && vsc_monitor_setting <= 6 ? vsc_monitor_setting : 3'd0;
assign vsc_slot_request = pb030_slot_req && pb030_slot_addr[24:18] == 7'h38;
pb030_vsc_scanout vsc_scanout (
	.clk(clk_sys), .mem_clk(clk_mem), .reset_n(pll_locked), .guest_reset_n(pb030_cpu_reset_n),
	.slot_req(vsc_slot_request), .slot_read(pb030_slot_read), .slot_addr(pb030_slot_addr[17:0]),
	.slot_wdata(pb030_slot_wdata), .slot_bytes(pb030_slot_bytes), .slot_done(vsc_slot_done),
	.slot_rdata(vsc_slot_rdata), .timing(vsc_timing), .vblank_toggle(vsc_vblank_toggle),
	.display_on(vsc_active), .pixel_ce(vsc_ce), .hs(vsc_hs), .vs(vsc_vs), .de(vsc_de),
	.pixel_valid(vsc_pixel_valid), .portrait(vsc_portrait), .pixel_index(vsc_pixel_index),
	.ddr_addr(DDRAM_ADDR), .ddr_burst(DDRAM_BURSTCNT), .ddr_din(DDRAM_DIN), .ddr_be(DDRAM_BE),
	.ddr_rd(DDRAM_RD), .ddr_we(DDRAM_WE), .ddr_busy(DDRAM_BUSY),
	.ddr_valid(DDRAM_DOUT_READY), .ddr_dout(DDRAM_DOUT)
);
`else
assign pb030_monitor = 0;
assign vsc_monitor_pending = 0;
assign {vsc_slot_request, vsc_slot_done, vsc_slot_rdata} = 0;
`endif
reg pb030_slot_granted = 0;
always @(posedge clk_sys) begin
	if (clk8_en_p) pb030_slot_granted <= pb030_enable && !cpu_mem_slot && pb030_slot_req && !vsc_slot_request;
end
wire pb030_slot_done = vsc_slot_done || (pb030_slot_granted && clk8_en_p);

wire [24:0] sdram_addr = download_cycle ? (`SDRAM_ROM_BASE  + dio_a[20:0])       :
                         pb030_slot_granted ? pb030_slot_addr                  :
                         ~_romOE        ? (`SDRAM_ROM_BASE  + rom_read_addr)     :
                         dsk_cycle      ? (`SDRAM_DISK_BASE + memoryAddr[22:1])  :
                                          (`SDRAM_RAM_BASE  + memoryAddr[23:1]);

wire [15:0] sdram_din  = download_cycle ? dio_data  : pb030_slot_granted ? pb030_slot_wdata :
                         dskLoadWrEn ? slot3_wr_data : memoryDataOut;
wire  [1:0] sdram_ds   = download_cycle ? 2'b11 : pb030_slot_granted ? pb030_slot_bytes :
                         dskLoadWrEn ? slot3_wr_ds : { !_memoryUDS, !_memoryLDS };
wire        sdram_we   = download_cycle ? dio_write : pb030_slot_granted ? !pb030_slot_read :
                         dskLoadWrEn || !_ramWE;
wire        sdram_oe   = download_cycle ? 1'b0 : pb030_slot_granted ? pb030_slot_read :
                         (!_ramOE || !_romOE || dskLoadRdEn);

wire [15:0] sdram_out;

wire pb030_pram_ready, pb030_pram_restart, pb030_pram_we, pb030_pram_dirty;
wire [7:0] pb030_pram_wa, pb030_pram_wd, pb030_pram_ra, pb030_pram_rd;
`ifdef MAC_POWERBOOK_030
se30_pram #(.BACKSTOP(7_833_600)) pb030_pram (
	.clk(clk_sys), .reset(!pll_locked), .osd_open(OSD_STATUS), .wipe(status[42]),
	.running(n_reset), .pending(pb030_pram_pending),
	.img_mounted(img_mounted[VD_PRAM]), .img_present(img_size != 0),
	.sd_rd(pb030_pram_sd_rd), .sd_wr(pb030_pram_sd_wr), .sd_ack(sd_ack[VD_PRAM]),
	.sd_buff_addr(sd_buff_addr[7:0]), .sd_buff_dout(sd_buff_dout), .sd_buff_wr(sd_buff_wr),
	.sd_buff_din(pb030_pram_din), .h_we(pb030_pram_we), .h_addr(pb030_pram_wa),
	.h_wdata(pb030_pram_wd), .h_raddr(pb030_pram_ra), .h_rdata(pb030_pram_rd),
	.pram_wr(pb030_pram_dirty), .ready(pb030_pram_ready), .restart(pb030_pram_restart), .dbg()
);
`else
assign {pb030_pram_sd_rd, pb030_pram_sd_wr, pb030_pram_pending, pb030_pram_din} = 0;
`endif

wire pb030_cpu_clk, pb030_kernel_clk, pb030_cpu_clock_locked;
`ifdef MAC_POWERBOOK_030
// Bender's 68030 runs at a real 33 MHz. The TG68K stays at 25 and is paced.
`ifdef PB030_MC68030
localparam PB030_CLOCK_33 = 1;
`else
localparam PB030_CLOCK_33 = 0;
`endif
pll_pb030 pb030_pll (
    .refclk(CLK_50M), .outclk(pb030_cpu_clk), .kernel_clk(pb030_kernel_clk),
    .locked(pb030_cpu_clock_locked)
);

`ifdef MAC_POWERBOOK_160
pb030_board #(
	`ifdef PORTABLE_DEBUG
	.BOOT_TRACE(1),
	`endif
	.WITH_FPU(PB160_FPU), .SPLIT_CLOCK(1), .CLOCK_33(PB030_CLOCK_33)
) powerbook (
	.trace_mode(status[47:46]),
`else
pb030_board powerbook (
	.trace_mode(2'd0),
`endif
	.clk(clk_sys), .cpu_clk(pb030_cpu_clk), .kernel_clk(pb030_kernel_clk), .phi1(clk16_en_p),
	.clock_id(pb030_model_clock), .ram_mb(pb030_model_ram), .fpu_present(pb030_model_fpu),
	.active_matrix(pb030_model_active_matrix),
	.niagara(pb030_model_niagara), .monitor(pb030_monitor),
	.vsc_video_clk(vsc_video_clk), .vsc_vblank_toggle(vsc_vblank_toggle),
	.vsc_timing(vsc_timing), .vsc_pixel_index(vsc_pixel_index), .vsc_rgb(vsc_rgb),
	.reset_n(pb030_enable && pb030_cpu_clock_locked && n_reset && firmware_ready && !firmware_loading &&
	         pb030_pram_ready && !pb030_pram_restart),
	.auto_power(status[21]), .pmu_wr(pb030_pmu_write), .pmu_write_bank(pb030_niagara),
	.pmu_addr(pb030_pmu_byte_addr), .pmu_word(ioctl_data), .timestamp(TIMESTAMP),
	.ps2_key(ps2_key_mac), .ps2_mouse(ps2_mouse), .mouse_speed(status[49:48]),
	.capslock(pb030_capslock), .cpu_reset_n(pb030_cpu_reset_n), .storage_reset_n(pb030_storage_reset),
	.floppy_head(pb030_floppy_head), .storage_active(pb030_storage_active),
	.storage_target(pb030_storage_target), .storage_addr(pb030_storage_addr),
	.storage_read(pb030_storage_read), .storage_wdata(pb030_storage_wdata),
	.storage_rdata(dataControllerDataOut[15:8]), .storage_ready(pb030_storage_ready),
	.scsi_irq(pb030_scsi_irq), .scc_irq(pb030_scc_irq),
	.slot_req(pb030_slot_req), .slot_read(pb030_slot_read), .slot_addr(pb030_slot_addr),
	.slot_wdata(pb030_slot_wdata), .slot_bytes(pb030_slot_bytes), .slot_done(pb030_slot_done), .slot_rdata(vsc_slot_done ? vsc_slot_rdata : sdram_out),
	.pram_we(pb030_pram_we), .pram_write_addr(pb030_pram_wa), .pram_write_data(pb030_pram_wd),
	.pram_read_addr(pb030_pram_ra), .pram_read_data(pb030_pram_rd), .pram_dirty(pb030_pram_dirty),
	.mono_select(jaws_lcd_select), .mono_addr(jaws_lcd_addr), .mono_wdata(jaws_lcd_wdata),
	.mono_bytes(jaws_lcd_bytes), .mono_read(jaws_lcd_read), .mono_blank(jaws_lcd_blank),
	.mono_rdata(vramDataOut), .mono_hs(mono_hs), .mono_vs(mono_vs), .mono_vblank_n(mono_vblank_n),
	.mono_de(mono_de), .mono_pixel(mono_pixel),
	.hsync(pb030_hs), .vsync(pb030_vs), .vblank_n(pb030_vblank_n), .de(pb030_de), .luma(pb030_luma),
	.audio_l(pb030_audio_l), .audio_r(pb030_audio_r)
);
`else
assign {pb030_slot_req, pb030_slot_read, pb030_slot_addr, pb030_slot_wdata, pb030_slot_bytes} = 0;
assign {vsc_timing, vsc_rgb, pb030_cpu_reset_n, pb030_storage_reset, pb030_capslock} = 0;
assign {pb030_storage_active, pb030_storage_target, pb030_storage_addr,
        pb030_storage_read, pb030_storage_wdata, pb030_floppy_head} = 0;
assign {jaws_lcd_select, jaws_lcd_addr, jaws_lcd_wdata, jaws_lcd_bytes, jaws_lcd_read, jaws_lcd_blank} = 0;
assign {pb030_vblank_n, pb030_de, pb030_hs, pb030_vs, pb030_luma, pb030_audio_l, pb030_audio_r} = 0;
`endif

assign SDRAM_CKE = 1;

sdram sdram
(
	// system interface
	.init           ( !pll_locked              ),
	.clk_64         ( clk_mem                  ),
	.clk_8          ( clk8                     ),

	.sd_clk         ( SDRAM_CLK                ),
	.sd_data        ( SDRAM_DQ                 ),
	.sd_addr        ( SDRAM_A                  ),
	.sd_dqm         ( {SDRAM_DQMH, SDRAM_DQML} ),
	.sd_cs          ( SDRAM_nCS                ),
	.sd_ba          ( SDRAM_BA                 ),
	.sd_we          ( SDRAM_nWE                ),
	.sd_ras         ( SDRAM_nRAS               ),
	.sd_cas         ( SDRAM_nCAS               ),

	// cpu/chipset interface
	// Region layout is rtl/sdram_map.vh; boot ROMs live at word $400000.
	.din            ( sdram_din                ),
	.addr           ( sdram_addr               ),
	.ds             ( sdram_ds                 ),
	.we             ( sdram_we                 ),
	.oe             ( sdram_oe                 ),
	.dout           ( sdram_out                )
);

endmodule

`ifdef MAC_NIAGARA_VIDEO
`undef MAC_NIAGARA_VIDEO
`endif
