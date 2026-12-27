// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Bender's 68030 (rtl/cpu/mc68030) as the PowerBooks' CPU, with the
// registers the trace overlays read. pb030_cpu.sv puts its pins on the board
// and beside the 68882.
//
// The CPU takes two clocks, rising together: clk at its own speed and clk_2x
// at twice that. pb030_phases stops both in whole pairs for the slower
// speeds and for HALT, so the CPU itself never sees either.
module pb030_mc68030 (
    input  wire        clk, clk_2x,
    input  wire        reset_n,
    output wire [31:0] addr,
    output wire        as_n, ds_n, read_cycle,
    output wire [2:0]  fc,
    output wire [1:0]  size,
    output wire [31:0] wdata,
    input  wire [31:0] rdata,
    input  wire [1:0]  dsack_n,     // DSACK1, DSACK0
    input  wire        berr,
    input  wire        fpu_cycle,   // the 68882 answers this one
    input  wire [2:0]  ipl_n,
    input  wire        cache_disable,
    output wire        reset_out_n, // low while a RESET instruction runs
    output wire        halted,

    // One CPU clock late. For the clock after a handler starts these still
    // show the instruction that trapped, with debug_trap[24] high.
    output reg  [31:0] opcode_pc = 0,
    output wire [24:0] debug_trap,       // taken, vector, opcode
    output reg  [31:0] debug_d6 = 0, debug_d7 = 0,
    output wire [63:0] debug_berr_frame  // opcode, fault address, SSW
);
    // Nothing on the board answers CPU space, apart from the 68882 and the
    // interrupt acknowledges, which are all autovectored.
    wire cpu_space = fc == 3'd7;
    wire iack = cpu_space && addr[19:16] == 4'hf;
    wire vacant = cpu_space && !iack && !fpu_cycle;

    // This CPU would take an interrupt while the 68882 says busy, but it then
    // starts the instruction over instead of going back to polling, and the
    // 68882 runs it twice. Clear Interrupts Allowed in that reply, so the
    // interrupt waits for the end of the instruction.
    wire fpu_busy = fpu_cycle && addr[4:1] == 4'd0 && rdata[31] && rdata[28:25] == 4'b0100;

`ifdef SIMULATION
    localparam ROMS = "", UCODE = "";
`else
    localparam ROMS = "rtl/cpu/mc68030/rom/", UCODE = "rtl/cpu/";
`endif
    reg reset_q = 0;
    always @(posedge clk) reset_q <= reset_n;

    wire [31:0] pc, fault_addr, reg_data;
    wire [15:0] opcode, fault_ssw;
    wire exception, dispatch, reg_we, reset_oe;
    wire [4:0] reg_addr;
    wire [1:0] reg_size;
    // The microcode is Bender's but for two changes. At $6B6, a PMOVE to TC,
    // SRP or CRP goes on with the instructions already prefetched, as a real
    // 68030 does, instead of fetching them again through the new map. At $32A,
    // $332 and $6D3-$6FC, a bit field in memory is read and written with only
    // the bytes it covers, not always four, so that one in an I/O register
    // leaves the next registers alone.
    mc68030_top_trace #(
        .CPU_MODEL(2), .DECODE_HEX({ROMS, "mc68030_decode.memh"}),
        .UCODE_HEX({UCODE, "mc68030_ucode_prefetch.memh"})
    ) cpu (
        .clk_80(clk_2x), .clk_40(clk), .ce(1'b1), .reset_n_i(reset_q), .reset_n_oe(reset_oe),
        .a(addr), .fc(fc), .siz(size), .rw(read_cycle), .rmc_n(), .as_n(as_n), .ds_n(ds_n),
        .dben_n(), .ecs_n(), .ocs_n(), .ciout_n(), .cbreq_n(), .bus_oe(), .d_o(wdata), .d_oe(),
        .d_i(rdata & ~{7'd0, fpu_busy, 24'd0}),
        .dsack0_n(dsack_n[0]), .dsack1_n(dsack_n[1]), .sterm_n(1'b1),
        .berr_n(!(berr || (vacant && !as_n))), .halt_n(1'b1), .avec_n(!(iack && !as_n)),
        // As with the TG68K: only 32-bit ports, RAM and ROM, are cached.
        .ciin_n(dsack_n == 2'b00), .cback_n(1'b1),
        .br_n(1'b1), .bg_n(), .bgack_n(1'b1), .ipl_n(ipl_n), .ipend_n(),
        .cdis_n(!cache_disable), .mmudis_n(1'b1), .refill_n(), .status_n(),
        .snoop_we(1'b0), .snoop_addr(32'd0),  // only the CPU writes RAM
        .dbg_pc(pc), .dbg_sr(), .dbg_halted(halted),
        .retire_valid(), .retire_pc(), .retire_ir(), .retire_sr(), .retire_regs(),
        .trace_ir(opcode), .trace_exc(exception), .trace_dispatch(dispatch),
        .trace_fault_addr(fault_addr), .trace_fault_ssw(fault_ssw),
        .trace_we(reg_we), .trace_waddr(reg_addr), .trace_wsize(reg_size), .trace_wdata(reg_data)
    );
    assign reset_out_n = !reset_oe;

    reg [7:0] vector = 0;
    reg [15:0] opcode_q = 0;
    // The CPU drops its exception flag a little before the handler starts.
    reg pending = 0, taken = 0;
    wire [31:0] keep = reg_size == 2'b01 ? 32'hffffff00 : reg_size == 2'b10 ? 32'hffff0000 : 32'd0;
    always @(posedge clk) begin
        opcode_pc <= pc;
        opcode_q <= opcode;
        pending <= !dispatch && (exception || pending);
        // The reset exception ends with no vector.
        taken <= dispatch && (exception || pending) && vector != 0;
        if (!reset_q) vector <= 0;
        else if (reg_we && reg_addr == 5'd27) vector <= reg_data[9:2];
        else if (taken) vector <= 0;
        if (reg_we) begin
            if (reg_addr == 5'd6) debug_d6 <= (debug_d6 & keep) | (reg_data & ~keep);
            if (reg_addr == 5'd7) debug_d7 <= (debug_d7 & keep) | (reg_data & ~keep);
        end
    end
    assign debug_trap = {taken, vector, opcode_q};
    assign debug_berr_frame = {opcode_q, fault_addr, fault_ssw};
endmodule
