`include "rtl/pb030_bus.vh"

module pb030_jaws (
    input  wire        clk,
    input  wire        phi1,
    input  wire        phi2,
    input  wire        reset_n,
    input  wire        auto_power,
    input  wire        pmu_wr,
    input  wire [12:0] pmu_addr,
    input  wire [15:0] pmu_word,
    input  wire [32:0] timestamp,
    input  wire [10:0] ps2_key,
    input  wire [24:0] ps2_mouse,
    input  wire [5:0]  mouse_div,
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
    output wire        hsync,
    output wire        vsync,
    output wire        vblank_n,
    output wire        de,
    output wire        pixel,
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
    wire adb_host_n, adb_dev_n, anykey;
    wire [7:0] pmu_data, via_data, misc_pb;
    reg power_requested;
    always @(posedge clk) begin
        if (!reset_n) power_requested <= 0;
        else if (auto_power || anykey) power_requested <= 1;
    end

    // The PMU remains running through guest RESET and CPU power cycling.
    reg [7:0] cycle_count = 0;
    always @(posedge clk) begin
        if (!reset_n) cycle_count <= 0;
        else if (power_cycle) cycle_count <= 8'hff;
        else if (cycle_count != 0) cycle_count <= cycle_count - 1'b1;
    end
    assign cpu_reset_n = reset_n && pmu_reset_n && cycle_count == 0;
    assign storage_reset_n = cpu_reset_n && peripheral_reset_n;

    pb030_pmu pmu (
        .clk(clk), .reset(!reset_n), .rom_wr(pmu_wr), .rom_addr(pmu_addr), .rom_data(pmu_word),
        .tick60(!vblank_n), .rtc_1hz(rtc_1hz), .power_on(power_requested), .charger_on(1'b1),
        .anykey(anykey), .adb_dev_n(adb_dev_n), .adb_host_n(adb_host_n),
        .pmreq_n(pmreq_n), .via_data(via_data), .pmu_data(pmu_data), .pmack_n(pmack_n),
        .via_cb1(via_cb1), .via_test(via_test), .cpu_halt_n(pmu_halt_n), .cpu_reset_n(pmu_reset_n),
        .disp_blank(disp_blank), .sound_off(sound_off)
    );
    adb_bus adb (
        .clk(clk), .reset(!reset_n), .host_n(adb_host_n), .dev_n(adb_dev_n),
        .ps2_key(ps2_key), .ps2_mouse(ps2_mouse), .mouseDivQuarters(mouse_div),
        .capslock(capslock), .anykey(anykey)
    );
    pb030_cpu cpu (
        .clk(clk), .phi1(phi1), .phi2(phi2), .reset_n(cpu_reset_n), .halt_n(pmu_halt_n),
        .addr(addr), .as_n(as_n), .ds_n(ds_n), .read_cycle(read_cycle), .fc(fc), .size(size),
        .wdata(wdata), .rdata(rdata), .dsack_n(dsack_n), .berr(berr), .ipl_n(ipl_n),
        .cache_disable(1'b0), .peripheral_reset_n(peripheral_reset_n)
    );

    wire [23:0] device_addr;
    wire [3:0] target, byte_enable;
    wire device_start;
    wire [7:0] register_wdata;
    wire memory = target == `PB030_ROM || target == `PB030_RAM;
    wire display = target == `PB030_DISPLAY;
    wire via_selected = target == `PB030_VIA && !as_n && !ds_n;
    wire misc_selected = target == `PB030_MISC;
    wire easc_selected = target == `PB030_EASC;
    wire [31:0] memory_data, display_data, easc_data;
    wire [7:0] via_read, misc_read;
    wire memory_done, display_done;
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
    wire [31:0] device_rdata = memory ? memory_data : display ? display_data :
                             via_selected ? {4{via_read}} : misc_selected ? {4{misc_read}} :
                             easc_selected ? {4{easc_read}} : {4{storage_rdata}};
    wire device_done = memory ? memory_done : display ? display_done : via_selected ? via_strobe :
                       (misc_selected || easc_selected) ? device_start : storage_active && storage_ready;

    pb030_bus bus (
        .clk(clk), .reset_n(cpu_reset_n), .cpu_phi(phi1), .cpu_addr(addr), .cpu_as_n(as_n),
        .cpu_ds_n(ds_n), .cpu_read(read_cycle), .cpu_fc(fc), .cpu_size(size), .cpu_wdata(wdata),
        .cpu_rdata(rdata), .dsack_n(dsack_n), .berr(berr), .ipl_n(ipl_n), .via_irq(!via_irq_n),
        .misc_irq(misc_irq), .scc_irq(scc_irq), .fpu_present(1'b0), .ram_mb(4'd2),
        .clock_id(2'd0), .overlay(), .econo_mode(), .ram_refresh_only(), .power_cycle(power_cycle),
        .clock_control(), .combo_mode(), .target(target), .device_addr(device_addr),
        .device_start(device_start), .byte_enable(byte_enable), .register_wdata(register_wdata),
        .device_rdata(device_rdata), .device_done(device_done), .device_error(1'b0)
    );
    pb030_memory memory_port (
        .clk(clk), .reset_n(cpu_reset_n), .start(device_start && memory), .rom(target == `PB030_ROM),
        .niagara(1'b0), .read_cycle(read_cycle), .addr(device_addr), .byte_enable(byte_enable),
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
    pb030_ddc ddc (
        .clk(clk), .reset_n(cpu_reset_n), .start(device_start && display), .read_cycle(read_cycle),
        .addr(addr[14:0]), .byte_enable(byte_enable), .wdata(wdata), .rdata(display_data), .done(display_done),
        .blank(disp_blank), .hsync(hsync), .vsync(vsync), .vblank_n(vblank_n), .de(de), .pixel(pixel)
    );
    wire signed [15:0] easc_l, easc_r;
    easc #(.SYS_CLK_HZ(31_334_400)) sound (
        .clk(clk), .nreset(storage_reset_n), .ce(1'b1), .sel(device_start && easc_selected), .write(!read_cycle),
        .a(addr[11:2]), .be(4'b1000 >> addr[1:0]), .wdata(wdata), .rdata(easc_data), .irq(sound_irq),
        .sample_l(easc_l), .sample_r(easc_r)
    );
    pb030_dfac dfac (
        .clk(clk), .reset_n(storage_reset_n), .data(misc_pb[3]), .clock(misc_pb[4]), .latch(misc_pb[0]),
        .sound_off(sound_off), .sample_l(easc_l), .sample_r(easc_r), .audio_l(audio_l), .audio_r(audio_r)
    );
endmodule
