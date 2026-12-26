// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`include "rtl/pb030_bus.vh"

module pb030_board #(
    parameter PB140_ONLY = 0,
    parameter SPLIT_CLOCK = 0,
    parameter CLOCK_33 = 0,
    parameter WITH_FPU = !PB140_ONLY
) (
    input  wire        clk,
    input  wire        cpu_clk,
    input  wire        kernel_clk,
    input  wire        phi1,
    input  wire [1:0]  clock_id,
    input  wire [3:0]  ram_mb,
    input  wire        fpu_present,
    input  wire        active_matrix,
    input  wire        niagara,
    input  wire [2:0]  monitor,
    input  wire        vsc_video_clk,
    input  wire        vsc_vblank_toggle,
    output wire [82:0] vsc_timing,
    input  wire [7:0]  vsc_pixel_index,
    output wire [23:0] vsc_rgb,
    input  wire        reset_n,
    input  wire        auto_power,
    input  wire [1:0]  trace_mode,
    input  wire        pmu_wr,
    input  wire        pmu_write_bank,
    input  wire [12:0] pmu_addr,
    input  wire [15:0] pmu_word,
    input  wire [32:0] timestamp,
    input  wire [10:0] ps2_key,
    input  wire [24:0] ps2_mouse,
    input  wire [1:0]  mouse_speed,
    output wire        capslock,
    output wire        cpu_reset_n,
    output wire        storage_reset_n,
    output wire        floppy_head,
    output wire        storage_active,
    output wire [3:0]  storage_target,
    output wire [15:0] storage_addr,
    output wire        storage_read,
    output wire [7:0]  storage_wdata,
    input  wire [7:0]  storage_rdata,
    input  wire        storage_ready,
    input  wire        scsi_irq,
    input  wire        scc_irq,
    output wire        slot_req,
    output wire        slot_read,
    output wire [24:0] slot_addr,
    output wire [15:0] slot_wdata,
    output wire [1:0]  slot_bytes,
    input  wire        slot_done,
    input  wire [15:0] slot_rdata,
    input  wire        pram_we,
    input  wire [7:0]  pram_write_addr,
    input  wire [7:0]  pram_write_data,
    input  wire [7:0]  pram_read_addr,
    output wire [7:0]  pram_read_data,
    output wire        pram_dirty,
    output wire        mono_select,
    output wire [13:0] mono_addr,
    output wire [15:0] mono_wdata,
    output wire [1:0]  mono_bytes,
    output wire        mono_read,
    output wire        mono_blank,
    input  wire [15:0] mono_rdata,
    input  wire        mono_hs, mono_vs, mono_vblank_n, mono_de, mono_pixel,
    output wire        hsync,
    output wire        vsync,
    output wire        vblank_n,
    output wire        de,
    output wire [7:0]  luma,
    output wire signed [15:0] audio_l,
    output wire signed [15:0] audio_r
);
    wire [31:0] addr, wdata, rdata;
    wire as_n, ds_n, read_cycle, berr;
    wire [2:0] fc, ipl_n;
    wire [1:0] size, dsack_n;
    wire peripheral_reset_n, pmu_halt_n, pmu_reset_n, power_cycle;
    wire pmreq_n, pmack_n, via_cb1, via_test, via_irq_n, misc_irq, sound_irq;
    wire disp_blank, sound_off, rtc_1hz;
    wire pmu_ram_wr, pmu_rom_rd;
    wire [15:0] pmu_mcu_addr;
    wire [7:0] pmu_ram_data;
    wire adb_host_n, adb_dev_n, anykey;
    wire [7:0] pmu_data, via_data, misc_pb;
    reg power_requested;
    always @(posedge clk) begin
        if (!reset_n) power_requested <= 0;
        else if (auto_power || anykey) power_requested <= 1;
    end
    // PMU v3 can release the CPU even with its power input low. In key
    // mode start it with the request already asserted. Leave ADB running
    // so it can latch the first key while the PMU waits.
    wire pmu_reset = !reset_n || (niagara && !auto_power && !power_requested);

    // Idle power cycling resets only the CPU and FPU. A PMU reset also
    // resets the board and reinstates the ROM overlay for sleep or boot.
    wire board_reset_n = reset_n && pmu_reset_n;
    reg [7:0] cycle_count = 0;
    always @(posedge clk) begin
        if (!board_reset_n) cycle_count <= 0;
        else if (power_cycle) cycle_count <= 8'hff;
        else if (cycle_count != 0) cycle_count <= cycle_count - 1'b1;
    end
    assign cpu_reset_n = board_reset_n && cycle_count == 0;
    assign storage_reset_n = board_reset_n && peripheral_reset_n;
    wire [1:0] cpu_clock_id;

    pb030_pmu pmu (
        .clk(clk), .reset(pmu_reset), .rom_wr(pmu_wr), .rom_addr(pmu_addr), .rom_data(pmu_word),
        .rom_bank(niagara), .rom_write_bank(pmu_write_bank),
        .tick60(!vblank_n), .rtc_1hz(rtc_1hz), .power_on(power_requested), .charger_on(1'b1),
        .anykey(anykey), .adb_dev_n(adb_dev_n), .adb_host_n(adb_host_n),
        .pmreq_n(pmreq_n), .via_data(via_data), .pmu_data(pmu_data), .pmack_n(pmack_n),
        .via_cb1(via_cb1), .via_test(via_test), .cpu_halt_n(pmu_halt_n), .cpu_reset_n(pmu_reset_n),
        .disp_blank(disp_blank), .sound_off(sound_off),
        .ram_wr(pmu_ram_wr), .rom_rd(pmu_rom_rd), .mcu_addr(pmu_mcu_addr), .ram_data(pmu_ram_data)
    );
    adb_bus adb (
        .clk(clk), .reset(!reset_n), .host_n(adb_host_n), .dev_n(adb_dev_n),
        .ps2_key(ps2_key), .ps2_mouse(ps2_mouse), .mouseSpeed(mouse_speed),
        .capslock(capslock), .anykey(anykey)
    );
    wire [31:0] opcode_pc, debug_d6, debug_d7;
    wire [24:0] debug_trap;
    wire [63:0] debug_berr_frame;
    wire halted;
    pb030_cpu #(.BOARD_CLOCK(PB140_ONLY), .SPLIT_CLOCK(SPLIT_CLOCK), .WITH_33MHZ(!PB140_ONLY), .CLOCK_33(CLOCK_33),
                .WITH_FPU(WITH_FPU)) cpu (
        .opcode_pc(opcode_pc), .halted(halted),
        .debug_d6(debug_d6), .debug_d7(debug_d7), .debug_trap(debug_trap),
        .debug_berr_frame(debug_berr_frame),
        .clk(clk), .fast_clk(cpu_clk), .kernel_clk(kernel_clk), .clock_id(cpu_clock_id), .fpu_present(fpu_present),
        .reset_n(cpu_reset_n), .halt_n(pmu_halt_n),
        .addr(addr), .as_n(as_n), .ds_n(ds_n), .read_cycle(read_cycle), .fc(fc), .size(size),
        .wdata(wdata), .rdata(rdata), .dsack_n(dsack_n), .berr(berr), .ipl_n(ipl_n),
        .cache_disable(1'b0), .peripheral_reset_n(peripheral_reset_n)
    );

    wire [23:0] device_addr;
    wire [3:0] target, byte_enable;
    wire device_start;
    wire [7:0] register_wdata;
    wire ext_vram;
    wire memory = target == `PB030_ROM || target == `PB030_RAM || ext_vram;
    wire display = target == `PB030_DISPLAY && !ext_vram;
    wire gsc_reg = target == `PB030_GSC_REG;
    wire vsc_reg = target == `PB030_EXT_REG;
    wire [1:0] vsc_page;
    wire vsc_irq;
    wire via_selected = target == `PB030_VIA && !as_n && !ds_n;
    wire misc_selected = target == `PB030_MISC;
    wire easc_selected = target == `PB030_EASC;
    wire [31:0] memory_data, gsc_data, easc_data;
    wire [7:0] via_read, misc_read, vsc_read;
    wire memory_done, gsc_done;
    reg ddc_done;
    assign storage_active = storage_reset_n && !as_n && !ds_n &&
                            (target == `PB030_SCC || target == `PB030_SCSI ||
                             target == `PB030_SCSI_DMA || target == `PB030_SWIM);
    assign storage_target = target;
    assign storage_addr = device_addr[15:0];
    assign storage_read = read_cycle;
    assign storage_wdata = register_wdata;

    // VIA accesses complete on its 783.36 kHz E-clock falling edge.
    reg [5:0] e_div = 0;
    always @(posedge clk) if (phi1) e_div <= e_div == 19 ? 0 : e_div + 1'b1;
    wire e_clk = e_div < 10;
    reg via_completed;
    wire via_strobe = via_selected && !via_completed && phi1 && e_div == 9;
    always @(posedge clk) begin
        if (!via_selected) via_completed <= 0;
        else if (via_strobe) via_completed <= 1;
    end

    reg [7:0] easc_read;
    always @* begin
        case (addr[1:0])
            2'd0: easc_read = easc_data[31:24];
            2'd1: easc_read = easc_data[23:16];
            2'd2: easc_read = easc_data[15:8];
            2'd3: easc_read = easc_data[7:0];
        endcase
    end
    wire [15:0] ext_word = addr[1] ? memory_data[15:0] : memory_data[31:16];
    wire [31:0] device_rdata = ext_vram ? {2{ext_word}} : memory ? memory_data :
                             gsc_reg ? gsc_data : vsc_reg ? {4{vsc_read}} :
                             display ? (niagara ? gsc_data : {2{mono_rdata}}) :
                             via_selected ? {4{via_read}} : misc_selected ? {4{misc_read}} :
                             easc_selected ? {4{easc_read}} : {4{storage_rdata}};
    wire device_done = memory ? memory_done : display ? (niagara ? gsc_done : ddc_done) :
                       via_selected ? via_strobe : (misc_selected || easc_selected || gsc_reg || vsc_reg) ? device_start :
                       storage_active && storage_ready;

    pb030_bus bus (
        .clk(clk), .reset_n(board_reset_n), .cpu_reset_n(cpu_reset_n),
        .cpu_phi(phi1), .cpu_addr(addr), .cpu_as_n(as_n),
        .cpu_ds_n(ds_n), .cpu_read(read_cycle), .cpu_fc(fc), .cpu_size(size), .cpu_wdata(wdata),
        .cpu_rdata(rdata), .dsack_n(dsack_n), .berr(berr), .ipl_n(ipl_n), .via_irq(!via_irq_n),
        .misc_irq(misc_irq || (niagara && vsc_irq)), .scc_irq(scc_irq), .fpu_present(1'b0), .ram_mb(ram_mb),
        .niagara(niagara),
        .clock_id(clock_id), .active_matrix(active_matrix), .overlay(), .power_cycle(power_cycle),
        .cpu_clock_id(cpu_clock_id), .target(target), .ext_vram(ext_vram), .ext_page(vsc_page), .device_addr(device_addr),
        .device_start(device_start), .byte_enable(byte_enable), .register_wdata(register_wdata),
        .device_rdata(device_rdata), .device_done(device_done), .device_error(1'b0)
    );
    pb030_memory memory_port (
        .clk(clk), .reset_n(cpu_reset_n), .start(device_start && memory), .rom(target == `PB030_ROM),
        .niagara(niagara), .ext_vram(ext_vram), .read_cycle(read_cycle), .addr(device_addr),
        .byte_enable(ext_vram ? (addr[1] ? (byte_enable & 4'b0011) : (byte_enable & 4'b1100)) : byte_enable),
        .wdata(wdata), .rdata(memory_data), .done(memory_done), .slot_req(slot_req), .slot_read(slot_read),
        .slot_addr(slot_addr), .slot_wdata(slot_wdata), .slot_bytes(slot_bytes),
        .slot_done(slot_done), .slot_rdata(slot_rdata)
    );
    pb030_via via1 (
        .clk(clk), .reset_n(storage_reset_n), .c16_en(phi1), .e_clk(e_clk), .select_via(via_selected),
        .strobe(via_strobe), .reg_select(addr[12:9]), .read_cycle(read_cycle), .write_data(register_wdata),
        .read_data(via_read), .irq_n(via_irq_n), .cpu_id(4'b0101), .via_test(via_test), .via_cb1(via_cb1),
        .tick60(!vblank_n), .rtc_1hz(rtc_1hz), .floppy_head(floppy_head), .scc_req(), .timestamp(timestamp),
        .pram_we(pram_we), .pram_write_addr(pram_write_addr), .pram_write_data(pram_write_data),
        .pram_read_addr(pram_read_addr), .pram_read_data(pram_read_data), .pram_dirty(pram_dirty)
    );
    pb030_misc_glu misc (
        .clk(clk), .reset(!storage_reset_n), .write_reg(device_start && misc_selected && !read_cycle),
        .reg_select(addr[12:9]), .write_data(register_wdata), .read_data(misc_read), .pmu_data(pmu_data),
        .pmack_n(pmack_n), .pmreq_n(pmreq_n), .via_data(via_data), .port_b(misc_pb),
        .scsi_irq(scsi_irq), .sound_irq(sound_irq), .irq(misc_irq)
    );
    wire gsc_hs, gsc_vs, gsc_vblank_n, gsc_de;
    wire [7:0] gsc_luma;
    wire [7:0] lcd_luma;
    generate
        if (SPLIT_CLOCK && !PB140_ONLY) begin : boot_trace
            pb160_trace trace (
                .clk(clk), .cpu_clk(cpu_clk), .reset_n(cpu_reset_n), .mode(trace_mode),
                .opcode_pc(opcode_pc), .halted(halted), .pmu_halt_n(pmu_halt_n),
                .debug_d6(debug_d6), .debug_d7(debug_d7), .debug_trap(debug_trap),
                .debug_berr_frame(debug_berr_frame),
                .pmreq_n(pmreq_n), .pmack_n(pmack_n), .ipl_n(ipl_n), .as_n(as_n),
                .ack(dsack_n != 2'b11), .io_cycle(!memory && !display),
                .addr(addr), .read_cycle(read_cycle), .io_data(read_cycle ? rdata[31:24] : register_wdata),
                .disp_blank(disp_blank), .scsi_irq(scsi_irq), .sound_irq(sound_irq),
                .de(gsc_de), .vblank_n(gsc_vblank_n), .pixel(gsc_luma), .luma(lcd_luma)
            );
        end else begin : no_trace
            assign lcd_luma = gsc_luma;
        end
    endgenerate
    wire lcd_pixel;
    generate
        if (PB140_ONLY) begin : blackout_trace
            pb140_trace trace (
                .clk(clk), .cpu_clk(cpu_clk), .mode(trace_mode), .reset_n(reset_n), .pmu_reset_n(pmu_reset_n),
                .pmu_halt_n(pmu_halt_n), .power_requested(power_requested),
                .disp_blank(disp_blank), .sound_off(sound_off), .pmreq_n(pmreq_n), .pmack_n(pmack_n),
                .pmu_ram_wr(pmu_ram_wr), .pmu_rom_rd(pmu_rom_rd), .pmu_addr(pmu_mcu_addr),
                .pmu_ram_data(pmu_ram_data), .opcode_pc(opcode_pc), .debug_trap(debug_trap),
                .halted(halted), .as_n(as_n), .addr(addr),
                .de(mono_de), .vblank_n(mono_vblank_n), .pixel(mono_pixel), .luma(lcd_pixel)
            );
        end else begin : no_blackout_trace
            assign lcd_pixel = mono_pixel;
        end
    endgenerate
    assign {hsync, vsync, vblank_n, de, luma} = niagara ?
           {gsc_hs, gsc_vs, gsc_vblank_n, gsc_de, lcd_luma} :
           {mono_hs, mono_vs, mono_vblank_n, mono_de, {8{lcd_pixel}}};
    // Jaws exposes the shared 32 KiB LCD RAM on a 16-bit port.
    assign mono_select = board_reset_n && device_start && display && !niagara;
    assign mono_addr = addr[14:1];
    assign mono_wdata = addr[1] ? wdata[15:0] : wdata[31:16];
    assign mono_bytes = addr[1] ? byte_enable[1:0] : byte_enable[3:2];
    assign mono_read = read_cycle;
    assign mono_blank = disp_blank;
    always @(posedge clk) ddc_done <= mono_select;
    generate
        if (!PB140_ONLY) begin : niagara_video
            pb030_gsc gsc (
                .clk(clk), .reset_n(board_reset_n), .lcd_blank(disp_blank), .vram_start(device_start && display && niagara),
                .reg_start(device_start && gsc_reg), .read_cycle(read_cycle), .addr(addr[16:0]),
                .byte_enable(byte_enable), .wdata(wdata), .reg_wdata(register_wdata), .rdata(gsc_data), .vram_done(gsc_done),
                .hsync(gsc_hs), .vsync(gsc_vs), .vblank_n(gsc_vblank_n), .de(gsc_de), .luma(gsc_luma)
            );
            pb030_vsc_regs vsc_regs (
                .clk(clk), .reset_n(board_reset_n), .write_reg(device_start && vsc_reg && !read_cycle),
                .read_reg(device_start && vsc_reg && read_cycle), .page(vsc_page),
                .addr(addr[7:0]), .data_in(register_wdata), .data_out(vsc_read), .monitor(monitor),
                .vblank_toggle(vsc_vblank_toggle), .irq(vsc_irq), .timing(vsc_timing),
                .video_clk(vsc_video_clk), .pixel_index(vsc_pixel_index), .pixel_rgb(vsc_rgb)
            );
        end else begin : jaws_video
            assign {gsc_hs, gsc_vs, gsc_vblank_n, gsc_de, gsc_luma, gsc_data, gsc_done} = 0;
            assign {vsc_read, vsc_irq, vsc_timing, vsc_rgb} = 0;
        end
    endgenerate
    wire signed [15:0] easc_l, easc_r;
    easc #(.SYS_CLK_HZ(31_334_400)) sound (
        .clk(clk), .nreset(storage_reset_n), .ce(1'b1), .sel(device_start && easc_selected), .write(!read_cycle),
        .a(addr[11:2]), .be(4'b1000 >> addr[1:0]), .wdata(wdata), .rdata(easc_data), .irq(sound_irq),
        .sample_l(easc_l), .sample_r(easc_r)
    );
    // The EASC drives the speaker itself and has its own volume ($806). The
    // DFAC on misc_pb 3, 4 and 0 is only in the microphone path, which the
    // core does not have. The ROM sets it to $00 just before the chime.
    assign audio_l = sound_off ? 16'sd0 : easc_l;
    assign audio_r = sound_off ? 16'sd0 : easc_r;
endmodule
