// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps
`include "rtl/pb030_bus.vh"
`include "rtl/sdram_map.vh"

module tb_pb030_bus;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset_n = 0, cpu_reset_n = 0, cpu_as_n = 1, cpu_ds_n = 1, cpu_read = 1;
    reg [31:0] cpu_addr = 0, cpu_wdata = 0;
    reg [2:0] cpu_fc = 5;
    reg [1:0] cpu_size = 0;
    reg via_irq = 0, misc_irq = 0, scc_irq = 0;
    reg niagara = 0;
    wire [31:0] cpu_rdata, memory_data;
    wire [1:0] dsack_n, slot_bytes;
    wire berr, overlay, device_start, memory_done, slot_req, slot_read;
    wire [2:0] ipl_n;
    wire [3:0] target, byte_enable;
    wire [23:0] device_addr;
    wire [7:0] register_wdata;
    wire [24:0] slot_addr;
    wire [15:0] slot_wdata;
    reg slot_done = 0;
    integer slot_count = 0;
    wire ext_vram;
    wire [1:0] ext_page;
    wire memory = target == `PB030_ROM || target == `PB030_RAM || ext_vram;
    wire vsc = target == `PB030_EXT_REG;
    wire [7:0] vsc_rdata;
    wire [1:0] cpu_clock_id;
    wire power_cycle;
    integer power_cycles = 0;
    reg [2:0] model = 0;
    wire model_enabled, model_niagara, model_fpu, model_active_matrix;
    wire [1:0] model_clock;
    wire [3:0] model_ram;
    pb030_models models (
        .model(model), .enabled(model_enabled), .niagara(model_niagara), .fpu_present(model_fpu),
        .active_matrix(model_active_matrix), .clock_id(model_clock), .ram_mb(model_ram)
    );
    pb030_vsc_regs vsc_regs (
        .clk(clk), .reset_n(reset_n), .write_reg(device_start && vsc && !cpu_read),
        .read_reg(device_start && vsc && cpu_read), .page(ext_page), .monitor(3'd0),
        .vblank_toggle(1'b0), .irq(), .timing(), .video_clk(clk), .pixel_index(8'd0), .pixel_rgb(),
        .addr(device_addr[7:0]), .data_in(register_wdata), .data_out(vsc_rdata)
    );

    pb030_bus bus (
        .clk(clk), .reset_n(reset_n), .cpu_reset_n(cpu_reset_n),
        .cpu_phi(1'b1), .cpu_addr(cpu_addr), .cpu_as_n(cpu_as_n),
        .cpu_ds_n(cpu_ds_n), .cpu_read(cpu_read), .cpu_fc(cpu_fc), .cpu_size(cpu_size),
        .cpu_wdata(cpu_wdata), .cpu_rdata(cpu_rdata), .dsack_n(dsack_n), .berr(berr), .ipl_n(ipl_n),
        .via_irq(via_irq), .misc_irq(misc_irq), .scc_irq(scc_irq), .fpu_present(1'b0),
        .niagara(niagara),
        .ram_mb(niagara ? 4'd4 : 4'd2), .clock_id(niagara ? 2'd1 : 2'd0), .active_matrix(1'b0),
        .overlay(overlay), .power_cycle(power_cycle), .cpu_clock_id(cpu_clock_id),
        .target(target), .ext_vram(ext_vram), .ext_page(ext_page), .device_addr(device_addr),
        .device_start(device_start), .byte_enable(byte_enable), .register_wdata(register_wdata),
        .device_rdata(memory ? memory_data : vsc ? {4{vsc_rdata}} : 32'h5a5a5a5a),
        .device_done(memory ? memory_done : device_start), .device_error(1'b0)
    );
    pb030_memory bridge (
        .clk(clk), .reset_n(reset_n), .start(device_start && memory), .rom(target == `PB030_ROM),
        .niagara(niagara), .ext_vram(ext_vram), .read_cycle(cpu_read), .addr(device_addr), .byte_enable(byte_enable),
        .wdata(cpu_wdata), .rdata(memory_data), .done(memory_done), .slot_req(slot_req),
        .slot_read(slot_read), .slot_addr(slot_addr), .slot_wdata(slot_wdata), .slot_bytes(slot_bytes),
        .slot_done(slot_done), .slot_rdata(slot_addr[0] ? 16'h3210 : 16'hfedc)
    );
    always @(posedge clk) begin
        slot_done <= slot_req && !slot_done;
        if (slot_req && slot_done) slot_count <= slot_count + 1;
        if (power_cycle) power_cycles <= power_cycles + 1;
    end

    task cycle(input [31:0] addr, input [3:0] expected_target, input [1:0] expected_ack);
        @(negedge clk);
        cpu_addr = addr;
        cpu_as_n = 0;
        cpu_ds_n = 0;
        #1;
        if (target != expected_target) $fatal(1, "decode %h: %d", addr, target);
        wait (berr || dsack_n != 2'b11);
        if (dsack_n != expected_ack || berr != (expected_ack == 2'b11))
            $fatal(1, "termination %h: DSACK=%b BERR=%b", addr, dsack_n, berr);
        @(negedge clk);
        if (addr == 32'h500a0000) @(negedge clk);  // bridge consumes the write DSACK
        cpu_as_n = 1;
        cpu_ds_n = 1;
        @(negedge clk);
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset_n = 1;
        cpu_reset_n = 1;
        for (integer i = 0; i < 8; i++) begin
            model = i[2:0];
            #1;
            if (model_enabled != (i != 0) || model_niagara != (i >= 5) ||
                model_fpu != (i == 4 || i == 7) || model_active_matrix != model_fpu ||
                model_clock != (i <= 1 ? 0 : i <= 5 ? 1 : 2) ||
                model_ram != (i >= 3 ? 4 : 2))
                $fatal(1, "model config %0d", i);
        end
        cycle(32'h00000000, `PB030_ROM, 2'b00);
        if (!overlay || slot_count != 2 || cpu_rdata != 32'hfedc3210 || slot_addr != `SDRAM_JAWS_ROM + 1)
            $fatal(1, "reset stack vector");
        cycle(32'h00000004, `PB030_ROM, 2'b00);
        if (slot_addr != `SDRAM_JAWS_ROM + 3 || !overlay) $fatal(1, "reset PC vector");
        cycle(32'h400ffffc, `PB030_ROM, 2'b00);
        if (overlay || slot_addr != `SDRAM_JAWS_ROM + 25'h7ffff) $fatal(1, "ROM overlay removal");
        cycle(32'h00000004, `PB030_RAM, 2'b00);
        cycle(32'h001ffffc, `PB030_RAM, 2'b00);
        cycle(32'h00200000, `PB030_RAM, 2'b00);
        if (cpu_rdata !== 32'hffffffff || slot_req) $fatal(1, "empty RAM bank");
        cycle(32'h01000000, `PB030_RAM, 2'b00);
        if (slot_addr !== `SDRAM_RAM_BASE + 1) $fatal(1, "Jaws RAM wrap");
        cycle(32'h00800000, `PB030_ROM, 2'b00);
        cycle(32'h00e08000, `PB030_DISPLAY, 2'b01);
        cycle(32'h51f00200, `PB030_VIA, 2'b10);
        cycle(32'h00f02000, `PB030_MISC, 2'b10);
        cycle(32'h50024000, `PB030_NONE, 2'b11);

        cpu_read = 0;
        cpu_size = 1;
        cpu_wdata = 32'h0102a504;
        cycle(32'h00000006, `PB030_RAM, 2'b00);
        if (slot_bytes != 2'b10 || slot_wdata != 16'ha504 || register_wdata != 8'ha5)
            $fatal(1, "odd halfword byte lane");
        cpu_wdata = 32'hfd000000;
        cycle(32'h50090000, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h50090000, `PB030_JAWS, 2'b10);
        if (cpu_rdata != 32'h01010101) $fatal(1, "bank A register");

        cycle(32'h50fb4000, `PB030_JAWS, 2'b10);
        if (cpu_rdata != 32'h02020202) $fatal(1, "Jaws clock and panel straps");
        cpu_read = 0;
        cpu_wdata = 32'h02000000;
        cycle(32'h50f84000, `PB030_JAWS, 2'b10);
        if (cpu_clock_id != 3) $fatal(1, "16 MHz Jaws econo speed");
        cpu_wdata = 32'h01000000;
        cycle(32'h500b2000, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h00000000, `PB030_RAM, 2'b00);
        if (cpu_rdata !== 32'hffffffff) $fatal(1, "RAM self refresh");
        cpu_read = 0;
        cpu_wdata = 0;
        cycle(32'h500b2000, `PB030_JAWS, 2'b10);
        cycle(32'h500b0000, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h50006000, `PB030_NONE, 2'b11);
        cycle(32'h50004000, `PB030_SCC, 2'b10);
        cpu_read = 0;
        cpu_wdata = 32'h01000000;
        cycle(32'h500b0000, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h50006000, `PB030_SCSI_DMA, 2'b10);
        cpu_read = 0;
        cycle(32'h40800000, `PB030_ROM, 2'b00);
        cycle(32'h500a0000, `PB030_JAWS, 2'b10);
        if (power_cycles != 1) $fatal(1, "CPU power cycle");
        cpu_reset_n = 0;
        repeat (4) @(negedge clk);
        cpu_reset_n = 1;
        cpu_read = 1;
        cycle(32'h00000004, `PB030_RAM, 2'b00);
        if (overlay || cpu_clock_id != 3 || cpu_rdata != 32'hfedc3210)
            $fatal(1, "CPU-only restart lost the RAM vector or board state");
        // A PMU reset returns the board to the ROM overlay.
        reset_n = 0;
        cpu_reset_n = 0;
        @(negedge clk);
        reset_n = 1;
        cpu_reset_n = 1;
        cycle(32'h00000000, `PB030_ROM, 2'b00);
        if (!overlay || cpu_clock_id != 0) $fatal(1, "PMU reset");

        via_irq = 1;
        #1;
        if (ipl_n != 3'b110) $fatal(1, "VIA interrupt");
        misc_irq = 1;
        #1;
        if (ipl_n != 3'b101) $fatal(1, "Misc GLU interrupt");
        scc_irq = 1;
        #1;
        if (ipl_n != 3'b011) $fatal(1, "SCC interrupt");
        cpu_fc = 7;
        cycle(32'hfffffff8, `PB030_IACK, 2'b00);
        cycle(32'h00022000, `PB030_NONE, 2'b11);
        cpu_fc = 5;
        niagara = 1;
        cycle(32'h40000000, `PB030_ROM, 2'b00);
        if (slot_addr != `SDRAM_NIAGARA_ROM + 1) $fatal(1, "Niagara ROM bank");
        cycle(32'hfefffffc, `PB030_ROM, 2'b00);
        if (slot_addr != `SDRAM_NIAGARA_ROM + 25'h7ffff) $fatal(1, "VSC declaration ROM alias");
        cycle(32'h50f00000, `PB030_VIA, 2'b10);
        cycle(32'h51f00000, `PB030_NONE, 2'b11);
        cycle(32'h50f20001, `PB030_GSC_REG, 2'b10);
        cycle(32'h00200000, `PB030_RAM, 2'b00);
        if (cpu_rdata != 32'hfedc3210) $fatal(1, "Niagara second PSRAM bank");
        cycle(32'h00400000, `PB030_RAM, 2'b00);
        if (cpu_rdata !== 32'hffffffff) $fatal(1, "Niagara vacant RAM bank");
        cycle(32'h00e00000, `PB030_RAM, 2'b00);
        if (cpu_rdata !== 32'hffffffff || slot_req) $fatal(1, "Niagara last SizeMem probe");
        cpu_read = 0;
        cycle(32'h00e00004, `PB030_RAM, 2'b00);
        if (slot_req) $fatal(1, "Niagara vacant bank write reached SDRAM");
        cpu_read = 1;
        cycle(32'h00f02000, `PB030_MISC, 2'b10);
        cycle(32'h6ff80000, `PB030_DISPLAY, 2'b01);
        cycle(32'hfe17fffe, `PB030_DISPLAY, 2'b01);
        if (slot_addr != `SDRAM_VSC_VRAM + 25'h3ffff) $fatal(1, "external VRAM ceiling");
        cycle(32'hfe180000, `PB030_NONE, 2'b11);
        cycle(32'hfe0fe004, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h70707070) $fatal(1, "external monitor sense");
        cpu_read = 0;
        cpu_wdata = 32'h04000000;
        cycle(32'hfeefe004, `PB030_EXT_REG, 2'b10);
        cpu_read = 1;
        cycle(32'hfe0fe004, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h34343434) $fatal(1, "external sense line drive and mirror");
        // The ROM's 24-bit map puts slot E at $FE000000, its 32-bit map
        // at $FEE00000. All three pages must answer at both.
        cpu_read = 0;
        cpu_wdata = 32'h00010000;
        cycle(32'hfe000021, `PB030_EXT_REG, 2'b10);
        cpu_wdata = 32'h00000800;
        cycle(32'hfe00e002, `PB030_EXT_REG, 2'b10);
        cpu_read = 1;
        cycle(32'hfee00021, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h01010101) $fatal(1, "AIV3 power through 24-bit alias");
        cycle(32'hfee0e002, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h08080808) $fatal(1, "Ariel config through 24-bit alias");
        cycle(32'hfe000021, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h01010101) $fatal(1, "AIV3 24-bit read");
        cycle(32'hfe00e002, `PB030_EXT_REG, 2'b10);
        if (cpu_rdata != 32'h08080808) $fatal(1, "Ariel 24-bit read");
        cycle(32'hfe000100, `PB030_NONE, 2'b11);
        cycle(32'h50fb6000, `PB030_JAWS, 2'b10);
        if (cpu_rdata != 32'h02020202) $fatal(1, "Niagara CPU speed ID");
        cpu_read = 0;
        cpu_wdata = 32'h58000000;
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        if (cpu_rdata != 32'h50505050) $fatal(1, "Ponti sound control");
        cycle(32'h50f14800, `PB030_EASC, 2'b10);
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        if (cpu_rdata[3] !== 0) $fatal(1, "EASC read set activity");
        cpu_read = 0;
        cycle(32'h50f14806, `PB030_EASC, 2'b10);
        cpu_read = 1;
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        if (cpu_rdata[3] !== 1) $fatal(1, "EASC write missed by Ponti");
        cpu_read = 0;
        cpu_wdata = 32'h54000000;
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        cpu_read = 1;
        cycle(32'h50f96400, `PB030_JAWS, 2'b10);
        if (cpu_rdata !== 32'h54545454) $fatal(1, "Ponti activity clear");
        $display("PASS PowerBook model settings, maps, overlay, SDRAM halves, lanes and interrupts");
        $finish;
    end

    initial #20000 $fatal(1, "bus fixture timed out");
endmodule
