// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

`timescale 1ns/1ps
// Run with -Ptb_mac_raw_firmware.PORTABLE=0 and =1.
module tb_mac_raw_firmware #(parameter PORTABLE = 0);
    reg clk = 0, download = 0, write_word = 0, pb100 = 0;
    reg [15:0] index = 0;
    reg [26:0] byte_addr = 0;
    wire loading, rom_write, pmu_write, system_ready, pmu_ready;
    mac_raw_firmware #(.PORTABLE(PORTABLE)) dut (.*);
    always #5 clk = !clk;

    localparam SYS = PORTABLE ? 'h40000 : 'h100000;
    localparam PMU = 'h1800;

    task check(input bit sys, pmu);
        if ({system_ready, pmu_ready} !== {sys, pmu})
            $fatal(1, "index %h pb100 %b: expected %b got %b", index, pb100,
                   {sys, pmu}, {system_ready, pmu_ready});
    endtask

    task send(input [15:0] id, input integer length, input integer glitch);
        integer limit;
        begin
            limit = id == 'h80 ? PMU : id == 0 || (PORTABLE && id == 'h40) ? SYS : 0;
            @(negedge clk);
            index = id;
            download = 1;
            @(negedge clk);
            if (loading !== (limit != 0)) $fatal(1, "wrong decode %h", id);
            if ((id == 'h80 && pmu_ready) || (id == (pb100 ? 'h40 : 0) && system_ready))
                $fatal(1, "stale ready during reload");
            write_word = 1;
            for (integer i = 0; i < length; i += 2) begin
                // Duplicate or skip the second word. The rest must stay blocked.
                byte_addr = i == 2 ? i + glitch : i;
                #1;
                if ({rom_write, pmu_write} !==
                    ((i >= limit || (glitch != 0 && i >= 2)) ? 2'b00 :
                     id == 'h80 ? 2'b01 : 2'b10))
                    $fatal(1, "wrong write %h at %h", id, i);
                @(negedge clk);
            end
            download = 0;
            write_word = 0;
            @(negedge clk);
        end
    endtask

    initial begin
        check(0,0);
        send('h80, PMU, 0); check(0,1);
        send(0, SYS-2, 0); check(0,1);
        send(0, SYS+2, 0); check(0,1);
        send(0, SYS, 0); check(1,1);
        send('hc0, 8, 0); check(1,1);
        send('h180, 8, 0); check(1,1);
        send('h100, 8, 0); check(1,1);
        send('h40, 8, 0); check(1,1);
        if (PORTABLE) begin
            pb100 = 1; #1; check(0,1);
            send('h40, SYS, 0); check(1,1);
            send(0, 0, 0); check(1,1);
            pb100 = 0; #1; check(0,1);
            pb100 = 1; #1; check(1,1);
        end
        send('h80, PMU-2, 0); check(1,0);
        send('h80, PMU+2, 0); check(1,0);
        send('h80, PMU, -2); check(1,0);
        send('h80, PMU, 2); check(1,0);
        send('h80, PMU, 0); check(1,1);
        send('h80, 0, 0); check(1,0);
        send('h80, PMU, 0); check(1,1);
        $display("PASS raw firmware PORTABLE=%0d", PORTABLE);
        $finish;
    end
endmodule
