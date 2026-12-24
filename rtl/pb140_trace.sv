// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// PowerBook 140 blackout trace. The PMU, CPU and board state is frozen
// when the LCD blanks after running, or when the CPU halts, and drawn
// over the top of the screen until the Mac lights the LCD again.
// Row format: docs/development.md, "PowerBook 140 blackout trace".
module pb140_trace (
    input wire clk, cpu_clk,
    input wire [1:0] mode, // automatic, show now, off
    input wire reset_n, pmu_reset_n, pmu_halt_n, power_requested,
    input wire disp_blank, sound_off, pmreq_n, pmack_n,
    input wire pmu_ram_wr, pmu_rom_rd,
    input wire [15:0] pmu_addr,
    input wire [7:0] pmu_ram_data,
    input wire [31:0] opcode_pc,
    input wire [24:0] debug_trap, // taken, vector, opcode
    input wire halted, as_n,
    input wire [31:0] addr,
    input wire de, vblank_n, pixel,
    output wire luma
);
    // Nothing here is reset: a board reset is one of the suspects, and it
    // must not erase its own evidence.
    reg [63:0] commands = 0;    // writes to PMU $11, newest in the low byte
    reg [31:0] arguments = 0;   // PMU $13-$16, MATT for a real power-off
    reg [31:0] battery = 0;     // PMU $21-$24
    reg [23:0] power = 0;       // PMU $2C-$2E
    always @(posedge clk) if (pmu_ram_wr) begin
        case (pmu_addr[7:0])
            8'h11: commands <= {commands[55:0], pmu_ram_data};
            8'h13: arguments[31:24] <= pmu_ram_data;
            8'h14: arguments[23:16] <= pmu_ram_data;
            8'h15: arguments[15:8] <= pmu_ram_data;
            8'h16: arguments[7:0] <= pmu_ram_data;
            8'h21: battery[31:24] <= pmu_ram_data;
            8'h22: battery[23:16] <= pmu_ram_data;
            8'h23: battery[15:8] <= pmu_ram_data;
            8'h24: battery[7:0] <= pmu_ram_data;
            8'h2c: power[23:16] <= pmu_ram_data;
            8'h2d: power[15:8] <= pmu_ram_data;
            8'h2e: power[7:0] <= pmu_ram_data;
            default: ;
        endcase
    end

    // PMU jumps, by the last address read before each one. A wait loop
    // enters once. Newest in the low word.
    reg [127:0] jumps = 0;
    reg [15:0] rom_addr = 0;
    always @(posedge clk) if (pmu_rom_rd) begin
        rom_addr <= pmu_addr;
        if (pmu_addr != rom_addr && pmu_addr != rom_addr + 1'b1 && rom_addr != jumps[15:0])
            jumps <= {jumps[111:0], rom_addr};
    end

    // CPU exceptions other than A-line traps and interrupts.
    // The CPU has its own clock. Hold each one there and pass it over with a
    // toggle. The next exception is always many clocks away.
    reg [127:0] exceptions = 0;
    reg [55:0] trap_hold = 0;
    reg trap_d = 0, trap_toggle = 0;
    (* async_reg = "true" *) reg [2:0] trap_sync = 0;
    wire [7:0] vector = debug_trap[23:16];
    wire interrupt = vector >= 8'd24 && vector < 8'd32;
    always @(posedge cpu_clk) begin
        trap_d <= debug_trap[24];
        if (debug_trap[24] && !trap_d && vector != 8'd10 && !interrupt) begin
            trap_hold <= {vector, debug_trap[15:0], opcode_pc};
            trap_toggle <= !trap_toggle;
        end
    end
    always @(posedge clk) begin
        trap_sync <= {trap_sync[1:0], trap_toggle};
        if (trap_sync[2] != trap_sync[1])
            exceptions <= {exceptions[63:0], trap_hold[55:48], 8'd0, trap_hold[47:0]};
    end

    // The PC crosses by request and reply, so a sample is never torn. The
    // halt flag is delayed to arrive after the PC and exception behind it.
    reg [31:0] pc_hold = 0, pc = 0;
    reg pc_req = 0, pc_ack = 0;
    (* async_reg = "true" *) reg [1:0] pc_req_sync = 0, pc_ack_sync = 0;
    (* async_reg = "true" *) reg [23:0] halt_sync = 0;
    wire cpu_halted = halt_sync[23];
    always @(posedge cpu_clk) begin
        pc_req_sync <= {pc_req_sync[0], pc_req};
        if (pc_req_sync[1] != pc_ack) begin
            pc_hold <= opcode_pc;
            pc_ack <= pc_req_sync[1];
        end
    end
    always @(posedge clk) begin
        halt_sync <= {halt_sync[22:0], halted};
        pc_ack_sync <= {pc_ack_sync[0], pc_ack};
        if (pc_ack_sync[1] == pc_req) begin
            pc <= pc_hold;
            pc_req <= !pc_req;
        end
    end

    // Kind 1: LCD blanked. 2: CPU halted with the LCD on. 3: shown by hand.
    reg blank_d = 1, halted_d = 0, vblank_d = 0;
    reg armed = 0, frozen = 0;
    wire blanked = armed && disp_blank && !blank_d;
    wire stopped = armed && cpu_halted && !halted_d && !frozen;
    wire live = mode == 2'd1 && !frozen && vblank_d && !vblank_n;
    wire [3:0] kind = blanked ? 4'd1 : stopped ? 4'd2 : 4'd3;
    wire [31:0] flags = {12'hb14, kind, 3'd0, cpu_halted, 2'd0, as_n, sound_off,
                         reset_n, pmu_reset_n, pmu_halt_n, power_requested,
                         1'b0, disp_blank, pmreq_n, pmack_n};
    reg [127:0] rows [0:3];
    integer i;
    initial for (i = 0; i < 4; i = i + 1) rows[i] = 0;
    always @(posedge clk) begin
        blank_d <= disp_blank;
        halted_d <= cpu_halted;
        vblank_d <= vblank_n;
        // Hold the rows until the LCD next comes back on.
        if (!disp_blank) armed <= 1;
        if (blanked || stopped) frozen <= 1;
        else if (blank_d && !disp_blank) frozen <= 0;
        if (blanked || stopped || live) begin
            rows[0] <= {flags, pc, addr, 8'd0, power};
            rows[1] <= {commands, arguments, battery};
            rows[2] <= jumps;
            rows[3] <= exceptions;
        end
    end

    // Same layout as pb160_trace: four groups of 8 digits, 16 clocks per
    // cell and 32 lines per row.
    reg [3:0] dx = 0, cell_x = 0;
    reg [8:0] y = 0;
    reg was_de = 0;
    reg [127:0] line = 0;
    always @(posedge clk) begin
        was_de <= de;
        if (!vblank_n) y <= 0;
        else if (was_de && !de) y <= y + 1'b1;
        if (!de) begin
            dx <= 0;
            cell_x <= 0;
            line <= rows[y[6:5]];
        end else begin
            dx <= dx + 1'b1;
            if (&dx) begin
                cell_x <= cell_x == 9 ? 4'd0 : cell_x + 1'b1;
                if (cell_x >= 1 && cell_x <= 8) line <= {line[123:0], 4'd0};
            end
        end
    end
    wire [34:0] glyph;
    trace_hex_glyph font (.digit(line[127:124]), .glyph(glyph));
    reg [4:0] dots = 0;
    wire [2:0] gy = y[3:1] - 3'd4;
    always @(posedge clk) begin
        if (dx == 0)
            dots <= cell_x >= 1 && cell_x <= 8 && y[4:0] >= 8 && y[4:0] < 22 ?
                    glyph[34 - 5 * gy -: 5] : 5'd0;
        else if (!dx[0]) dots <= {dots[3:0], 1'b0};
    end
    wire show = mode == 2'd1 || (mode == 2'd0 && frozen);
    assign luma = show && de && y < 128 ? dx != 0 && dots[4] : pixel;
endmodule
