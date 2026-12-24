// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// The OSD's live Floppy Write option at both drives: off at power-up, held
// back while the Mac records, and never seen by the chain that saves what
// was recorded. The image's own read-only flag still protects a disk.
`timescale 1ns/1ns
module tb_floppy_write;
    reg clk = 0, floppy_write = 0;
    always #16 clk = !clk;

    portable_floppy #(.EXT_DRIVE(1)) dut (
        .clk(clk), .c16_en(1'b1), .reset_n(1'b0), .mac_reset_n(1'b0),
        .selectSWIM(1'b0), ._cpuUDS(1'b1), ._cpuLDS(1'b1),
        .cpuAddrRegHi(4'd0), .dataIn(16'd0), .hdsel(1'b0), .drvsel(1'b0),
        .pb030_drive_select(1'b1), .disconnect_internal(1'b0),
        .img_mounted(2'd0), .img_size(64'd0), .img_readonly(1'b0),
        .floppy_write(floppy_write), .sd_ack(2'd0), .sd_buff_addr(8'd0),
        .sd_buff_dout(16'd0), .sd_buff_wr(1'b0), .load_ack_int(1'b0),
        .load_ack_ext(1'b0), .fetch_ack_int(1'b0), .fetch_ack_ext(1'b0),
        .fetch_data(16'd0)
    );
    wire [1:0] protect = {dut.ext.fdhd_ext.wprot, dut.fdhd_int.wprot};
    wire [1:0] save = {dut.ext.flp2_decoder.write_ok && dut.ext.flp2_sdwriter.write_ok,
                       dut.flp_decoder.write_ok && dut.flp_sdwriter.write_ok};

    task check(input [1:0] want, input [255:0] what);
        begin
            @(negedge clk);
            if (protect !== want) $fatal(1, "%0s: /WRTPRT %b, not %b", what, protect, want);
        end
    endtask
    integer drive, i;
    initial begin
        force dut.flp_readonly = 0;
        force dut.flp2_readonly = 0;
        force dut.trk_we = 0;
        force dut.trk2_we = 0;
        repeat (4) check(2'b11, "power-up");
        floppy_write = 1;
        repeat (2) @(negedge clk);
        check(2'b00, "on");
        for (drive = 0; drive < 2; drive = drive + 1) begin
            // A change to Off while a drive records
            if (drive == 0) force dut.trk_we = 1; else force dut.trk2_we = 1;
            @(negedge clk);
            floppy_write = 0;
            repeat (100) check(2'b00, "recording");
            if (drive == 0) force dut.trk_we = 0; else force dut.trk2_we = 0;
            repeat (1000) check(2'b00, "just recorded");
            // Skip most of the half second.
            if (dut.quiet !== 1000) $fatal(1, "quiet for %0d clocks", dut.quiet);
            dut.quiet = 24'hffff00;
            for (i = 0; protect == 0 && i < 1000; i = i + 1) @(negedge clk);
            if (i != 256) $fatal(1, "off after %0d more clocks", i);
            check(2'b11, "off");
            if (save !== 2'b11) $fatal(1, "saving stopped with the option off");
            floppy_write = 1;
            repeat (2) @(negedge clk);
            check(2'b00, "on again");
        end
        force dut.flp_readonly = 1;
        check(2'b01, "read-only image");
        if (save !== 2'b10) $fatal(1, "read-only image saved");
        $display("PASS live Floppy Write, both drives");
        $finish;
    end
endmodule
