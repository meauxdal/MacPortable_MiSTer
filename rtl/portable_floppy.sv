// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// portable_floppy.sv - the Portable's SWIM and its two FDHD SuperDrives,
// taken whole from the SE/30 core (MacSE30_MiSTer_db0 @ a6ce1c2): se30_swim,
// se30_fdhd, and per drive the image chain se30_flp_loader (SD -> SDRAM),
// se30_flp_encoder (the head's cylinder -> track buffers), se30_flp_decoder
// (a recorded arc -> the image) and se30_flp_sdwriter (the image -> SD).
// Those files are unchanged copies; this wrapper only fits them to the
// Portable:
//
//   - The 68000 bus.  se30_swim takes one strobe per access, on a C16M
//     clock, and presents rdata combinationally with its side effects (FIFO
//     pop, latch writes) at the strobe.  The first c16_en of a data strobe
//     is that strobe; the value read there is held for the rest of the
//     access.  The byte comes from whichever lane is active (the Portable
//     reaches the SWIM at odd addresses, on LDS) and goes back on both.
//
//   - The memory.  The SE/30 gives the chain an SDRAM port of its own; the
//     Portable has the extra bus cycle's slot 3, a write channel and a read
//     channel per drive (addrController_top.v).  se30_flp_dkmux folds the
//     eight requesters onto one level req/ack port, and the adapter below
//     turns that into one slot-3 request at a time.  The internal drive's
//     image sits at word 0 of the disk region, the external one's at word
//     $200000 (rtl/sdram_map.vh: 4 MiB per drive); word address bit 21
//     picks the channel.
//
//   - SEL is VIA PB5 (HDSEL) here, as VIA1 PA5 is on the SE/30.
//
//   - The drive select.  The Portable ROM's .Sony enables both drives with
//     the SWIM's /ENBL1 and picks one with VIA PB4: clear for the internal
//     drive (drive 1), set for the external one (drive 2); /ENBL2 is
//     only for drive numbers above 3 and reaches no drive here.  With PB4
//     ignored the internal drive answered as drive 2 too, and the Finder
//     mounted its disk twice (MAME's macprtb has the same fault).
//
// Images: raw and DC42 400K, 800K, 720K and 1.44M, and MOOF (GCR and HD
// MFM, played and written back) up to the 4 MiB a drive has (loader cap).
// The se30_* files were brought up to MacSE30_MiSTer_db0 `test` @ a6ce1c2
// (MOOF, and the ISM flagging cell errors only once locked); the SWIM keeps
// its paced write-lock and read-clear timing, right for a 16 MHz 68000.

`timescale 1ns/1ps

// EXT_DRIVE=0 leaves the external connector empty for diagnostic simulations.
module portable_floppy #(
	parameter EXT_DRIVE = 0
) (
	input         clk,            // clk_sys, 2 x C16M
	input         c16_en,         // C16M
	input         reset_n,        // power-up (PLL lock): a reset keeps the disk
	input         mac_reset_n,    // the machine's reset

	// the SWIM on the 68000 bus
	input         selectSWIM,
	input         _cpuUDS,
	input         _cpuLDS,
	input   [3:0] cpuAddrRegHi,   // A12-A9
	input  [15:0] dataIn,
	output [15:0] dataOut,
	output        bus_ready,      // register access completed on C16M
	input         hdsel,          // VIA PB5: the drives' SEL
	input         drvsel,         // VIA PB4: 0 internal drive, 1 external
	input         pb030_drive_select, // use the SWIM's separate enables
	input         disconnect_internal,

	// hps_io block devices: [0] internal drive, [1] external
	input   [1:0] img_mounted,
	input  [63:0] img_size,
	input         img_readonly,
	input         floppy_write,   // the OSD's Floppy Write, live
	output [31:0] sd_lba_int,
	output [31:0] sd_lba_ext,
	output  [1:0] sd_rd,
	output  [1:0] sd_wr,
	input   [1:0] sd_ack,
	input   [7:0] sd_buff_addr,
	input  [15:0] sd_buff_dout,
	output [15:0] sd_buff_din_int,
	output [15:0] sd_buff_din_ext,
	input         sd_buff_wr,

	// SDRAM extra slot 3 (addrController_top.v): byte offsets in the region
	output [21:0] load_addr,
	output [15:0] load_data,
	output        load_req_int,
	output        load_req_ext,
	input         load_ack_int,
	input         load_ack_ext,
	output [21:0] fetch_addr,
	output        fetch_req_int,
	output        fetch_req_ext,
	input         fetch_ack_int,
	input         fetch_ack_ext,
	input  [15:0] fetch_data,     // valid with a fetch ack

	output  [1:0] motor,          // {ext, int}: the spindle runs
	output        busy            // an image loading or being written back
`ifdef PORTABLE_FLOPPY_TRACE
	, output [15:0] trace_drive
	, output        trace_cstin_read
