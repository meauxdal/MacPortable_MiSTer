// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps

module tb_pb030_vsc;
    reg clk = 0, mem_clk = 0;
    always #16 clk = !clk;
    always #8 mem_clk = !mem_clk;
    reg reset_n = 0, guest_reset_n = 0;
    reg write_reg = 0, read_reg = 0;
    reg [1:0] page = 0;
    reg [7:0] addr = 0, data_in = 0;
    reg [2:0] monitor = 6;
    wire [7:0] data_out, pixel_index;
    wire [82:0] timing;
    wire [23:0] pixel_rgb;
    wire irq, vblank_toggle, display_on, pixel_ce, hs, vs, de, pixel_valid;
    reg slot_req = 0, slot_read = 0;
    reg [17:0] slot_addr = 0;
    reg [15:0] slot_wdata = 0;
    reg [1:0] slot_bytes = 0;
    wire slot_done;
    wire [15:0] slot_rdata;
    wire [28:0] ddr_addr;
    wire [7:0] ddr_burst, ddr_be;
    wire [63:0] ddr_din;
    wire ddr_rd, ddr_we;
    reg ddr_valid = 0;
    reg [63:0] ddr_dout;

    pb030_vsc_regs regs (
        .clk(clk), .reset_n(guest_reset_n), .write_reg(write_reg), .read_reg(read_reg),
        .page(page), .addr(addr), .data_in(data_in), .data_out(data_out), .monitor(monitor),
        .vblank_toggle(vblank_toggle), .irq(irq), .timing(timing), .video_clk(mem_clk),
        .pixel_index(pixel_index), .pixel_rgb(pixel_rgb)
    );
    pb030_vsc_scanout scanout (.*, .portrait());

    localparam [28:0] BASE = 29'h43c0000;
    reg [15:0] beat_addr;
    reg [7:0] remaining = 0, gap = 0;
    reg [3:0] wait_cycle = 0;
    wire ddr_busy = remaining != 0 || wait_cycle < 3;
    reg [63:0] first_word = 64'h0201020102010201;
    integer fetches = 0, writes = 0, reads = 0;
    always @(posedge mem_clk) begin
        wait_cycle <= wait_cycle == 4 ? 0 : wait_cycle + 1'b1;
        ddr_valid <= 0;
        if ((ddr_rd || ddr_we) && !ddr_busy) begin
            if (ddr_addr < BASE || ddr_addr >= BASE + 65536 || ddr_burst == 0)
                $fatal(1, "invalid framebuffer transaction");
            if (ddr_we) begin
                if (ddr_addr != BASE || ddr_burst != 1) $fatal(1, "CPU write address");
                writes <= writes + 1;
                for (integer lane = 0; lane < 8; lane++)
                    if (ddr_be[lane]) first_word[lane*8 +: 8] <= ddr_din[lane*8 +: 8];
            end else begin
                if (ddr_burst == 1) reads <= reads + 1;
                else fetches <= fetches + 1;
                beat_addr <= ddr_addr[15:0];
                remaining <= ddr_burst;
                gap <= 5;
            end
        end
        if (remaining != 0) begin
            if (gap != 0) gap <= gap - 1'b1;
            else begin
                ddr_valid <= 1;
                ddr_dout <= beat_addr == 0 ? first_word :
                            beat_addr < 104 ? 64'h0201020102010201 : 64'h0102010201020102;
                beat_addr <= beat_addr + 1'b1;
                remaining <= remaining - 1'b1;
                gap <= {7'd0, beat_addr[0]};
            end
        end
    end

    task set_reg(input [1:0] space, input [7:0] offset, value);
        @(negedge clk);
        page = space;
        addr = offset;
        data_in = value;
        write_reg = 1;
        @(negedge clk);
        write_reg = 0;
    endtask

    task get_reg(input [1:0] space, input [7:0] offset, expected);
        @(negedge clk);
        page = space;
        addr = offset;
        read_reg = 1;
        #1;
        if (data_out !== expected)
            $fatal(1, "page %h register %h read %h expected %h", space, offset, data_out, expected);
        @(negedge clk);
        read_reg = 0;
    endtask

    task transfer(input do_read, input [17:0] address, input [1:0] mask, input [15:0] value);
        @(negedge clk);
        slot_read = do_read;
        slot_addr = address;
        slot_wdata = value;
        slot_bytes = mask;
        slot_req = 1;
        wait (slot_done);
        @(negedge clk);
        slot_req = 0;
    endtask

    task wait_vblank;
        reg before_vblank;
        before_vblank = vblank_toggle;
        wait (vblank_toggle != before_vblank);
        repeat (5) @(negedge clk);
    endtask

    task mode_timing(input [31:0] horizontal, input [63:0] vertical);
        for (integer i = 0; i < 4; i++) begin
            set_reg(0, 8'h40 + i*4, horizontal[31-i*8 -: 8]);
            set_reg(0, 8'h54 + i*4, vertical[63-i*16 -: 8]);
            set_reg(0, 8'h55 + i*4, vertical[55-i*16 -: 8]);
        end
    endtask

    integer x, y;
    reg [23:0] expected_rgb;
    initial begin
        repeat (8) @(negedge clk);
        reset_n = 1;
        guest_reset_n = 1;
        get_reg(0, 4, 8'h70);
        set_reg(0, 4, 4);
        get_reg(0, 4, 8'h24);
        set_reg(0, 4, 2);
        get_reg(0, 4, 8'h52);
        set_reg(0, 4, 1);
        get_reg(0, 4, 8'h21);
        monitor = 3;
        set_reg(0, 4, 4);
        get_reg(0, 4, 8'h14);
        set_reg(0, 4, 2);
        get_reg(0, 4, 8'h12);
        set_reg(0, 4, 1);
        get_reg(0, 4, 8'h61);
        monitor = 6;
        set_reg(0, 4, 0);

        transfer(0, 3, 2'b10, 16'h02ff);
        transfer(1, 3, 2'b11, 0);
        if (slot_rdata !== 16'h0202 || writes != 1 || reads != 1)
            $fatal(1, "CPU byte enables or endianness");
        set_reg(2, 8'h21, 1);
        set_reg(0, 8'h70, 8'h20);
        set_reg(0, 8'h70, 0);
        set_reg(2, 8'h12, 8'h40);
        set_reg(0, 8'h10, 8'h41);
        mode_timing(32'h04040c34, 64'h0100030027007002);
        set_reg(1, 0, 1);
        set_reg(1, 1, 8'h12);
        set_reg(1, 1, 8'h34);
        set_reg(1, 1, 8'h56);
        set_reg(1, 1, 8'hba);
        set_reg(1, 1, 8'hdc);
        set_reg(1, 1, 8'hfe);
        get_reg(1, 0, 3);
        set_reg(1, 0, 2);
        get_reg(1, 1, 8'hba);
        get_reg(1, 1, 8'hdc);
        get_reg(1, 1, 8'hfe);
        set_reg(0, 8'h10, 8'hdd);
        set_reg(0, 8'h14, 0);
        get_reg(2, 2, 8'hff);
        wait_vblank();
        get_reg(2, 2, 8'hbf);
        if (irq) $fatal(1, "masked VBL");
        set_reg(2, 8'h12, 8'hc0);
        set_reg(2, 8'h13, 8'h82);
        if (!irq) $fatal(1, "VBL IRQ");
        get_reg(2, 3, 8'h82);
        set_reg(0, 8'h14, 0);
        if (irq) $fatal(1, "VBL acknowledge");
        set_reg(0, 8'h10, 8'hfd);
        set_reg(0, 8'h08, 3);
        wait (display_on);

        x = 0;
        y = 0;
        while (y < 2) begin
            @(negedge mem_clk);
            if (pixel_ce) begin
                if (de) begin
                    expected_rgb = ((x[0] ^ y[0]) || (y == 0 && x == 6)) ? 24'hbadcfe : 24'h123456;
                    if (!pixel_valid || pixel_rgb !== expected_rgb || hs || vs)
                        $fatal(1, "pixel (%0d,%0d) RGB %h expected %h", x, y, pixel_rgb, expected_rgb);
                    x++;
                end else if (x != 0) begin
                    if (x != 832) $fatal(1, "active line width %0d", x);
                    y++;
                    x = 0;
                end
            end
        end
        if (fetches < 2) $fatal(1, "missing line fetch");
        monitor = 3;
        set_reg(0, 8'h10, 8'hdd);
        mode_timing(32'h03060728, 64'h0a0002002100e001);
        mode_timing(32'h03040732, 64'h0100020016005802);
        repeat (10) @(negedge mem_clk);
        if (!display_on || scanout.width != 800 || scanout.height != 600 || scanout.pixel_rate != 360000)
            $fatal(1, "SVGA selection from programmed timing");
        monitor = 5;
        set_reg(0, 8'h10, 8'hfd);
        mode_timing(32'h04050328, 64'h030003002a006603);
        repeat (10) @(negedge mem_clk);
        if (scanout.scanning || scanout.portrait != 2'b01)
            $fatal(1, "870-line portrait should reject 8 bpp in 512 KiB");
        set_reg(0, 8'h08, 2);
        repeat (10) @(negedge mem_clk);
        if (!scanout.scanning || scanout.stride != 320) $fatal(1, "4 bpp portrait");
        mode_timing(32'h04050328, 64'h1d00030044003203);
        set_reg(0, 8'h08, 3);
        repeat (10) @(negedge mem_clk);
        if (!scanout.scanning || scanout.portrait != 2'b10 || scanout.stride != 640)
            $fatal(1, "818-line portrait at 8 bpp");
        $display("PASS Niagara sense, CLUT, VBL, stalled DDRAM, 832x624 scanout, SVGA and portrait");
        $finish;
    end

    initial #22_000_000 $fatal(1, "Niagara video fixture timed out");
endmodule
