// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// The 68030 PowerBook board, real PMU firmware and ROM, once per model.
// +model=1..4 is the 140, 145, 145B or 170 (rtl/pb030_models.sv). Built with
// NIAGARA defined, 5..7 is the 160, 165 or 180.
// +boot runs an unmodified ROM instead of pb030_models_rom.py's and logs
// where the CPU is until +ms=<n>.
`timescale 1ps/1ps
`include "rtl/sdram_map.vh"
`ifdef NIAGARA
`define FAMILY_140 0
`else
`define FAMILY_140 1
`endif
module tb_pb030_models;
    // As pll_pb030.v picks its frequencies. It must come first.
`ifdef PB030_33MHZ
    localparam CLOCK_33 = 1;
`else
    localparam CLOCK_33 = 0;
`endif
    wire fast, kernel;
    pll_pb030 pll (.refclk(1'b0), .outclk(fast), .kernel_clk(kernel), .locked());
    reg clk = 0, phi = 0, reset_n = 0;
    always #15957 clk = !clk;
    always @(posedge clk) phi <= !phi;

    reg [2:0] model = 1;
    wire niagara;
    wire fpu_present, active_matrix;
    wire [1:0] clock_id;
    wire [3:0] ram_mb;
    pb030_models models (.model(model), .enabled(), .niagara(niagara), .fpu_present(fpu_present),
                         .active_matrix(active_matrix), .clock_id(clock_id), .ram_mb(ram_mb));

    wire req, rd;
    wire [24:0] sa;
    wire [15:0] sw;
    wire [1:0] sb;
    reg done = 0, granted = 0, vblank_n = 0;
    reg [15:0] q;
    pb030_board #(.PB140_ONLY(`FAMILY_140), .SPLIT_CLOCK(1), .CLOCK_33(CLOCK_33), .WITH_FPU(1)) board (
        .clk(clk), .cpu_clk(fast), .kernel_clk(kernel), .phi1(phi),
        .clock_id(clock_id), .ram_mb(ram_mb), .fpu_present(fpu_present), .active_matrix(active_matrix),
        .niagara(niagara), .monitor(3'd0), .vsc_video_clk(1'b0), .vsc_vblank_toggle(1'b0),
        .vsc_pixel_index(8'd0), .reset_n(reset_n), .auto_power(1'b1), .trace_mode(2'd0),
        .pmu_wr(1'b0), .pmu_write_bank(1'b0), .pmu_addr(13'd0), .pmu_word(16'd0), .timestamp(33'd0),
        .ps2_key(11'd0), .ps2_mouse(25'd0), .mouse_speed(2'd0), .storage_rdata(8'd0), .storage_ready(1'b1),
        .scsi_irq(1'b0), .scc_irq(1'b0), .slot_req(req), .slot_read(rd), .slot_addr(sa),
        .slot_wdata(sw), .slot_bytes(sb), .slot_done(done), .slot_rdata(q),
        .pram_we(1'b0), .pram_write_addr(8'd0), .pram_write_data(8'd0), .pram_read_addr(8'd0),
        .mono_rdata(16'd0), .mono_hs(1'b1), .mono_vs(1'b1), .mono_vblank_n(vblank_n),
        .mono_de(1'b0), .mono_pixel(1'b0)
    );

    // The top's 8 MHz SDRAM slots.
    reg [15:0] rom [0:524287], ram [0:4194303];
    reg [1:0] div = 0;
    integer line = 0;
    always @(posedge clk) begin
        div <= div + 1'b1;
        line <= line == 520939 ? 0 : line + 1;
        vblank_n <= line > 32940;
        done <= 0;
        if (div == 0) begin
            granted <= req && !done && !granted;
            if (granted && req) begin
                done <= 1;
                if (sa >= `SDRAM_JAWS_ROM) q <= rom[sa[18:0]];
                else begin
                    q <= ram[sa[21:0]];
                    if (!rd && sb[1]) ram[sa[21:0]][15:8] <= sw[15:8];
                    if (!rd && sb[0]) ram[sa[21:0]][7:0] <= sw[7:0];
                end
            end
        end
    end
    function [31:0] long(input [23:0] addr);
        long = {ram[addr[22:1]], ram[addr[22:1] + 1]};
    endfunction

    // Clocks per DBRA from the writes around each loop.
    realtime mark [0:3], mix [0:7];
    integer k;
    always @(posedge clk) if (done && !rd && sw == 1) begin
        for (k = 0; k < 4; k = k + 1) if (sa == 'h809 + 2 * k) mark[k] <= $realtime;
        for (k = 0; k < 8; k = k + 1) if (sa == 'h821 + 2 * k) mix[k] <= $realtime;
    end

    // Clocks per cached DBRA in each of the two loops. Six is the 68030's own
    // figure, which the TG68K's pace keeps to. Bender's takes 8 in the first
    // loop and 9 in the second.
`ifdef PB030_MC68030
    localparam FULL_CLOCKS = 8, ECONO_CLOCKS = 9;
`else
    localparam FULL_CLOCKS = 6, ECONO_CLOCKS = 6;
`endif
    function automatic real spin_ns(input integer clocks, input [1:0] id);
        spin_ns = clocks * 1000.0 / (id == 2 ? 33.0 : id == 1 ? 25.0 : id == 0 ? 15.6672 : 7.8336);
    endfunction
    function automatic bit close(input real a, b);
        close = a - b < 1.0 && b - a < 1.0;
    endfunction
    integer i, ms = 1500, want_full, want_low, want_max;
    real full_ns, econo_ns;
    initial begin
        if (!$value$plusargs("model=%d", i)) i = 1;
        model = i[2:0];
        void'($value$plusargs("ms=%d", ms));
        for (i = 0; i < 4194304; i = i + 1) ram[i] = 0;
        $readmemh("rom.hex", rom);
        #1;
        if (niagara) $readmemh("pmu.hex", board.pmu.mcu.second_rom.rom_hi);
        else $readmemh("pmu.hex", board.pmu.mcu.rom);
        #1000000 reset_n = 1;
        if ($test$plusargs("boot")) begin
            for (i = 0; i < ms; i = i + 50) begin
                #50_000_000_000;
                $display("model %0d %5d ms PC %h box %h MMU32 %h ticks %h blank %b halted %b", model,
                         $rtoi($realtime / 1e9), board.opcode_pc, ram['h659][7:0], ram['h659][15:8],
                         long('h16a), board.disp_blank, board.halted);
                $fflush;
            end
            $finish;
        end
        for (i = 0; i < 200 && long('h1028) == 0; i = i + 1) #5_000_000_000;
        // One box flag serves a whole family: $0F for the 140's, $1B for the
        // 160's. Only the FPU tells a 170 apart (Apple's 140/170 note, "Machine
        // identification"). The Jaws speed routine calls 25 the highest speed
        // on every model.
        want_max = clock_id == 2 ? 33 : 25;
        want_full = clock_id == 2 ? 33 : clock_id == 1 ? 25 : 16;
        want_low = clock_id != 0 ? 16 : 8;
        full_ns = (mark[1] - mark[0]) / 20000000.0;
        econo_ns = (mark[3] - mark[2]) / 20000000.0;
        $display("model %0d: box %h, speeds %0d/%0d, Econo %0d/%0d, DBRA %.0f and %.0f ns, straps %h, RAM at 3 MB %h, end %h FP0 %h",
                 model, ram['h801][15:8], ram['h802], ram['h803], ram['h804], ram['h805],
                 full_ns, econo_ns, ram['h806][15:8], long('h1020), long('h1028), long('h1024));
        if (ram['h801][15:8] != (niagara ? 'h1b : 'h0f)) $fatal(1, "box flag");
        if (ram['h802] != want_max || ram['h803] != want_full) $fatal(1, "speed");
        if (ram['h804] != want_max || ram['h805] != want_low) $fatal(1, "Econo speed");
        $display("model %0d: ns per loop of ten ADD.L %0d, cached MOVE.L (A0),D0 %0d, MOVE.L D0,(A0) %0d, MULU.W %0d",
                 model, $rtoi((mix[1] - mix[0]) / 1000000.0), $rtoi((mix[3] - mix[2]) / 1000000.0),
                 $rtoi((mix[5] - mix[4]) / 1000000.0), $rtoi((mix[7] - mix[6]) / 1000000.0));
        if (!close(full_ns, spin_ns(FULL_CLOCKS, clock_id)) ||
            !close(econo_ns, spin_ns(ECONO_CLOCKS, clock_id != 0 ? 0 : 3))) $fatal(1, "CPU clock");
        if (ram['h806][15:8] != (niagara ? {7'd1, clock_id == 2} : {6'd0, !active_matrix, clock_id != 0})) $fatal(1, "straps");
        if (long('h1020) != (ram_mb > 3 ? 32'ha5a55a5a : 32'hffffffff)) $fatal(1, "RAM size");
        if (long('h1028) != (fpu_present ? 32'h600d : 32'hde000b)) $fatal(1, "FPU presence");
        if (fpu_present && long('h1024) != 7) $fatal(1, "FPU result");
        // The EASC reaches the speaker with the DFAC (microphone path only) at
        // $00, as the ROM leaves it, and with the PMU's sound power on.
        force board.easc_l = 16'sd12345;
        force board.easc_r = -16'sd12345;
        #1000000;
        if (board.sound_off || board.audio_l != 16'sd12345 || board.audio_r != -16'sd12345)
            $fatal(1, "sound output");
        $display("PASS model %0d", model);
        $finish;
    end
endmodule
