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

module emu
(
	`include "sys/emu_ports.vh"
);

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;

`ifndef MAC_TV525
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = 0;
`endif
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
video_freak video_freak
(
	.*,
	.VGA_DE_IN(VGA_DE),
	.VGA_DE(),

	.ARX((!ar) ? 12'd8 : (ar - 1'd1)),
	.ARY((!ar) ? 12'd5 : 12'd0),
	.CROP_SIZE(0),
	.CROP_OFF(0),
	.SCALE(scale_mode)
);

`include "build_id.v" 
localparam CONF_STR = {
	"MacPortable;UART115200;",
	"S2,DSKIM*DC*,Floppy 1;",
	// No external drive during development (EXT_DRIVE(0) below):
	// "S3,DSKIM*DC*,Floppy 2;",
	// acts like a disk's write-protect tab. 
	// Sampled at insert; toggling it only affects the next mount
	"D3O9,Floppy Write Protect,Off,On;",
	"-;",
	"SC0,HDAIMGVHD,SCSI disk (ID 6);",
	"SC1,HDAIMGVHD,SCSI disk (ID 5);",
	// SCSI ID 3: data CDs and audio CDs alike. CUE/BIN/CHD/TOAST are
	// flattened host-side by Main_MiSTer's support/mac to 2048-byte sectors;
	// audio tracks are played by rtl/cd_audio.sv. The extension list must
	// match MacLC.sv's.
	"SC4,ISOTO*CUEBINCHD,CD-ROM (ID 3);",
	// Apple HD20 on the external floppy port, a hard disk image like SCSI
	"D3SC5,HDAIMGVHD,HD20;",
	"-;",
	// Model, CPU and Memory are sampled at reset; Speed applies live.
	// Model picks the Mac ROM: v1 (boot0.rom, Portable M5120 and backlit
	// M5126) or v2 (boot1.rom, the PowerBook 100's patched ROM). Memory is
	// the 1 MB on the board plus an expansion card, up to 9 MB (MAME offers
	// all but 3 MB); bits 1-4, where the Plus model list was.
	"OJ,Model,Portable,PowerBook 100;",
	"ODE,CPU,68000,68010,68020;",
	"O14,Memory,1MB,2MB,3MB,4MB,5MB,6MB,7MB,8MB,9MB;",
	"O5,Speed,16MHz,8MHz;",
	// The Portable has no power switch: after a PMU reset it waits for a key
	// press, as the real machine does. Automatic presses one for you.
	"OL,Power on,Key press,Automatic;",
	"-;",

	// Each page's items follow its header: with all pages expanded (` or
	// Select), Main lists items in CONF_STR order.
	"P1,Video;",
	"P1-;",
	`ifdef MAC_TV525
	"P1O1A1B,Deflicker,Strong,Mild,Off;",
	`endif
	"P1O78,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P1OBC,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",

	"P2,Advanced;",
	"P2-;",
	// the PMU's 128 PRAM bytes, kept across core loads (PRAM image block
	// below);
	"P2SC6,NVR,PRAM image;",
	// bit 20 has never been used: a momentary option on a bit an old saved
	// config left set would fire at every core load
	"P2RK,Clear PRAM and reset;",
	"P2-;",
	"P2OI,CD-ROM drive,Enabled,Disabled;",
	// index 0 = Full: `status` defaults to zero. Independent of the Mac's own
	// volume, as the drive's knob was
	"P2OFG,CD Volume,Full,3/4,1/2,Off;",
	"P2-;",
	// host mouse counts per Mac count: the Plus counts 180/inch, so cpi/180
	// is pixel-exact
	"P2OMP,Mouse Speed,8,1,2,3,4,5,6,7,9,10,11,12,13,14,15,16;",
	"P2-;",
	// bit 17, not the freed bit 6: a saved "Floppy Write On" left bit 6 set
	"P2OH,Swap Alt/Win keys,No,Yes;",
	"P2-;",
	// the programmer's switches on the Portable's left side (bits 28-29,
	// never used before)
	"P2RS,Reset switch;",
	"P2RT,Interrupt switch;",
	"-;",

	"h2-,Changes pending;",
	"R0,Apply and reset;",

	// Menu pages only regroup the items; every status bit is unchanged, so
	// saved settings carry over without a config version bump.
	"v,1;", // [optional] config version 0-99.
	        // If CONF_STR options are changed in incompatible way, then change version number too,
			// so all options will get default values on first start.
	"V,v",`BUILD_DATE
};

// 16 MHz, the Portable's own clock, is index 0 so it is the default
wire status_turbo = ~status[5];

// OSD Mouse Speed index -> host counts per Mac count
reg [4:0] mouse_div;
always @(*) begin
	case (status[25:22])
		4'd0:  mouse_div = 5'd8;   // default: pixel-exact for a ~1440 cpi mouse
		4'd1:  mouse_div = 5'd1;
		4'd2:  mouse_div = 5'd2;
		4'd3:  mouse_div = 5'd3;
		4'd4:  mouse_div = 5'd4;
		4'd5:  mouse_div = 5'd5;
		4'd6:  mouse_div = 5'd6;
		4'd7:  mouse_div = 5'd7;
		4'd8:  mouse_div = 5'd9;
		4'd9:  mouse_div = 5'd10;
		4'd10: mouse_div = 5'd11;
		4'd11: mouse_div = 5'd12;
		4'd12: mouse_div = 5'd13;
		4'd13: mouse_div = 5'd14;
		4'd14: mouse_div = 5'd15;
		4'd15: mouse_div = 5'd16;
	endcase
end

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

reg       status_model;  // 0 = v1 ROM, 1 = v2 ROM
reg [3:0] status_mem;    // Memory index: ramMB - 1
reg [1:0] status_cpu;
wire      pram_hold;   // a PRAM image load holds the Mac in reset
reg       n_reset = 0;
always @(posedge clk_sys) begin
	reg [15:0] rst_cnt;

	if (clk8_en_p) begin
		// various sources can reset the mac
		if(~pll_locked || status[0] || buttons[1] || RESET || ~_cpuReset_o || pram_hold) begin
			rst_cnt <= '1;
			n_reset <= 0;
		end
		else if(rst_cnt) begin
			rst_cnt    <= rst_cnt - 1'd1;
			status_mem <= status[4:1];
			status_model <= status[19];
			status_cpu <= status[14:13];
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

// SCSI targets: index 0/1 the disks at IDs 6/5, index 2 the CD-ROM at ID 3
// (the ncr5380's device order, not the hps_io slot order; see below)
localparam SCSI_DEVS   = 3;
localparam SCSI_CD_DEV = 2;
// VDNUM: slots 0/1 SCSI disks, 2/3 floppies, 4 CD-ROM, 5 the HD20,
// 6 the PRAM image. Slot 7 must stay empty: Main's mount notice uses
// bit 7 as the read-only flag (see MacLC.sv).
localparam VDNUM = 7;

// the status register is controlled by the on screen display (OSD)
wire [31:0] status;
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

// SCSI device index -> hps_io slot: 0 -> 0 (ID 6), 1 -> 1 (ID 5), 2 -> 4
// (CD-ROM, ID 3); slots 2/3 are the floppies
wire [31:0] scsi_sd_lba[SCSI_DEVS];
wire [15:0] scsi_sd_buff_din[SCSI_DEVS];
wire [SCSI_DEVS-1:0] scsi_sd_rd, scsi_sd_wr;
assign sd_lba[0] = scsi_sd_lba[0];
assign sd_lba[1] = scsi_sd_lba[1];
assign sd_lba[4] = scsi_sd_lba[SCSI_CD_DEV];
assign sd_buff_din[0] = scsi_sd_buff_din[0];
assign sd_buff_din[1] = scsi_sd_buff_din[1];
assign sd_buff_din[4] = scsi_sd_buff_din[SCSI_CD_DEV];

// slot 5, the HD20; rtl/dcd.v owns it outright
wire [31:0] dcd_sd_lba;
wire        dcd_sd_rd, dcd_sd_wr;
wire [15:0] dcd_sd_buff_din;
assign sd_lba[5]      = dcd_sd_lba;
assign sd_buff_din[5] = dcd_sd_buff_din;

// CD-ROM drive present; disabled (status[18]) makes the target never answer
wire cd_enable = ~status[18];

// slots 2/3 (sd_lba, sd_buff_din) are the floppies': rtl/portable_floppy.sv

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

wire [24:0] ioctl_addr;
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
	.source_rgb({24{pixelOut}}), .filter_mode(tv_filter_sync),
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
assign {VGA_R, VGA_G, VGA_B} = tv_rgb;
assign VGA_DE = tv_de;
assign VGA_VS = tv_vs;
assign VGA_HS = tv_hs;
assign VGA_F1 = tv_field;
`else
assign CLK_VIDEO = clk_sys;
assign CE_PIXEL  = 1'b1;

assign VGA_R  = {8{pixelOut}};
assign VGA_G  = {8{pixelOut}};
assign VGA_B  = {8{pixelOut}};
assign VGA_DE = vid_de;
assign VGA_VS = vsync;
assign VGA_HS = hsync;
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



// One machine, so the old model straps are constants. machineType 1 keeps
// the SE-side cpu_wait slots until they are reworked for the Portable. The Portable's floppy is a SWIM with an
// FDHD SuperDrive, which is the SE FDHD path (fdhd_swim.v).
wire       machineType = 1'b1;
wire       drive800k   = 1'b1;
wire       seFDHD      = 1'b1;
// boot0.rom: v1 ROM 96CA3846; boot1.rom: v2 ROM 96645F9C; boot2.rom: PMU
wire [1:0] romSlot     = {1'b0, status_model};

/////////////////////////////  PRAM image  /////////////////////////////
// PRAM persistence, after MacLC.sv. The Portable keeps its 128 PRAM bytes
// in the Power Manager's RAM, and sector 0 of a .NVR image on slot 6 holds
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

localparam VD_PRAM = 6;

wire       pram_ack = sd_ack[VD_PRAM];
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
assign     sd_buff_din[VD_PRAM] = {pram_rd_hi, pram_rd_lo};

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
wire       pram_mount = img_mounted[VD_PRAM] && !old_pmnt;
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
	old_pmnt <= img_mounted[VD_PRAM];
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
// Model, CPU and Memory wait for reset; bit 2 shows "Changes pending" until
// the reset latches them, or loads a PRAM image mounted from the OSD.
// Speed, CD and the other options apply live.
wire osd_pending = (status[19]    != status_model) |
                   (status[14:13] != status_cpu)   |
                   (status[4:1]   != status_mem)   |
                   pram_mount_deferred;

// bit 3: the SWIM path is read-only and has no HD20, so Floppy Write
// Protect and HD20 stay greyed out
assign status_menumask = {12'd0, 1'b1, osd_pending, 2'b00};
			  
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
assign UART_TXD = serialOut;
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
wire clk8_en_p, clk8_en_n;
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
wire       iack4 = cpuFC == 3'b111 && !_cpuAS && cpuAddr[3:1] == 3'd4;
always @(posedge clk_sys) begin
	old_reset_sw     <= status[28];
	old_interrupt_sw <= status[29];
	if (status[28] && !old_reset_sw) reset_switch_count <= 22'd3_133_440;
	else if (reset_switch_count) reset_switch_count <= reset_switch_count - 1'd1;
	reset_switch <= reset_switch_count != 0;
	if (status[29] && !old_interrupt_sw) interrupt_switch <= 1'b1;
	else if (iack4 || !_cpuReset) interrupt_switch <= 1'b0;
end
wire [15:0] cpuDataOut;

// RAM/ROM
wire _romOE;
wire _ramOE, _ramWE;
wire _memoryUDS, _memoryLDS;
wire dioBusControl;
wire cpuBusControl;
wire [23:0] memoryAddr;
wire [15:0] memoryDataOut;
wire memoryLatch;

// peripherals
wire pixelOut, _vblank, _audio_vblank, vid_de, hsync, vsync;
wire [15:0] vramDataOut;
wire memoryOverlayOn, selectSCSI, selectSCC, selectIWM, selectVIA, selectRAM, selectROM, selectOverlayOff;
wire selectVRAM, selectASC, selectPDSID, selectNone;

// Installed RAM in megabytes. The OSD Memory option still offers the Plus
// sizes, so 1MB/4MB until it gets the Portable's 1-9MB choices.
// 1-9 MB; a stale index past 9MB counts as 9MB
wire [3:0] ramMB = (status_mem > 4'd8) ? 4'd9 : status_mem + 4'd1;
wire        scsi_bus_hold; // SCSI pseudo-DMA back-pressure, see ncr5380.sv
wire [15:0] dataControllerDataOut;

// audio
wire loadSound;
wire snd_advance;

// floppy disk image interface
wire dskReadAckInt;
wire [21:0] dskReadAddrInt;
wire dskReadAckExt;
wire [21:0] dskReadAddrExt;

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
wire        flp_hdsel, flp_drvsel;

// OSD Floppy Write Protect: every image mounts read-only
wire floppy_lock = status[9];

wire cpu_wait_hold;  // see cpu_wait below

// dtack generation in turbo mode
reg  turbo_dtack_en, cpuBusControl_d;
always @(posedge clk_sys) begin
	if (!_cpuReset) begin
		turbo_dtack_en <= 0;
	end
	else begin
		cpuBusControl_d <= cpuBusControl;
		if (_cpuAS) turbo_dtack_en <= 0;
		if (!_cpuAS & ((!cpuBusControl_d & cpuBusControl) | (!selectROM & !selectRAM))) turbo_dtack_en <= 1;
	end
end

// VPA: interrupt acknowledge (autovectors) and the VIA's synchronous cycles.
// The Plus took all of $E00000-$FFFFFF this way; on the Portable that range
// is every I/O device, so only the VIA keeps it. The real GLU clocks the VIA
// itself (VIA_CLOCK, CPU/20) and may not use VPA for it at all.
assign      _cpuVPA = (cpuFC == 3'b111) ? 1'b0 : ~selectVIA;
// SCSI back-pressure: scsi_bus_hold stretches a pseudo-DMA access the target
// cannot serve yet (see ncr5380.sv); bounded by the target's io-stall watchdog
assign      _cpuDTACK = ~(!_cpuAS && !selectVIA && cpuFC != 3'b111) | (status_turbo & !turbo_dtack_en) | scsi_bus_hold | cpu_wait_hold;

wire        cpu_en_p      = status_turbo ? clk16_en_p : clk8_en_p;
wire        cpu_en_n      = status_turbo ? clk16_en_n : clk8_en_n;

wire        is68000       = status_cpu == 0;

// Real Plus/SE wait states; 68000 at 8 MHz only
cpu_wait cpu_wait
(
	.clk         ( clk_sys                  ),
	.clk8_en_p   ( clk8_en_p                ),
	.authentic   ( !status_turbo && is68000 ),
	.machineType ( machineType              ),
	._audio_vblank ( _audio_vblank          ),
	.snd_advance ( snd_advance              ),
	._cpuAS      ( _cpuAS                   ),
	.selectRAM   ( selectRAM                ),
	.selectROM   ( selectROM                ),
	.selectSCSI  ( selectSCSI               ),
	.selectIWM   ( selectIWM                ),
	.selectSCC   ( selectSCC                ),
	.phase       (                          ),
	.display     (                          ),
	.hold        ( cpu_wait_hold            )
);
assign      _cpuReset_o   = is68000 ? fx68_reset_n : tg68_reset_n;
assign      _cpuRW        = is68000 ? fx68_rw : tg68_rw;
assign      _cpuAS        = is68000 ? fx68_as_n : tg68_as_n;
assign      _cpuUDS       = is68000 ? fx68_uds_n : tg68_uds_n;
assign      _cpuLDS       = is68000 ? fx68_lds_n : tg68_lds_n;
assign      E_falling     = is68000 ? fx68_E_falling : tg68_E_falling;
assign      E_rising      = is68000 ? fx68_E_rising : tg68_E_rising;
assign      _cpuVMA       = is68000 ? fx68_vma_n : tg68_vma_n;
assign      cpuFC[0]      = is68000 ? fx68_fc0 : tg68_fc0;
assign      cpuFC[1]      = is68000 ? fx68_fc1 : tg68_fc1;
assign      cpuFC[2]      = is68000 ? fx68_fc2 : tg68_fc2;
assign      cpuAddr[23:1] = is68000 ? fx68_a : tg68_a[23:1];
assign      cpuDataOut    = is68000 ? fx68_dout : tg68_dout;

wire        fx68_rw;
wire        fx68_as_n;
wire        fx68_uds_n;
wire        fx68_lds_n;
wire        fx68_E_falling;
wire        fx68_E_rising;
wire        fx68_vma_n;
wire        fx68_fc0;
wire        fx68_fc1;
wire        fx68_fc2;
wire [15:0] fx68_dout;
wire [23:1] fx68_a;
wire        fx68_reset_n;

fx68k fx68k (
	.clk        ( clk_sys ),
	.extReset   ( !_cpuReset ),
	.pwrUp      ( !_cpuReset ),
	.enPhi1     ( cpu_en_p   ),
	.enPhi2     ( cpu_en_n   ),

	.eRWn       ( fx68_rw ),
	.ASn        ( fx68_as_n ),
	.LDSn       ( fx68_lds_n ),
	.UDSn       ( fx68_uds_n ),
	.E          ( ),
	.E_div      ( status_turbo ),
	.E_PosClkEn ( fx68_E_falling ),
	.E_NegClkEn ( fx68_E_rising ),
	.VMAn       ( fx68_vma_n ),
	.FC0        ( fx68_fc0 ),
	.FC1        ( fx68_fc1 ),
	.FC2        ( fx68_fc2 ),
	.BGn        ( ),
	.oRESETn    ( fx68_reset_n ),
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
	.oEdb       ( fx68_dout ),
	.eab        ( fx68_a )
);

wire        tg68_rw;
wire        tg68_as_n;
wire        tg68_uds_n;
wire        tg68_lds_n;
wire        tg68_E_rising;
wire        tg68_E_falling;
wire        tg68_vma_n;
wire        tg68_fc0;
wire        tg68_fc1;
wire        tg68_fc2;
wire [15:0] tg68_dout;
wire [31:0] tg68_a;
wire        tg68_reset_n;

tg68k tg68k (
	.clk        ( clk_sys      ),
	.reset      ( !_cpuReset ),
	.phi1       ( cpu_en_p  ),
	.phi2       ( cpu_en_n  ),
	.cpu        ( {status_cpu[1], |status_cpu} ),

	.dtack_n    ( _cpuDTACK  ),
	.rw_n       ( tg68_rw    ),
	.as_n       ( tg68_as_n  ),
	.uds_n      ( tg68_uds_n ),
	.lds_n      ( tg68_lds_n ),
	.fc         ( { tg68_fc2, tg68_fc1, tg68_fc0 } ),
	.reset_n    ( tg68_reset_n ),

	.E          (  ),
	.E_div      ( status_turbo ),
	.E_PosClkEn ( tg68_E_falling ),
	.E_NegClkEn ( tg68_E_rising  ),
	.vma_n      ( tg68_vma_n ),
	.vpa_n      ( _cpuVPA ),

	.br_n       ( 1'b1    ),
	.bg_n       (  ),
	.bgack_n    ( 1'b1 ),

	.ipl        ( _cpuIPL ),
	.berr       ( 1'b0 ),
	.din        ( dataControllerDataOut ),
	.dout       ( tg68_dout ),
	.addr       ( tg68_a )
);

portableVideo lcd (
	.clk(clk_sys),
	.selectVRAM(selectVRAM),
	.cpuAddr(cpuAddr[14:1]),
	.cpuDataIn(cpuDataOut),
	._cpuRW(_cpuRW), ._cpuUDS(_cpuUDS), ._cpuLDS(_cpuLDS),
	.cpuDataOut(vramDataOut),
	.dispBlank(pmu_disp_blank),
	.hsync(hsync), .vsync(vsync), ._vblank(_vblank), .de(vid_de),
	.pixelOut(pixelOut)
);

addrController_top ac0
(
	.clk(clk_sys),
	.clk8(clk8),
	.clk8_en_p(clk8_en_p),
	.clk8_en_n(clk8_en_n),
	.clk16_en_p(clk16_en_p),
	.clk16_en_n(clk16_en_n),
	.cpuAddr(cpuAddr), 
	._cpuUDS(_cpuUDS),
	._cpuLDS(_cpuLDS),
	._cpuRW(_cpuRW),
	._cpuAS(_cpuAS),
	.turbo(status_turbo),
	.ramMB(ramMB),
	.memoryAddr(memoryAddr),
	.memoryLatch(memoryLatch),
	._memoryUDS(_memoryUDS),
	._memoryLDS(_memoryLDS),
	._romOE(_romOE), 
	._ramOE(_ramOE), 
	._ramWE(_ramWE),
	.dioBusControl(dioBusControl),	
	.cpuBusControl(cpuBusControl),	
	.selectSCSI(selectSCSI),
	.selectSCC(selectSCC),
	.selectIWM(selectIWM),
	.selectVIA(selectVIA),
	.selectRAM(selectRAM),
	.selectROM(selectROM),
	.selectOverlayOff(selectOverlayOff),
	.selectVRAM(selectVRAM),
	.selectASC(selectASC),
	.selectPDSID(selectPDSID),
	.selectNone(selectNone),
	._audio_vblank(_audio_vblank),
	.memoryOverlayOn(memoryOverlayOn),

	.snd_alt(1'b0),
	.loadSound(loadSound),
	.snd_advance(snd_advance),

	.dskReadAddrInt(dskReadAddrInt),
	.dskReadAckInt(dskReadAckInt),
	.dskReadAddrExt(dskReadAddrExt),
	.dskReadAckExt(dskReadAckExt),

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
	.clk8_en_n(clk8_en_n),
	.clk16_en_n(clk16_en_n),
	.E_rising(E_rising),
	.E_falling(E_falling),
	.machineType(machineType),
	.turbo(status_turbo),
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
	._cpuUDS(_cpuUDS), 
	._cpuLDS(_cpuLDS), 
	._cpuRW(_cpuRW), 
	._cpuVMA(_cpuVMA),
	.cpuDataIn(cpuDataOut),
	.cpuDataOut(dataControllerDataOut), 	
	.scsi_bus_hold(scsi_bus_hold),
	.cpuAddrRegHi(cpuAddr[12:9]),
	.cpuAddrRegMid(cpuAddr[6:4]),  // for SCSI
	.cpuAddrRegLo(cpuAddr[2:1]),		
	.selectSCSI(selectSCSI),
	.selectSCC(selectSCC),
	.selectIWM(selectIWM),
	.selectVIA(selectVIA),
	.selectOverlayOff(selectOverlayOff),
	.selectVRAM(selectVRAM),
	.vramDataOut(vramDataOut),
	.selectASC(selectASC),
	.ascAddr(cpuAddr[15:1]),
	.selectPDSID(selectPDSID),
	.selectNone(selectNone),
	.cpuBusControl(cpuBusControl),
	.memoryDataOut(memoryDataOut),
	.memoryDataIn(sdram_do),
	.memoryLatch(memoryLatch),

	// peripherals
	.ps2_key(ps2_key_mac),
	.capslock(capslock),
	.ps2_mouse(ps2_mouse),
	.mouseDiv(mouse_div),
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
	._vblank(_vblank), 

	.memoryOverlayOn(memoryOverlayOn),

	.asc_l(asc_l),
	.asc_r(asc_r),
	.loadSound(loadSound),

	// floppy disk interface: the MacPlus IWM path stays built but idle
	// (seFDHD = 1); the SWIM and drives are rtl/portable_floppy.sv below
	.insertDisk(2'b00),
	.img800k(2'b00),
	.diskTags(2'b00),
	.drive800k(drive800k),
	.mediaSides(2'b00),
	.moof(2'b00),
	.seFDHD(seFDHD),
	.fdhdDataOut(flpDataOut),
	.hdsel(flp_hdsel),
	.drvsel(flp_drvsel),
	.diskEject(),
	.dskReadAddrInt(dskReadAddrInt),
	.dskReadAckInt(dskReadAckInt),
	.dskReadAddrExt(dskReadAddrExt),
	.dskReadAckExt(dskReadAckExt),
	.diskMotor(),
	.diskAct(),

	.writeProtect(2'b11),
	.dskWriteAddrInt(),
	.dskWriteDataInt(),
	.dskWriteDsInt(),
	.dskWriteReqInt(),
	.dskWriteAckInt(1'b0),
	.dskWriteAddrExt(),
	.dskWriteDataExt(),
	.dskWriteDsExt(),
	.dskWriteReqExt(),
	.dskWriteAckExt(1'b0),

	.dskCommitDoneInt(),
	.dskCommitAddrInt(),
	.dskCommitDoneExt(),
	.dskCommitAddrExt(),

	// block device interface for scsi disk
	.img_mounted({img_mounted[4], img_mounted[1:0]}),
	.img_size(img_size[40:9]),
	.cd_enable(cd_enable),
	.io_lba(scsi_sd_lba),
	.io_rd(scsi_sd_rd),
	.io_wr(scsi_sd_wr),
	.io_ack({sd_ack[4], sd_ack[1:0]}),

	.sd_buff_addr(sd_buff_addr[7:0]),
	.sd_buff_addr_hi(sd_buff_addr[12:8]),   // CD whole-frame bursts
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(scsi_sd_buff_din),
	.sd_buff_wr(sd_buff_wr),

	// CD-DA pair, mixed with the ASC stereo output above.
	.cd_snd_l(cd_snd_l),
	.cd_snd_r(cd_snd_r),

	// block device interface for the HD20 (slot 5)
	.dcd_sd_lba(dcd_sd_lba),
	.dcd_sd_rd(dcd_sd_rd),
	.dcd_sd_wr(dcd_sd_wr),
	.dcd_sd_ack(sd_ack[5]),
	.dcd_sd_buff_addr(sd_buff_addr[7:0]),
	.dcd_sd_buff_dout(sd_buff_dout),
	.dcd_sd_buff_din(dcd_sd_buff_din),
	.dcd_sd_buff_wr(sd_buff_wr),
	.dcd_img_mounted(img_mounted[5]),
	.dcd_img_size(img_size),
	.dcd_img_readonly(img_readonly)
);

// sd_rd/sd_wr are consumer outputs -> hps_io inputs; the SCSI, floppy and
// HD20 requests are combined into the full VDNUM vectors here.
wire [1:0] flp_sd_rd, flp_sd_wr;
assign sd_rd = {pram_sd_rd, dcd_sd_rd, scsi_sd_rd[SCSI_CD_DEV], flp_sd_rd, scsi_sd_rd[1:0]};
assign sd_wr = {pram_sd_wr, dcd_sd_wr, scsi_sd_wr[SCSI_CD_DEV], flp_sd_wr, scsi_sd_wr[1:0]};

// The SWIM, its FDHDs and their image chains, from the SE/30 core.  The
// external drive is left out during development (its OSD slot S3 too);
// EXT_DRIVE(1) puts it back.
portable_floppy #(.EXT_DRIVE(0)) flp
(
	.clk(clk_sys),
	.c16_en(clk16_en_p),
	.reset_n(pll_locked),     // power-up only: a reset keeps the disk in
	.mac_reset_n(_cpuReset),

	.selectSWIM(selectIWM),
	._cpuUDS(_cpuUDS),
	._cpuLDS(_cpuLDS),
	.cpuAddrRegHi(cpuAddr[12:9]),
	.dataIn(cpuDataOut),
	.dataOut(flpDataOut),
	.hdsel(flp_hdsel),
	.drvsel(flp_drvsel),

	.img_mounted(img_mounted[3:2]),
	.img_size(img_size),
	.img_readonly(img_readonly | floppy_lock),
	.sd_lba_int(sd_lba[2]),
	.sd_lba_ext(sd_lba[3]),
	.sd_rd(flp_sd_rd),
	.sd_wr(flp_sd_wr),
	.sd_ack(sd_ack[3:2]),
	.sd_buff_addr(sd_buff_addr[7:0]),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din_int(sd_buff_din[2]),
	.sd_buff_din_ext(sd_buff_din[3]),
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
);

// word written into SDRAM when dskLoadWrEn is high (held for the grant)
wire [15:0] slot3_wr_data = flp_load_data;
wire  [1:0] slot3_wr_ds   = 2'b11;

//////////////////////// DOWNLOADING ///////////////////////////

// include ROM download helper
wire dio_download;
wire [23:0] dio_addr = ioctl_addr[24:1];
wire  [7:0] dio_index;

// word address within the ROM region: slot number, then word offset
wire [20:0] dio_rom_addr  = {1'b0, dio_index[7:6], dio_addr[17:0]};
wire [20:0] rom_read_addr = {1'b0, romSlot,        memoryAddr[18:1]};

// PMU firmware (6K) as boot2.rom, ioctl index $80. The download still also
// lands in SDRAM ROM slot 2, which nothing reads. While it loads, and with
// no file at all, the PMU keeps the 68000 in reset.
wire pmu_rom_load = dio_download && dio_index == 8'h80;
assign pmu_rom_wr = ioctl_write && pmu_rom_load && ioctl_addr[24:13] == 12'd0;
always @(posedge clk_sys)
	pmu_reset <= ~pll_locked || status[0] || buttons[1] || RESET || pmu_rom_load ||
	             pram_clr_pending || pram_clearing;

// ROM slots are 512KB apart in the ROM region (rtl/sdram_map.vh)
reg [20:0] dio_a;
reg [15:0] dio_data;
reg        dio_write;
reg        old_cyc = 0;   // module scope, not a static local with an initializer

always @(posedge clk_sys) begin
	if(ioctl_write) begin
		dio_data <= {ioctl_data[7:0], ioctl_data[15:8]};
		dio_a <= dio_rom_addr;
		ioctl_wait <= 1;
	end

	old_cyc <= dioBusControl;
	if(~dioBusControl) dio_write <= ioctl_wait;
	if(old_cyc & ~dioBusControl & dio_write) ioctl_wait <= 0;
end


// sdram used for ram/rom maps directly into 68k address space
wire download_cycle = dio_download && dioBusControl;

////////////////////////// SDRAM /////////////////////////////////

// region bases from rtl/sdram_map.vh
wire dsk_cycle = dskReadAckInt || dskReadAckExt || dskLoadWrEn || dskLoadRdEn;

wire [24:0] sdram_addr = download_cycle ? (`SDRAM_ROM_BASE  + dio_a[20:0])       :
                         ~_romOE        ? (`SDRAM_ROM_BASE  + rom_read_addr)     :
                         dsk_cycle      ? (`SDRAM_DISK_BASE + memoryAddr[22:1])  :
                                          (`SDRAM_RAM_BASE  + memoryAddr[23:1]);

wire [15:0] sdram_din  = download_cycle ? dio_data  : dskLoadWrEn ? slot3_wr_data : memoryDataOut;
wire  [1:0] sdram_ds   = download_cycle ? 2'b11     : dskLoadWrEn ? slot3_wr_ds    : { !_memoryUDS, !_memoryLDS };
wire        sdram_we   = download_cycle ? dio_write : dskLoadWrEn ? 1'b1           : !_ramWE;
wire        sdram_oe   = download_cycle ? 1'b0                  : (!_ramOE || !_romOE || dskReadAckInt || dskReadAckExt || dskLoadRdEn);
wire [15:0] sdram_do   = download_cycle ? 16'hffff : (dskReadAckInt || dskReadAckExt) ? extra_rom_data_demux : sdram_out;

// during rom/disk download ffff is returned so the screen is black during download
// "extra rom" is used to hold the disk image. It's expected to be byte wide and
// we thus need to properly demultiplex the word returned from sdram in that case
wire [15:0] extra_rom_data_demux = memoryAddr[0]? {sdram_out[7:0],sdram_out[7:0]}:{sdram_out[15:8],sdram_out[15:8]};
wire [15:0] sdram_out;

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
