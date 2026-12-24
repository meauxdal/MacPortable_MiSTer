// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// A single outstanding request is held through completion. SPLIT_CLOCK runs
// the bus at 50 MHz and the kernel at 25 MHz, apart from the board clock.
module pb030_cpu #(
    parameter BOARD_CLOCK = 0,
    parameter SPLIT_CLOCK = 0,
    parameter WITH_33MHZ = 1,
    parameter WITH_FPU = 1
) (
    input  wire        clk,
    input  wire        fast_clk,
    input  wire        kernel_clk,
    input  wire [1:0]  clock_id,  // 16, 25, 33 or 8 MHz
    input  wire        fpu_present,
    input  wire        reset_n,
    input  wire        halt_n,
    output wire [31:0] addr,
    output wire        as_n,
    output wire        ds_n,
    output wire        read_cycle,
    output wire [2:0]  fc,
    output wire [1:0]  size,
    output wire [31:0] wdata,
    input  wire [31:0] rdata,
    input  wire [1:0]  dsack_n,
    input  wire        berr,
    input  wire [2:0]  ipl_n,
    input  wire        cache_disable,
    output wire [31:0] opcode_pc,
    output wire [31:0] debug_d6, debug_d7,
    output wire [24:0] debug_trap,
    output wire [63:0] debug_berr_frame,
    output wire        halted,
    output wire        peripheral_reset_n
);
`ifdef SIM_LEGACY_68000
    // The legacy-only Verilator harness can run without GHDL.
    assign {addr, fc, size, wdata} = 0;
    assign debug_berr_frame = 0;
    assign {opcode_pc, debug_d6, debug_d7, debug_trap, halted} = 0;
    assign {as_n, ds_n, read_cycle, peripheral_reset_n} = 4'b1111;
`else
    wire [31:0] core_addr, core_wdata, fpu_rdata;
    wire [2:0] core_fc;
    wire [1:0] core_size, fpu_ack;
    wire core_as_n, core_ds_n, core_read, core_reset_out;
    (* async_reg = "true" *) reg [1:0] reset_sync = 0, halt_sync = 0;
    (* async_reg = "true" *) reg [2:0] ipl_meta = 7, ipl_sync = 7;
    (* async_reg = "true" *) reg [1:0] peripheral_sync = 0;
    (* async_reg = "true" *) reg [1:0] clock_meta = 0, clock_sync = 0;
    always @(posedge fast_clk or negedge reset_n) begin
        if (!reset_n) reset_sync <= 0;
        else reset_sync <= {reset_sync[0], 1'b1};
    end
    always @(posedge fast_clk) begin
        halt_sync <= {halt_sync[0], halt_n};
        ipl_meta <= ipl_n;
        ipl_sync <= ipl_meta;
        clock_meta <= clock_id;
        clock_sync <= clock_meta;
    end
    always @(posedge clk) peripheral_sync <= {peripheral_sync[0], core_reset_out};
    assign peripheral_reset_n = peripheral_sync[1];

    wire phi1, phi2, clk_k;
    wire run_phases = halt_sync[1] || !reset_sync[1];
    generate if (SPLIT_CLOCK) begin : split
        pb030_phases phases (
            .fast_clk(fast_clk), .kernel_clk(kernel_clk), .run(run_phases),
            .clock_id(clock_sync), .phi1(phi1), .phi2(phi2), .clk_k(clk_k)
        );
    end else begin : single
        assign clk_k = 1'b0;
        wire phase_tick;
        if (BOARD_CLOCK) begin : board_rate
            // Each fabric cycle is a CPU half cycle. Econo halves that rate.
            reg divide_by_two = 0;
            always @(posedge fast_clk) divide_by_two <= !divide_by_two;
            assign phase_tick = clock_sync != 2'd3 || !divide_by_two;
        end else begin : pll_rate
            // Steps are twice the CPU clock in units of 100 Hz.
            reg [19:0] phase_count = 0;
            wire [20:0] step = clock_sync == 2'd0 ? 21'd313344 :
                               clock_sync == 2'd1 ? 21'd500000 :
                               clock_sync == 2'd2 ? 21'd660000 : 21'd156672;
            wire [20:0] sum = {1'b0, phase_count} + step;
            assign phase_tick = sum >= 21'd660000;
            wire [20:0] phase_next = phase_tick ? sum - 21'd660000 : sum;
            always @(posedge fast_clk) phase_count <= phase_next[19:0];
        end
        reg phase = 0;
        assign phi1 = phase_tick && !phase && run_phases;
        assign phi2 = phase_tick && phase && run_phases;
        always @(posedge fast_clk) begin
            if (phase_tick) phase <= !phase;
        end
    end endgenerate

    reg req = 0, reply = 0;
    (* async_reg = "true" *) reg [1:0] req_sync = 0, reply_sync = 0;
    reg [69:0] payload, board_payload;
    reg [34:0] result;
    reg sent = 0, board_busy = 0;
    wire active = !core_as_n && !core_ds_n;
    wire cpu_space = core_fc == 3'd7;
    wire fpu_cs = active && cpu_space && core_addr[19:13] == 7'b0010001;
    wire fpu_enabled = WITH_FPU && fpu_present;
    wire reply_valid = sent && reply_sync[1] == req;
    assign {addr, wdata, read_cycle, fc, size} = board_payload;
    assign as_n = !board_busy;
    assign ds_n = !board_busy;
    always @(posedge fast_clk) begin
        if (!reset_sync[1]) begin
            req <= 0;
            reply_sync <= 0;
            sent <= 0;
        end else begin
            reply_sync <= {reply_sync[0], reply};
            if (!active) sent <= 0;
            else if (!cpu_space && !sent && reply_sync[1] == req) begin
                payload <= {core_addr, core_wdata, core_read, core_fc, core_size};
                req <= !req;
                sent <= 1;
            end
        end
    end
    always @(posedge clk) begin
        if (!reset_n) begin
            req_sync <= 0;
            board_busy <= 0;
            reply <= 0;
        end else begin
            req_sync <= {req_sync[0], req};
            if (!board_busy && req_sync[1] != reply) begin
                board_payload <= payload;
                board_busy <= 1;
            end else if (board_busy && (berr || dsack_n != 2'b11)) begin
                result <= {rdata, dsack_n, berr};
                board_busy <= 0;
                reply <= req_sync[1];
            end
        end
    end

    // The kernel's clock is never above 25 MHz. At 33 MHz the pace counts
    // 33 clocks in 25 instead, so only code held up by the bus is slower.
    wire pace_33 = SPLIT_CLOCK && WITH_33MHZ && clock_sync == 2'd2;
    // Fewer cached translations save logic while retaining the page walker.
    wire [56:0] debug_exception;
    assign {debug_trap, opcode_pc} = debug_exception;
    tg68k #(.ATC_ENTRIES(8), .KCLK(SPLIT_CLOCK)) cpu (
        .clk(fast_clk), .clk_k(clk_k), .phi1(phi1), .phi2(phi2),
        .reset_n(reset_sync[1]), .ecs(), .cpu_addr(core_addr), .cpu_as_n(core_as_n), .cpu_ds_n(core_ds_n),
        .cpu_rw_n(core_read), .cpu_fc(core_fc), .cpu_siz(core_size), .cpu_dout(core_wdata),
        .cpu_din(fpu_cs ? fpu_rdata : result[34:3]),
        .dsack_n(fpu_cs && fpu_enabled ? fpu_ack : reply_valid ? result[2:1] : 2'b11),
        .berr((fpu_cs && !fpu_enabled) || (reply_valid && result[0])), .cbreq(), .cback(1'b0),
        .ipl_n(ipl_sync), .cdis(cache_disable), .coff(2'b00), .pace_en(1'b1), .pace_33(pace_33), .post_en(1'b0),
        .xc_en(1'b0), .xc_flush(1'b0), .xc_big(1'b0), .dbg_xc(),
        .reset_out_n(core_reset_out), .halted(halted),
        .dbg_berr_frame(debug_berr_frame),
        .dbg_d6(debug_d6), .dbg_d7(debug_d7), .dbg_trg(), .dbg_exc(debug_exception), .dbg_pace(), .dbg_wrap(),
        .dbg_cache(), .dbg_mmuf(), .dbg_rpr(), .dbg_rpk(), .dbg_jtp(), .dbg_jte()
    );

`ifdef SIMULATION
    localparam FPU_UCODE = "";
`else
    localparam FPU_UCODE = "rtl/fpu/ucode/";
`endif
    generate
        if (WITH_FPU) begin : with_fpu
            se30_fpu #(
                .UROM_HEX({FPU_UCODE, "ucode.urom.hex"}), .NROM_HEX({FPU_UCODE, "ucode.nrom.hex"}),
                .ENTRY_HEX({FPU_UCODE, "ucode.entry.hex"}), .KROM_HEX({FPU_UCODE, "ucode.krom.hex"}),
                .NSEL_HEX({FPU_UCODE, "ucode.nsel.hex"}), .CVT_HEX({FPU_UCODE, "ucode.cvt.hex"}),
                .CVSEL_HEX({FPU_UCODE, "ucode.cvsel.hex"}), .TADJ_HEX({FPU_UCODE, "ucode.tadj.hex"})
            ) fpu (
                // The split bus leaves the CPU one fast clock late, so the FPU
                // runs on phi2 there, as on the 25 MHz IIci.
                .clk(fast_clk), .ce(SPLIT_CLOCK ? phi2 : phi1), .reset(!reset_sync[1] || !core_reset_out || !fpu_enabled),
                .cs(fpu_cs && fpu_enabled), .rw(core_read), .a(core_addr[4:0]), .din(core_wdata),
                .dout(fpu_rdata), .dsack_n(fpu_ack), .dbg_exop(), .dbg_clocks(), .dbg_err(), .dbg_state(), .dbg_busy()
            );
        end else begin : no_fpu
            assign fpu_rdata = 0;
            assign fpu_ack = 2'b11;
        end
    endgenerate
`endif
endmodule

// The 140 and 160 projects. The PLL's 25 MHz rising edge coincides with phi1.
// Decide each whole pair one cycle ahead so HALT never strands a half cycle.
module pb030_phases (
    input wire fast_clk, kernel_clk, run,
    // 0: 15.6672 MHz, 3: 7.8336 MHz, else 25 MHz (33 MHz is the pace's)
    input wire [1:0] clock_id,
    output reg phi1 = 0, phi2 = 0,
    output wire clk_k
);
    // Sample midway between PLL edges to identify the upcoming 50 MHz slot.
    reg before_rise = 0;
    always @(negedge fast_clk) before_rise <= !kernel_clk;

    // The slower clocks are averages that keep both phases of each enabled
    // pair: 9792 or 4896 of every 15625.
    wire slow = clock_id == 2'd0 || clock_id == 2'd3;
    reg [13:0] fraction = 0;
    wire [14:0] sum = {1'b0, fraction} + (clock_id == 2'd3 ? 15'd4896 : 15'd9792);
    wire [14:0] remainder = sum - 15'd15625;
    reg enable_pair = 0;
    always @(posedge fast_clk) begin
        if (before_rise) begin
            enable_pair <= run && (!slow || sum >= 15'd15625);
            if (run && slow)
                fraction <= sum >= 15'd15625 ? remainder[13:0] : sum[13:0];
        end
        // Same falling edge of kernel_clk as the clock control block.
        phi1 <= !before_rise && enable_pair;
        phi2 <= phi1;
    end

`ifdef SIMULATION
    reg gate = 0;
    always @(negedge kernel_clk) gate <= enable_pair;
    assign clk_k = kernel_clk && gate;
`else
    altclkctrl #(
        .clock_type("Global Clock"), .number_of_clocks(1),
        .ena_register_mode("falling edge"), .intended_device_family("Cyclone V")
    ) kernel_gate (.inclk({3'b000, kernel_clk}), .clkselect(2'b00),
                   .ena(enable_pair), .outclk(clk_k));
`endif
endmodule
