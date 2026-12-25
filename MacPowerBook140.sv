// PowerBook 140, 145, 145B and 170 MiSTer integration, derived from MacPortable.sv.
// Copyright (C) 2017-2019 Sorgelig
// SPDX-License-Identifier: GPL-2.0-or-later

`include "rtl/sdram_map.vh"
`include "rtl/pb030_bus.vh"

module emu (
    `include "sys/emu_ports.vh"
);

`include "build_id.v"
localparam CONF_STR = {
    "MacPowerBook140;UART115200;",
    "S6,DSKIM*DC*,Floppy;",
    "O[50],Floppy write,Off,On;",
    "-;",
    "SC0,IMGVHDHDA,HDD (SCSI ID 0);",
    "SC1,IMGVHDHDA,HDD (SCSI ID 1);",
    "SC4,ISOTO*CUEBINCHD,CD-ROM (SCSI ID 3);",
    "-;",
    `ifdef MAC_POWERBOOK_170
    "O[40:39],Model,PowerBook 140,PowerBook 145,PowerBook 145B,PowerBook 170;",
    `else
    "O[40:39],Model,PowerBook 140,PowerBook 145,PowerBook 145B;",
    `endif
    "-;",

    "P1,Audio & Video;",
    "P1-;",
    "P1O78,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
    "P1OBC,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
    "P1-;",
    "P1OFG,CD volume,Full,3/4,1/2,Off;",

    "P2,Input;",
    "P2-;",
    "P2O[49:48],Mouse speed,Normal,/2,/4,/8;",
    "P2OH,Swap Alt/Win keys,No,Yes;",

    "P3,Advanced;",
    "P3-;",
    "P3SC2,NVR,PRAM image;",
    "P3R[42],Clear PRAM and reset;",
    "P3-;",
    "P3OI,CD-ROM drive,Enabled,Disabled;",
    "P3-;",
    "P3OL,Power on,Key press,Automatic;",
    "P3OV,Internal floppy,Connected,Unplugged;",
    "P3-;",
    "P3O[44:43],Blackout trace,Automatic,Show now,Off;",
    "H6-,Check boot0.rom;",
    "H7-,Check boot2.rom;",
    // The notice takes the blank row's place, so nothing moves
    "H2-;",
    "h2-,Changes pending;",
    "R0,Apply and reset;",
    "v,1;V,v", `BUILD_DATE
};

assign ADC_BUS = 'Z;
assign USER_OUT = '1;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {LED_DISK, LED_POWER, BUTTONS} = '0;
assign {VGA_SCALER, VGA_DISABLE, HDMI_FREEZE, HDMI_BLACKOUT, HDMI_BOB_DEINT} = '0;
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;

wire clk_sys, clk_mem, pll_locked;
pll pll (.refclk(CLK_50M), .outclk_0(clk_mem), .outclk_1(clk_sys), .locked(pll_locked));

localparam VDNUM = 7;
localparam PRAM_SLOT = 2;
localparam FLOPPY_SLOT = 6;
wire [127:0] status;
wire [1:0] buttons;
wire [31:0] sd_lba[VDNUM];
wire [VDNUM-1:0] sd_rd, sd_wr, sd_ack, img_mounted;
wire [5:0] sd_blk_cnt[VDNUM];
wire [12:0] sd_buff_addr;
wire [15:0] sd_buff_dout, sd_buff_din[VDNUM];
wire sd_buff_wr, img_readonly;
wire [63:0] img_size;
wire ioctl_download, ioctl_write;
wire [15:0] ioctl_index, ioctl_data;
wire [26:0] ioctl_addr;
reg ioctl_wait = 0;
wire [32:0] TIMESTAMP;
wire [10:0] ps2_key;
wire [24:0] ps2_mouse;
wire capslock;
reg floppy_disconnected = 0;
// The 170 needs the 68882, which MAC_POWERBOOK_170 builds in. Without it a
// saved 170 runs as the 140.
`ifdef MAC_POWERBOOK_170
localparam PB170_FPU = 1;
`else
localparam PB170_FPU = 0;
`endif
wire [1:0] model_choice = status[40:39] == 2'd3 && !PB170_FPU ? 2'd0 : status[40:39];
reg [1:0] model = 0;  // 140, 145, 145B, 170, taken at reset
wire system_ready, pmu_ready;
wire pram_pending;  // a PRAM image picked in the OSD waits for the reset
wire changes_pending = status[31] != floppy_disconnected || model_choice != model || pram_pending;
wire [15:0] status_menumask = {8'd0, pmu_ready, system_ready, 3'd0, changes_pending, 2'd0};

// MacLC's slot layout, which Main's Mac code expects: 0/1 SCSI disks, 2 RTC
// PRAM, 3 BlueSCSI Toolbox, 4 CD-ROM, 5 CD changer, 6 floppy. This core has no
// Toolbox or changer, so 3 and 5 stay empty.
wire [31:0] scsi_lba[3];
wire [15:0] scsi_buffer[3];
wire [5:0] scsi_blk_cnt[3];
wire [2:0] scsi_rd, scsi_wr;
wire [1:0] floppy_rd, floppy_wr, floppy_motor;
wire floppy_busy, pram_rd, pram_wr;
assign sd_rd = {floppy_rd[0], 1'b0, scsi_rd[2], 1'b0, pram_rd, scsi_rd[1:0]};
assign sd_wr = {floppy_wr[0], 1'b0, scsi_wr[2], 1'b0, pram_wr, scsi_wr[1:0]};
assign sd_lba[0] = scsi_lba[0];
assign sd_lba[1] = scsi_lba[1];
assign sd_lba[4] = scsi_lba[2];
assign sd_buff_din[0] = scsi_buffer[0];
assign sd_buff_din[1] = scsi_buffer[1];
assign sd_buff_din[4] = scsi_buffer[2];
assign sd_blk_cnt[0] = scsi_blk_cnt[0];
assign sd_blk_cnt[1] = scsi_blk_cnt[1];
assign sd_blk_cnt[4] = scsi_blk_cnt[2];
assign sd_blk_cnt[FLOPPY_SLOT] = 0;
assign sd_blk_cnt[PRAM_SLOT] = 0;
assign sd_lba[PRAM_SLOT] = 0;
genvar slot;
generate
    for (slot = 3; slot < FLOPPY_SLOT; slot = slot + 1) begin : reserved_slots
        if (slot != 4) begin : unused_slot
            assign sd_lba[slot] = 0;
            assign sd_buff_din[slot] = 0;
            assign sd_blk_cnt[slot] = 0;
        end
    end
endgenerate

hps_io #(.CONF_STR(CONF_STR), .VDNUM(VDNUM), .WIDE(1)) hps_io (
    .clk_sys(clk_sys), .HPS_BUS(HPS_BUS),
    .buttons(buttons), .status(status), .status_menumask(status_menumask),
    .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_blk_cnt(sd_blk_cnt),
    .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout),
    .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .img_mounted(img_mounted), .img_size(img_size), .img_readonly(img_readonly),
    .ioctl_download(ioctl_download), .ioctl_index(ioctl_index), .ioctl_wr(ioctl_write),
    .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_data), .ioctl_wait(ioctl_wait),
    .TIMESTAMP(TIMESTAMP), .ps2_key(ps2_key), .ps2_mouse(ps2_mouse),
    .ps2_kbd_led_use(3'b001), .ps2_kbd_led_status({2'b00, capslock})
);
assign LED_USER = ioctl_download || floppy_busy || |floppy_motor;

reg [10:0] ps2_key_mac;
always @* begin
    ps2_key_mac = ps2_key;
    if (status[17]) begin
        case (ps2_key[8:0])
            9'h011, 9'h111: ps2_key_mac[8:0] = 9'h11f;
            9'h11f: ps2_key_mac[8:0] = 9'h011;
            9'h127: ps2_key_mac[8:0] = 9'h111;
            default: ;
        endcase
    end
end

wire clk8, clk8_en, clk16_en;
reg reset_n = 0;
reg [15:0] reset_count = '1;
always @(posedge clk_sys) begin
    if (clk8_en) begin
        if (!pll_locked || RESET || status[0] || buttons[1]) begin
            reset_count <= '1;
            reset_n <= 0;
        end else if (reset_count != 0) begin
            reset_count <= reset_count - 1'b1;
            floppy_disconnected <= status[31];
            model <= model_choice;
        end else begin
            reset_n <= 1;
        end
    end
end

wire firmware_loading, rom_write, pmu_write;
wire firmware_ready = system_ready && pmu_ready;
mac_raw_firmware firmware (
    .clk(clk_sys), .download(ioctl_download), .index(ioctl_index), .pb100(1'b0),
    .write_word(ioctl_write), .byte_addr(ioctl_addr), .loading(firmware_loading),
    .rom_write(rom_write), .pmu_write(pmu_write),
    .system_ready(system_ready), .pmu_ready(pmu_ready)
);

wire pram_ready, pram_restart, pram_we, pram_dirty;
wire [7:0] pram_write_addr, pram_write_data, pram_read_addr, pram_read_data;
se30_pram #(.BACKSTOP(7_833_600)) pram (
    .clk(clk_sys), .reset(!pll_locked), .osd_open(OSD_STATUS), .wipe(status[42]),
    .running(reset_n), .pending(pram_pending),
    .img_mounted(img_mounted[PRAM_SLOT]), .img_present(img_size != 0),
    .sd_rd(pram_rd), .sd_wr(pram_wr), .sd_ack(sd_ack[PRAM_SLOT]),
    .sd_buff_addr(sd_buff_addr[7:0]), .sd_buff_dout(sd_buff_dout), .sd_buff_wr(sd_buff_wr),
    .sd_buff_din(sd_buff_din[PRAM_SLOT]), .h_we(pram_we), .h_addr(pram_write_addr),
    .h_wdata(pram_write_data), .h_raddr(pram_read_addr), .h_rdata(pram_read_data),
    .pram_wr(pram_dirty), .ready(pram_ready), .restart(pram_restart), .dbg()
);

wire lcd_select, lcd_read, lcd_blank;
wire [13:0] lcd_addr;
wire [15:0] lcd_wdata, lcd_rdata;
wire [1:0] lcd_bytes;
wire lcd_hs, lcd_vs, lcd_de, lcd_vblank_n, lcd_pixel;
wire [7:0] board_luma;
portableVideo lcd (
    .clk(clk_sys), .selectVRAM(lcd_select), .cpuAddr(lcd_addr), .cpuDataIn(lcd_wdata),
    ._cpuRW(lcd_read), ._cpuUDS(!lcd_bytes[1]), ._cpuLDS(!lcd_bytes[0]), .cpuDataOut(lcd_rdata),
    .dispBlank(lcd_blank), .hsync(lcd_hs), .vsync(lcd_vs), ._vblank(lcd_vblank_n),
    .de(lcd_de), .pixelOut(lcd_pixel)
);
assign CLK_VIDEO = clk_sys;
assign CE_PIXEL = 1'b1;
assign {VGA_HS, VGA_VS, VGA_DE} = {lcd_hs, lcd_vs, lcd_de};
// The board draws its blackout trace over the LCD picture.
assign {VGA_R, VGA_G, VGA_B} = {3{board_luma}};
assign {VGA_F1, VGA_SL} = 0;
wire [1:0] ar = status[8:7];
video_freak video_freak (
    .*, .VGA_DE_IN(VGA_DE), .VGA_DE(),
    .ARX(ar == 0 ? 12'd8 : {10'd0, ar - 2'd1}), .ARY(ar == 0 ? 12'd5 : 12'd0),
    .CROP_SIZE(0), .CROP_OFF(0), .SCALE(status[12:11])
);

wire storage_reset_n, storage_active, storage_read, floppy_head;
wire [3:0] storage_target;
wire [15:0] storage_addr;
wire [7:0] storage_wdata;
wire [15:0] storage_rdata, floppy_rdata;
wire scsi_irq, scc_irq, scsi_hold, scc_hold, floppy_ready;
wire scsi_select = storage_active && (storage_target == `PB030_SCSI || storage_target == `PB030_SCSI_DMA);
wire scc_select = storage_active && storage_target == `PB030_SCC;
wire floppy_select = storage_active && storage_target == `PB030_SWIM;
wire storage_ready = scsi_select ? !scsi_hold : scc_select ? !scc_hold : floppy_ready;
wire scsi_dma = storage_target == `PB030_SCSI_DMA ||
                (storage_read ? (storage_addr[6:4] == 3'd6 && storage_addr[12:0] >= 13'h260) :
                                (storage_addr[6:4] == 3'd0 && storage_addr[12:0] >= 13'h200));
wire signed [15:0] cd_l, cd_r, mac_l, mac_r;

// Use the existing SCC and SCSI host bridges. All Portable-only interfaces
// are tied off here. The 140 has its own PMU, VIA, EASC and reset tree.
dataController_top storage (
    .clk32(clk_sys), .clk8_en_p(clk8_en), .clk16_en_p(clk16_en),
    .E_rising(1'b0), .E_falling(1'b0), ._systemReset(1'b0),
    .pmuReset(1'b1), .pmuTimestamp(33'd0), .autoPowerOn(1'b0),
    .pmuRomWr(1'b0), .pmuRomAddr(13'd0), .pmuRomData(16'd0),
    .resetSwitch(1'b0), .interruptSwitch(1'b0), .dispBlank(), ._cpuReset(), ._cpuIPL(),
    .cpuDataIn({2{storage_wdata}}), .cpuDataOut(storage_rdata),
    .scsi_bus_hold(scsi_hold), .scc_bus_hold(scc_hold), .asc_bus_hold(),
    .cpuAddrRegHi(storage_addr[12:9]), .cpuAddrRegMid(storage_addr[6:4]), .cpuAddrRegLo(storage_addr[2:1]),
    ._cpuUDS(!storage_active), ._cpuLDS(1'b1), ._cpuRW(storage_read), ._cpuVMA(1'b1),
    .selectSCSI(scsi_select), .selectSCC(scc_select), .selectSWIM(floppy_select),
    .selectVIA(1'b0), .selectOverlayOff(1'b0), .selectVRAM(1'b0), .vramDataOut(16'd0),
    .pb030_io(1'b1), .pb030_reset_n(storage_reset_n), .pb030_scsi_dma(scsi_dma),
    .pb030_scsi_irq(scsi_irq), .pb030_scc_irq(scc_irq), .selectASC(1'b0),
    .cpuAddrLow(15'd0), .selectPDSID(1'b0), .powerbook100(1'b0), .portableBacklit(1'b0),
    .selectNone(1'b0), .memoryDataIn(16'd0), .memoryDataOut(), .memoryLatch(1'b0),
    .ps2_key(11'd0), .capslock(), .ps2_mouse(25'd0), .mouseSpeed(2'd0),
    .serialIn(UART_RXD), .serialOut(UART_TXD), .serialCTS(UART_CTS), .serialRTS(UART_RTS),
    .pram_host_we(1'b0), .pram_host_addr(8'd0), .pram_host_din(8'd0),
    .pram_host_dout(), .pram_host_reading(1'b0), .pram_guest_wr(),
    ._vblank(1'b1), .asc_l(), .asc_r(),
    .memoryOverlayOn(), .swimDataOut(floppy_rdata), .hdsel(), .drvsel(),
    .img_mounted({img_mounted[4], img_mounted[1:0]}), .img_size(img_size[40:9]),
    .cd_enable(!status[18]), .io_lba(scsi_lba), .io_rd(scsi_rd), .io_wr(scsi_wr),
    .io_ack({sd_ack[4], sd_ack[1:0]}), .io_blk_cnt(scsi_blk_cnt),
    .sd_buff_addr(sd_buff_addr[7:0]), .sd_buff_addr_hi(sd_buff_addr[12:8]),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(scsi_buffer), .sd_buff_wr(sd_buff_wr),
    .cd_snd_l(cd_l), .cd_snd_r(cd_r)
);
assign UART_DTR = UART_DSR;
cd_mix audio (
    .mac_l_in(mac_l), .mac_r_in(mac_r), .cd_l_in(cd_l), .cd_r_in(cd_r),
    .cd_vol(status[16:15]), .out_l(AUDIO_L), .out_r(AUDIO_R)
);
assign AUDIO_S = 1;
assign AUDIO_MIX = 0;

wire [21:0] load_addr, fetch_addr;
wire [15:0] load_data, sdram_out;
wire load_req, load_ack, fetch_req, fetch_ack, floppy_store, floppy_fetch;
portable_floppy #(.EXT_DRIVE(0)) floppy (
    .clk(clk_sys), .c16_en(clk16_en), .reset_n(pll_locked), .mac_reset_n(storage_reset_n),
    .selectSWIM(floppy_select), ._cpuUDS(!storage_active), ._cpuLDS(1'b1),
    .cpuAddrRegHi(storage_addr[12:9]), .dataIn({2{storage_wdata}}),
    .dataOut(floppy_rdata), .bus_ready(floppy_ready),
    .hdsel(floppy_head), .drvsel(1'b0), .pb030_drive_select(1'b1),
    .disconnect_internal(floppy_disconnected), .img_mounted({1'b0, img_mounted[FLOPPY_SLOT]}),
    .img_size(img_size), .img_readonly(img_readonly), .floppy_write(status[50]),
    .sd_lba_int(sd_lba[FLOPPY_SLOT]), .sd_lba_ext(), .sd_rd(floppy_rd), .sd_wr(floppy_wr),
    .sd_ack({1'b0, sd_ack[FLOPPY_SLOT]}), .sd_buff_addr(sd_buff_addr[7:0]), .sd_buff_dout(sd_buff_dout),
    .sd_buff_din_int(sd_buff_din[FLOPPY_SLOT]), .sd_buff_din_ext(), .sd_buff_wr(sd_buff_wr),
    .load_addr(load_addr), .load_data(load_data), .load_req_int(load_req), .load_req_ext(),
    .load_ack_int(load_ack), .load_ack_ext(1'b0), .fetch_addr(fetch_addr),
    .fetch_req_int(fetch_req), .fetch_req_ext(), .fetch_ack_int(fetch_ack), .fetch_ack_ext(1'b0),
    .fetch_data(sdram_out), .motor(floppy_motor), .busy(floppy_busy)
);

wire [23:0] floppy_memory_addr;
wire download_slot, legacy_cpu_slot;
// Keep the proven SDRAM phase and floppy-slot schedule. The unused 68000
// memory-cycle inputs are idle and the 68030 owns the CPU slot below.
addrController_top slots (
    .clk(clk_sys), .clk8(clk8), .clk8_en_p(clk8_en), .clk8_en_n(),
    .clk16_en_p(clk16_en), .clk16_en_n(), .ramMB(4'd0), .cpuTurbo(1'b0),
    .powerbook100(1'b0), .fastRam(1'b0), .cpuAddr(24'd0), ._cpuUDS(1'b1),
    ._cpuLDS(1'b1), ._cpuRW(1'b1), ._cpuAS(1'b1), ._cpuReset(1'b0),
    .memoryAddr(floppy_memory_addr), ._memoryUDS(), ._memoryLDS(), ._romOE(), ._ramOE(), ._ramWE(),
    .dioBusControl(download_slot), .cpuBusControl(legacy_cpu_slot),
    .memoryLatch(), .memoryReady(), .memoryTimingHold(),
    .selectSCSI(), .selectSCC(), .selectSWIM(), .selectVIA(), .selectRAM(), .selectROM(),
    .selectOverlayOff(), .selectVRAM(), .selectASC(), .selectPDSID(), .selectNone(),
    .memoryOverlayOn(1'b0), .dskLoadAddrInt(load_addr), .dskLoadReqInt(load_req), .dskLoadAckInt(load_ack),
    .dskLoadAddrExt(22'd0), .dskLoadReqExt(1'b0), .dskLoadAckExt(), .dskLoadWrEn(floppy_store),
    .dskLoadSelExt(), .dskFetchAddrInt(fetch_addr), .dskFetchReqInt(fetch_req), .dskFetchAckInt(fetch_ack),
    .dskFetchAddrExt(22'd0), .dskFetchReqExt(1'b0), .dskFetchAckExt(), .dskLoadRdEn(floppy_fetch)
);

reg [18:0] download_addr;
reg [15:0] download_data;
reg download_write = 0, previous_download_slot = 0;
always @(posedge clk_sys) begin
    if (rom_write) begin
        download_addr <= ioctl_addr[19:1];
        download_data <= {ioctl_data[7:0], ioctl_data[15:8]};
        ioctl_wait <= 1;
    end
    previous_download_slot <= download_slot;
    if (!download_slot)
        download_write <= ioctl_wait;
    if (previous_download_slot && !download_slot && download_write)
        ioctl_wait <= 0;
end

wire slot_req, slot_read;
wire [24:0] slot_addr;
wire [15:0] slot_wdata;
wire [1:0] slot_bytes;
reg slot_granted = 0;
always @(posedge clk_sys)
    if (clk8_en) slot_granted <= !legacy_cpu_slot && slot_req;

wire download_cycle = firmware_loading && download_slot;
wire [24:0] sdram_addr = download_cycle ? (`SDRAM_JAWS_ROM + {6'd0, download_addr}) :
                        slot_granted ? slot_addr :
                        (`SDRAM_DISK_BASE + {3'd0, floppy_memory_addr[22:1]});
wire [15:0] sdram_din = download_cycle ? download_data : slot_granted ? slot_wdata : load_data;
wire [1:0] sdram_bytes = !download_cycle && slot_granted ? slot_bytes : 2'b11;
wire sdram_we = download_cycle ? download_write : slot_granted ? !slot_read : floppy_store;
wire sdram_oe = !download_cycle && (slot_granted ? slot_read : floppy_fetch);

assign SDRAM_CKE = 1;
sdram sdram (
    .init(!pll_locked), .clk_64(clk_mem), .clk_8(clk8),
    .sd_clk(SDRAM_CLK), .sd_data(SDRAM_DQ), .sd_addr(SDRAM_A),
    .sd_dqm({SDRAM_DQMH, SDRAM_DQML}), .sd_cs(SDRAM_nCS), .sd_ba(SDRAM_BA),
    .sd_we(SDRAM_nWE), .sd_ras(SDRAM_nRAS), .sd_cas(SDRAM_nCAS),
    .din(sdram_din), .addr(sdram_addr[23:0]), .ds(sdram_bytes), .we(sdram_we), .oe(sdram_oe), .dout(sdram_out)
);

wire fpu_present, active_matrix;
wire [1:0] model_clock;
wire [3:0] model_ram;
pb030_models models (
    .model({1'b0, model} + 3'd1), .enabled(), .niagara(), .fpu_present(fpu_present),
    .active_matrix(active_matrix), .clock_id(model_clock), .ram_mb(model_ram)
);

// 50 MHz for the CPU bus and 68882, 25 MHz for the 68030 kernel. The 140's
// 16 MHz and the Econo speeds are made by skipping kernel clocks.
wire cpu_clk, kernel_clk, cpu_clock_locked;
pll_pb030 pb030_pll (
    .refclk(CLK_50M), .outclk(cpu_clk), .kernel_clk(kernel_clk), .locked(cpu_clock_locked)
);

pb030_board #(.PB140_ONLY(1), .SPLIT_CLOCK(1), .WITH_FPU(PB170_FPU)) powerbook (
    .trace_mode(status[44:43]),
    .clk(clk_sys), .cpu_clk(cpu_clk), .kernel_clk(kernel_clk), .phi1(clk16_en),
    .clock_id(model_clock), .ram_mb(model_ram), .fpu_present(fpu_present), .active_matrix(active_matrix),
    .niagara(1'b0), .monitor(3'd0), .vsc_video_clk(1'b0), .vsc_vblank_toggle(1'b0),
    .vsc_timing(), .vsc_pixel_index(8'd0), .vsc_rgb(),
    .reset_n(reset_n && pll_locked && cpu_clock_locked && firmware_ready && !firmware_loading && pram_ready && !pram_restart),
    .auto_power(status[21]), .pmu_wr(pmu_write), .pmu_write_bank(1'b0),
    .pmu_addr(ioctl_addr[12:0]), .pmu_word(ioctl_data), .timestamp(TIMESTAMP),
    .ps2_key(ps2_key_mac), .ps2_mouse(ps2_mouse), .mouse_speed(status[49:48]),
    .capslock(capslock), .cpu_reset_n(), .storage_reset_n(storage_reset_n),
    .floppy_head(floppy_head), .storage_active(storage_active), .storage_target(storage_target),
    .storage_addr(storage_addr), .storage_read(storage_read), .storage_wdata(storage_wdata),
    .storage_rdata(storage_rdata[15:8]), .storage_ready(storage_ready), .scsi_irq(scsi_irq), .scc_irq(scc_irq),
    .slot_req(slot_req), .slot_read(slot_read), .slot_addr(slot_addr), .slot_wdata(slot_wdata),
    .slot_bytes(slot_bytes), .slot_done(slot_granted && clk8_en), .slot_rdata(sdram_out),
    .pram_we(pram_we), .pram_write_addr(pram_write_addr), .pram_write_data(pram_write_data),
    .pram_read_addr(pram_read_addr), .pram_read_data(pram_read_data), .pram_dirty(pram_dirty),
    .mono_select(lcd_select), .mono_addr(lcd_addr), .mono_wdata(lcd_wdata),
    .mono_bytes(lcd_bytes), .mono_read(lcd_read), .mono_blank(lcd_blank), .mono_rdata(lcd_rdata),
    .mono_hs(lcd_hs), .mono_vs(lcd_vs), .mono_vblank_n(lcd_vblank_n), .mono_de(lcd_de), .mono_pixel(lcd_pixel),
    .hsync(), .vsync(), .vblank_n(), .de(), .luma(board_luma), .audio_l(mac_l), .audio_r(mac_r)
);
endmodule