`endif
);

	// ------------------------------------------------------------ the bus
	wire       acc = selectSWIM && (!_cpuUDS || !_cpuLDS);
	reg        acc_done;
	reg  [7:0] rd_q;
	wire [7:0] swim_rdata;
	wire       strobe = acc && !acc_done;
	wire [7:0] wbyte  = !_cpuLDS ? dataIn[7:0] : dataIn[15:8];
	wire [7:0] rbyte  = acc_done ? rd_q : swim_rdata;
	assign dataOut = {rbyte, rbyte};
	assign bus_ready = acc && acc_done;

	always @(posedge clk) begin
		if (!acc)
			acc_done <= 1'b0;
		else if (c16_en && !acc_done) begin
			acc_done <= 1'b1;
			rd_q     <= swim_rdata;
		end
	end

	// ------------------------------------------------------------ the SWIM and drives
	wire  [3:0] swim_ph, swim_ph_oe;
	wire        enbl1_n, enbl2_n, fdhd_sense, fdhd2_sense;
	wire        swim_wrdata, swim_wrreq_n;
	wire  [3:0] swim_ph_pin = (swim_ph_oe & swim_ph) | ~swim_ph_oe;
	wire        swim_sense  = fdhd_sense & fdhd2_sense;
	wire [15:0] fdhd_dbg, fdhd2_dbg;
`ifdef PORTABLE_FLOPPY_TRACE
	wire [47:0] swim_trace;
	wire trace_ism = swim_trace[47];
	assign trace_drive = {trace_ism, drvsel, hdsel, swim_ph_pin,
		                 enbl1_n, enbl2_n, fdhd_sense, swim_sense, disk_in,
		                 disk_eject, flp_loading, disconnect_internal, 1'b0};
	assign trace_cstin_read = {hdsel, swim_ph_pin[2:0]} == 4'h8 &&
		(trace_ism ? cpuAddrRegHi == 4'hF : !swim_trace[46] && swim_trace[45]);
`endif

	se30_swim swim (
		.clk(clk), .c16_en(c16_en), .reset_n(mac_reset_n),
		.sel(acc), .strobe(strobe), .rs(cpuAddrRegHi), .wdata(wbyte), .rdata(swim_rdata),
		.ph_out(swim_ph), .ph_oe(swim_ph_oe), .ph_in(swim_ph_pin),
		.enbl1_n(enbl1_n), .enbl2_n(enbl2_n), .sense(swim_sense),
		.wrdata(swim_wrdata), .wrreq_n(swim_wrreq_n), .hdsel(),
`ifdef PORTABLE_FLOPPY_TRACE
		.dbg(swim_trace),
`else
		.dbg(),
`endif
		.dbg_vread());

	// the internal drive's chain
	wire        disk_in, img_ds, img_800k, img_tags, img_mfm, img_hd, flp_readonly, flp_loading, disk_eject;
	wire  [6:0] disk_cyl, trk_cyl;
	wire        trk_valid, trk_side, trk_bit, trk_we, trk_wbit;
	wire [17:0] trk_addr, trk_cells, arc_start, arc_end;
	wire        arc_done, arc_side, arc_whole;
	wire        ld_req, ld_ack, en_req, en_ack, de_req, de_ack, wr_req, wr_ack;
	wire [23:0] ld_addr, en_addr, de_addr, wr_addr;
	wire [15:0] ld_wdata, en_rdata, de_wdata, wr_rdata;
	wire        enc_hold, enc_idle, dec_bit, ds_eff, flp_dc42, cm_done, cm_ready;
	wire [18:0] dec_addr;
	wire  [5:0] hdr_addr;
	wire [15:0] hdr_data;
	wire [13:0] flp_blks;
	wire [11:0] cm_blk;
	wire [22:0] moof_bytes, moof_period;
	wire [17:0] moof_cells;
	wire        sector_req, moof_req, moof_commit;
	wire [23:0] sector_addr, moof_addr;
	wire [15:0] sector_data, moof_data;
	wire [12:0] moof_lba;
	wire [31:0] flp_sd_lba, flp_wr_lba;
	wire        flp_sd_wr;
	wire        flp_wr_busy;

	// the external drive's
	wire        disk2_in, img2_ds, img2_800k, img2_tags, img2_mfm, img2_hd, flp2_readonly, flp2_loading, disk2_eject;
	wire  [6:0] disk2_cyl, trk2_cyl;
	wire        trk2_valid, trk2_side, trk2_bit, trk2_we, trk2_wbit;
	wire [17:0] trk2_addr, trk2_cells, arc2_start, arc2_end;
	wire        arc2_done, arc2_side, arc2_whole;
	wire        ld2_req, ld2_ack, en2_req, en2_ack, de2_req, de2_ack, wr2_req, wr2_ack;
	wire [23:0] ld2_addr, en2_addr, de2_addr, wr2_addr;
	wire [15:0] ld2_wdata, en2_rdata, de2_wdata, wr2_rdata;
	wire [31:0] flp2_sd_lba, flp2_wr_lba;
	wire        flp2_sd_wr;
	wire        flp2_wr_busy;

	// Each drive's /WRTPRT, which also gates its recording: the image is
	// read-only (latched at mount), or the OSD's Floppy Write is off.  A
	// change waits for half a second with nothing recorded, so that it never
	// cuts into a sector or a run of them.  The chain behind the drive looks
	// at the image's own flag only: what was recorded before a change to Off
	// still goes to the SD card.
	reg         write_on = 0;
	reg  [23:0] quiet = '1;
	always @(posedge clk) begin
		if (trk_we || (EXT_DRIVE && trk2_we)) quiet <= 0;
		else if (!(&quiet)) quiet <= quiet + 1'd1;
		else write_on <= floppy_write;
	end

	// Holding /ENBL high leaves SENSE pulled up, as at an empty connector.
	se30_fdhd fdhd_int (
		.clk(clk), .c16_en(c16_en), .reset_n(reset_n),
		.enbl_n((enbl1_n | (!pb030_drive_select && drvsel)) | disconnect_internal),
		.ph(swim_ph_pin), .sel(hdsel),
		.sense(fdhd_sense), .disk_in(disk_in), .eject(disk_eject),
		.cyl(disk_cyl), .trk_cyl(trk_cyl), .trk_valid(trk_valid), .trk_addr(trk_addr), .trk_side(trk_side), .trk_bit(trk_bit),
		.moof_cells(moof_cells), .moof_period(moof_period),
		.hd(img_hd), .wprot(flp_readonly || !write_on), .wrreq_n(swim_wrreq_n), .wrdata(swim_wrdata),
		.trk_we(trk_we), .trk_wbit(trk_wbit), .trk_cells(trk_cells),
		.arc_done(arc_done), .arc_side(arc_side), .arc_start(arc_start), .arc_end(arc_end), .arc_whole(arc_whole),
		.dbg(fdhd_dbg));

	se30_flp_loader flp_loader (
		.clk(clk), .reset_n(reset_n),
		.img_mounted(img_mounted[0]), .img_size(img_size), .img_readonly(img_readonly),
		.sd_lba(flp_sd_lba), .sd_rd(sd_rd[0]), .sd_ack(sd_ack[0]),
		.sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_wr(sd_buff_wr),
		.mem_req(ld_req), .mem_addr(ld_addr), .mem_wdata(ld_wdata), .mem_ack(ld_ack),
		.eject(disk_eject), .mac_reset_n(mac_reset_n),
		.disk_in(disk_in), .img_ds(img_ds), .img_800k(img_800k), .img_tags(img_tags),
		.img_mfm(img_mfm), .img_hd(img_hd),
		.moof_bytes(moof_bytes), .moof_period(moof_period),
		.readonly(flp_readonly), .loading(flp_loading),
		.hdr_addr(hdr_addr), .hdr_data(hdr_data), .is_dc42(flp_dc42), .file_blks(flp_blks),
		.dbg());

	se30_flp_encoder flp_encoder (
		.clk(clk), .reset_n(reset_n),
		.disk_in(disk_in), .img_ds(ds_eff), .img_tags(img_tags), .img_800k(img_800k),
		.img_mfm(img_mfm), .img_hd(img_hd),
		.cyl(disk_cyl), .trk_cyl(trk_cyl), .trk_valid(trk_valid),
		.trk_addr(trk_addr), .trk_side(trk_side), .trk_bit(trk_bit),
		.moof_bytes(moof_bytes), .moof_cells(moof_cells),
		.arc_done(arc_done), .moof_cancel(img_mounted[0] || flp_loading || flp_readonly),
		.moof_wr_req(moof_req), .moof_wr_addr(moof_addr), .moof_wr_data(moof_data), .moof_wr_ack(de_ack),
		.moof_commit(moof_commit), .moof_lba(moof_lba), .moof_ready(cm_ready),
		.trk_we(trk_we), .trk_wbit(trk_wbit), .hold(enc_hold), .dec_addr(dec_addr), .dec_bit(dec_bit), .enc_idle(enc_idle),
		.mem_req(en_req), .mem_addr(en_addr), .mem_rdata(en_rdata), .mem_ack(en_ack),
		.dbg());

	se30_flp_decoder flp_decoder (
		.clk(clk), .reset_n(reset_n),
		.disk_in(disk_in), .loading(flp_loading), .write_ok(!flp_readonly),
		.img_ds(img_ds), .img_800k(img_800k), .img_tags(img_tags), .img_mfm(img_mfm), .img_hd(img_hd), .ds_eff(ds_eff),
		.arc_done(arc_done && moof_bytes == 0), .arc_side(arc_side), .arc_start(arc_start), .arc_end(arc_end),
		.arc_whole(arc_whole), .trk_cells(trk_cells), .cyl(disk_cyl),
		.dec_addr(dec_addr), .dec_bit(dec_bit), .enc_idle(enc_idle), .hold(enc_hold),
		.mem_req(sector_req), .mem_addr(sector_addr), .mem_wdata(sector_data), .mem_ack(de_ack),
		.cm_done(cm_done), .cm_blk(cm_blk), .cm_ready(cm_ready),
		.dbg());

	se30_flp_sdwriter flp_sdwriter (
		.clk(clk), .reset_n(reset_n),
		.img_mounted(img_mounted[0]), .loading(flp_loading), .write_ok(!flp_readonly),
		.dc42(flp_dc42), .img_tags(img_tags), .img_800k(img_800k), .file_blks(flp_blks),
		.moof(moof_bytes != 0),
		.cm_done(moof_commit || cm_done), .cm_blk(moof_commit ? moof_lba : {1'b0, cm_blk}), .cm_ready(cm_ready),
		.flush_req(disk_eject),
		.hdr_addr(hdr_addr), .hdr_data(hdr_data),
		.mem_req(wr_req), .mem_addr(wr_addr), .mem_rdata(wr_rdata), .mem_ack(wr_ack),
		.sd_lba(flp_wr_lba), .sd_wr(flp_sd_wr), .sd_ack(sd_ack[0]),
		.sd_buff_addr(sd_buff_addr), .sd_buff_din(sd_buff_din_int),
		.busy(flp_wr_busy), .dbg());

	// the encoder's MOOF write-back and the decoder's sectors share de
	assign de_req   = moof_req || sector_req;
	assign de_addr  = moof_req ? moof_addr : sector_addr;
	assign de_wdata = moof_req ? moof_data : sector_data;

	assign sd_lba_int = flp_sd_wr ? flp_wr_lba : flp_sd_lba;
	assign sd_wr[0]   = flp_sd_wr;

	generate if (EXT_DRIVE) begin : ext
		wire        enc2_hold, enc2_idle, dec2_bit, ds2_eff, flp2_dc42, cm2_done, cm2_ready;
		wire [18:0] dec2_addr;
		wire  [5:0] hdr2_addr;
		wire [15:0] hdr2_data;
		wire [13:0] flp2_blks;
		wire [11:0] cm2_blk;
		wire [22:0] moof2_bytes, moof2_period;
		wire [17:0] moof2_cells;
		wire        sector2_req, moof2_req, moof2_commit;
		wire [23:0] sector2_addr, moof2_addr;
		wire [15:0] sector2_data, moof2_data;
		wire [12:0] moof2_lba;

		se30_fdhd fdhd_ext (
			.clk(clk), .c16_en(c16_en), .reset_n(reset_n),
			.enbl_n(pb030_drive_select ? enbl2_n : enbl1_n | ~drvsel), .ph(swim_ph_pin), .sel(hdsel),
			.sense(fdhd2_sense), .disk_in(disk2_in), .eject(disk2_eject),
			.cyl(disk2_cyl), .trk_cyl(trk2_cyl), .trk_valid(trk2_valid), .trk_addr(trk2_addr), .trk_side(trk2_side), .trk_bit(trk2_bit),
			.moof_cells(moof2_cells), .moof_period(moof2_period),
			.hd(img2_hd), .wprot(flp2_readonly || !write_on), .wrreq_n(swim_wrreq_n), .wrdata(swim_wrdata),
			.trk_we(trk2_we), .trk_wbit(trk2_wbit), .trk_cells(trk2_cells),
			.arc_done(arc2_done), .arc_side(arc2_side), .arc_start(arc2_start), .arc_end(arc2_end), .arc_whole(arc2_whole),
			.dbg(fdhd2_dbg));

		se30_flp_loader #(.BASE(24'h200000)) flp2_loader (
			.clk(clk), .reset_n(reset_n),
			.img_mounted(img_mounted[1]), .img_size(img_size), .img_readonly(img_readonly),
			.sd_lba(flp2_sd_lba), .sd_rd(sd_rd[1]), .sd_ack(sd_ack[1]),
			.sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_wr(sd_buff_wr),
			.mem_req(ld2_req), .mem_addr(ld2_addr), .mem_wdata(ld2_wdata), .mem_ack(ld2_ack),
			.eject(disk2_eject), .mac_reset_n(mac_reset_n),
			.disk_in(disk2_in), .img_ds(img2_ds), .img_800k(img2_800k), .img_tags(img2_tags),
			.img_mfm(img2_mfm), .img_hd(img2_hd),
			.moof_bytes(moof2_bytes), .moof_period(moof2_period),
			.readonly(flp2_readonly), .loading(flp2_loading),
			.hdr_addr(hdr2_addr), .hdr_data(hdr2_data), .is_dc42(flp2_dc42), .file_blks(flp2_blks),
			.dbg());

		se30_flp_encoder #(.BASE(24'h200000)) flp2_encoder (
			.clk(clk), .reset_n(reset_n),
			.disk_in(disk2_in), .img_ds(ds2_eff), .img_tags(img2_tags), .img_800k(img2_800k),
			.img_mfm(img2_mfm), .img_hd(img2_hd),
			.cyl(disk2_cyl), .trk_cyl(trk2_cyl), .trk_valid(trk2_valid),
			.trk_addr(trk2_addr), .trk_side(trk2_side), .trk_bit(trk2_bit),
			.moof_bytes(moof2_bytes), .moof_cells(moof2_cells),
			.arc_done(arc2_done), .moof_cancel(img_mounted[1] || flp2_loading || flp2_readonly),
			.moof_wr_req(moof2_req), .moof_wr_addr(moof2_addr), .moof_wr_data(moof2_data), .moof_wr_ack(de2_ack),
			.moof_commit(moof2_commit), .moof_lba(moof2_lba), .moof_ready(cm2_ready),
			.trk_we(trk2_we), .trk_wbit(trk2_wbit), .hold(enc2_hold), .dec_addr(dec2_addr), .dec_bit(dec2_bit), .enc_idle(enc2_idle),
			.mem_req(en2_req), .mem_addr(en2_addr), .mem_rdata(en2_rdata), .mem_ack(en2_ack),
			.dbg());

		se30_flp_decoder #(.BASE(24'h200000)) flp2_decoder (
			.clk(clk), .reset_n(reset_n),
			.disk_in(disk2_in), .loading(flp2_loading), .write_ok(!flp2_readonly),
			.img_ds(img2_ds), .img_800k(img2_800k), .img_tags(img2_tags), .img_mfm(img2_mfm), .img_hd(img2_hd), .ds_eff(ds2_eff),
			.arc_done(arc2_done && moof2_bytes == 0), .arc_side(arc2_side), .arc_start(arc2_start), .arc_end(arc2_end),
			.arc_whole(arc2_whole), .trk_cells(trk2_cells), .cyl(disk2_cyl),
			.dec_addr(dec2_addr), .dec_bit(dec2_bit), .enc_idle(enc2_idle), .hold(enc2_hold),
			.mem_req(sector2_req), .mem_addr(sector2_addr), .mem_wdata(sector2_data), .mem_ack(de2_ack),
			.cm_done(cm2_done), .cm_blk(cm2_blk), .cm_ready(cm2_ready),
			.dbg());

		se30_flp_sdwriter #(.BASE(24'h200000)) flp2_sdwriter (
			.clk(clk), .reset_n(reset_n),
			.img_mounted(img_mounted[1]), .loading(flp2_loading), .write_ok(!flp2_readonly),
			.dc42(flp2_dc42), .img_tags(img2_tags), .img_800k(img2_800k), .file_blks(flp2_blks),
			.moof(moof2_bytes != 0),
			.cm_done(moof2_commit || cm2_done), .cm_blk(moof2_commit ? moof2_lba : {1'b0, cm2_blk}), .cm_ready(cm2_ready),
			.flush_req(disk2_eject),
			.hdr_addr(hdr2_addr), .hdr_data(hdr2_data),
			.mem_req(wr2_req), .mem_addr(wr2_addr), .mem_rdata(wr2_rdata), .mem_ack(wr2_ack),
			.sd_lba(flp2_wr_lba), .sd_wr(flp2_sd_wr), .sd_ack(sd_ack[1]),
			.sd_buff_addr(sd_buff_addr), .sd_buff_din(sd_buff_din_ext),
			.busy(flp2_wr_busy), .dbg());

		assign de2_req   = moof2_req || sector2_req;
		assign de2_addr  = moof2_req ? moof2_addr : sector2_addr;
		assign de2_wdata = moof2_req ? moof2_data : sector2_data;
	end else begin : noext
		// an empty DB-19: RD reads the pull-up, the ROM's probes find no drive
		assign fdhd2_sense     = 1'b1;
		assign fdhd2_dbg       = 16'd0;
		assign flp2_sd_lba     = 32'd0;
		assign sd_rd[1]        = 1'b0;
		assign flp2_loading    = 1'b0;
		assign ld2_req = 1'b0; assign ld2_addr = 24'd0; assign ld2_wdata = 16'd0;
		assign en2_req = 1'b0; assign en2_addr = 24'd0;
		assign de2_req = 1'b0; assign de2_addr = 24'd0; assign de2_wdata = 16'd0;
		assign wr2_req = 1'b0; assign wr2_addr = 24'd0;
		assign flp2_wr_lba     = 32'd0;
		assign flp2_sd_wr      = 1'b0;
		assign flp2_wr_busy    = 1'b0;
		assign sd_buff_din_ext = 16'd0;
	end endgenerate

	assign sd_lba_ext = flp2_sd_wr ? flp2_wr_lba : flp2_sd_lba;
	assign sd_wr[1]   = flp2_sd_wr;

	assign motor = {fdhd2_dbg[15], fdhd_dbg[15]};
	assign busy  = flp_loading | flp2_loading | flp_wr_busy | flp2_wr_busy;

	// ------------------------------------------------------------ the memory
	wire        dk_req, dk_we;
	wire [23:0] dk_addr;
	wire [15:0] dk_wdata;
	reg  [15:0] dk_rdata;
	reg         dk_ack;

	se30_flp_dkmux flp_dkmux (
		.clk(clk), .reset_n(reset_n),
		.ld0_req(ld_req), .ld0_addr(ld_addr), .ld0_wdata(ld_wdata), .ld0_ack(ld_ack),
		.en0_req(en_req), .en0_addr(en_addr), .en0_rdata(en_rdata), .en0_ack(en_ack),
		.ld1_req(ld2_req), .ld1_addr(ld2_addr), .ld1_wdata(ld2_wdata), .ld1_ack(ld2_ack),
		.en1_req(en2_req), .en1_addr(en2_addr), .en1_rdata(en2_rdata), .en1_ack(en2_ack),
		.de0_req(de_req), .de0_addr(de_addr), .de0_wdata(de_wdata), .de0_ack(de_ack),
		.wr0_req(wr_req), .wr0_addr(wr_addr), .wr0_rdata(wr_rdata), .wr0_ack(wr_ack),
		.de1_req(de2_req), .de1_addr(de2_addr), .de1_wdata(de2_wdata), .de1_ack(de2_ack),
		.wr1_req(wr2_req), .wr1_addr(wr2_addr), .wr1_rdata(wr2_rdata), .wr1_ack(wr2_ack),
		.dk_req(dk_req), .dk_we(dk_we), .dk_addr(dk_addr), .dk_wdata(dk_wdata), .dk_rdata(dk_rdata), .dk_ack(dk_ack));

	// dk (level req, level ack held until req falls) -> one slot-3 request,
	// held with its address and data until the channel's one-clock ack
	reg        a_busy, a_we, a_ext;
	reg [21:0] a_addr;
	reg [15:0] a_wdata;
	wire       ch_ack = a_ext ? (a_we ? load_ack_ext : fetch_ack_ext)
	                          : (a_we ? load_ack_int : fetch_ack_int);

	always @(posedge clk or negedge reset_n) begin
		if (!reset_n) begin
			a_busy <= 1'b0;
			dk_ack <= 1'b0;
		end else begin
			if (!a_busy && dk_req && !dk_ack) begin
				a_busy  <= 1'b1;
				a_we    <= dk_we;
				a_ext   <= dk_addr[21];
				a_addr  <= {dk_addr[20:0], 1'b0};
				a_wdata <= dk_wdata;
			end else if (a_busy && ch_ack) begin
				a_busy <= 1'b0;
				dk_ack <= 1'b1;
				if (!a_we) dk_rdata <= fetch_data;
			end
			if (dk_ack && !dk_req) dk_ack <= 1'b0;
		end
	end

	assign load_addr     = a_addr;
	assign load_data     = a_wdata;
	assign fetch_addr    = a_addr;
	assign load_req_int  = a_busy &&  a_we && !a_ext;
	assign load_req_ext  = a_busy &&  a_we &&  a_ext;
	assign fetch_req_int = a_busy && !a_we && !a_ext;
	assign fetch_req_ext = a_busy && !a_we &&  a_ext;

endmodule
