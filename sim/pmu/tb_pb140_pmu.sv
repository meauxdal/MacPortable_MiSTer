// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps

module tb_pb140_pmu;
    reg clk = 0;
    always #16 clk = !clk;

    reg reset = 1;
    reg rom_wr = 0;
    reg [12:0] rom_addr;
    reg [15:0] rom_data;
    reg [7:0] firmware [0:6143];
    string firmware_path;
    reg use_v3;

    integer tick_div = 0;
    wire tick60 = tick_div == 520959;
    always @(posedge clk) tick_div <= tick60 ? 0 : tick_div + 1;

    wire halt_n, reset_n, pmreq_n, pmack_n;
    wire [7:0] pmu_data, via_data, via_rdata;
    reg write_reg = 0;
    reg [3:0] reg_select = 0;
    reg [7:0] write_data = 0;

    pb030_pmu pmu (
        .clk(clk), .reset(reset), .rom_wr(rom_wr), .rom_addr(rom_addr), .rom_data(rom_data),
        .rom_bank(use_v3), .rom_write_bank(use_v3),
        .tick60(tick60), .rtc_1hz(1'b1), .power_on(1'b1), .charger_on(1'b1),
        .anykey(1'b0), .adb_dev_n(1'b1), .adb_host_n(), .pmreq_n(pmreq_n),
        .via_data(via_data), .pmu_data(pmu_data), .pmack_n(pmack_n), .via_cb1(),
        .via_test(), .cpu_halt_n(halt_n), .cpu_reset_n(reset_n), .disp_blank(), .sound_off()
    );
    pb030_misc_glu glu (
        .clk(clk), .reset(reset), .write_reg(write_reg), .reg_select(reg_select),
        .write_data(write_data), .read_data(via_rdata), .pmu_data(pmu_data), .pmack_n(pmack_n),
        .pmreq_n(pmreq_n), .via_data(via_data), .port_b(), .scsi_irq(1'b0), .sound_irq(1'b0), .irq()
    );

    task store(input reg [3:0] sel, input reg [7:0] data);
        @(negedge clk);
        reg_select = sel;
        write_data = data;
        write_reg = 1;
        @(negedge clk);
        write_reg = 0;
    endtask

    initial begin
        use_v3 = $test$plusargs("v3");
        if (!$value$plusargs("rom=%s", firmware_path)) $fatal(1, "Supply +rom=firmware.hex");
        $readmemh(firmware_path, firmware);
        for (integer addr = 0; addr < 6144; addr += 2) begin
            @(negedge clk);
            rom_addr = addr[12:0];
            rom_data = {firmware[addr + 1], firmware[addr]};
            rom_wr = 1;
            @(negedge clk);
            rom_wr = 0;
        end
        repeat (8) @(negedge clk);
        reset = 0;
        wait (halt_n && reset_n);
        $display("Released HALT and RESET at %0t", $time);

        // Send the first byte of a PMU interrupt-status command. Both
        // edges must make the round trip through the firmware and port B.
        store(0, 8'h04);
        repeat (156672) @(negedge clk);
        if (!via_rdata[1]) $fatal(1, "PMACK must be idle high before the command");
        store(1, 8'h78);
        store(0, 8'h00);
        wait (!via_rdata[1]);
        store(0, 8'h04);
        wait (via_rdata[1]);
        // Observe the first firmware countdown after CPU release.
        wait (pmu.mcu.cpu_ram_wr && pmu.mcu.cpu_ram_addr == 8'h25);
        if (pmu.mcu.dout !== 8'h5a)
            $fatal(1, "Unexpected first PMU countdown value %h", pmu.mcu.dout);
        $display("PASS PMU v%0d halt/reset release and request/acknowledge exchange", use_v3 ? 3 : 2);
        $finish;
    end

    initial begin
        #850_000_000;
        $fatal(1, "PMU deadline: HALT=%b RESET=%b REQ=%b ACK=%b MCU address=%h",
               halt_n, reset_n, pmreq_n, pmack_n, pmu.mcu.addr);
    end
endmodule
