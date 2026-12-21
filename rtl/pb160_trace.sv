// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Read-only PowerBook 160 LCD overlay. Four samples, newest first.
// Each row is PC, board address, last acknowledged I/O address, then
// I/O byte, three flag digits and the low 12 bits of the transfer count.
module pb160_trace #(
    parameter SAMPLE_BITS = 23 // 168 ms at 50 MHz, independent of VBL
) (
    input wire clk, cpu_clk, reset_n,
    input wire [1:0] mode, // off, live, hold
    input wire [31:0] opcode_pc,
    input wire [31:0] debug_d6, debug_d7,
    input wire [24:0] debug_trap, // taken, vector, opcode
    input wire [63:0] debug_berr_frame, // saved opcode, fault address, SSW
    input wire halted, pmu_halt_n, pmreq_n, pmack_n,
    input wire [2:0] ipl_n,
    input wire as_n, ack, io_cycle,
    input wire [31:0] addr,
    input wire read_cycle,
    input wire [7:0] io_data,
    input wire disp_blank, scsi_irq, sound_irq,
    input wire de, vblank_n,
    input wire [7:0] pixel,
    output wire [7:0] luma
);
    // The error tone uses D6 as a phase accumulator. Preserve the first
    // E33B2724 handler before the tone or monitor can reuse the registers.
    wire handler = opcode_pc == 32'h4084a45e || opcode_pc == 32'h4084a468 ||
                   opcode_pc == 32'h4084a512 || opcode_pc == 32'h4084a54a ||
                   opcode_pc == 32'h4084a574 || opcode_pc == 32'h40802310 ||
                   opcode_pc == 32'h40845c64 || opcode_pc == 32'h408b986c ||
                   opcode_pc == 32'h408b987e;
    reg [31:0] previous_pc;
    reg [127:0] entry_row, trap_row;
    reg captured;
    always @(posedge cpu_clk) begin
        if (!reset_n) begin
            previous_pc <= 0;
            captured <= 0;
            trap_row <= 0;
        end else if (!captured) begin
            previous_pc <= opcode_pc;
            if (debug_trap[24]) begin
                // At vector 2 the live opcode can already be a NOP.
                if (debug_trap[23:16] == 2)
                    trap_row <= {16'heb02, debug_berr_frame[63:48], opcode_pc,
                                 debug_berr_frame[47:16], 16'b0, debug_berr_frame[15:0]};
                else
                    trap_row <= {8'hee, debug_trap[23:0], opcode_pc, debug_d6, debug_d7};
            end else if (trap_row[127:120] == 8'heb) begin
                // E33B2724 default bus-error stub and subsequent SysErr store.
                if (opcode_pc == 32'h408026f0) trap_row[16] <= 1;
                if (opcode_pc == 32'h40802786 && trap_row[16]) trap_row[17] <= 1;
            end
            if (handler) begin
                entry_row <= {opcode_pc, debug_d6, debug_d7, previous_pc};
                captured <= 1;
            end
        end
    end

    // The kernel can be gated and its instruction fetches can hit cache.
    // Sample its opcode PC on the ungated CPU bus clock. Hold the bundle
    // until the next sample, well past the toggle synchronizer delay.
    reg [SAMPLE_BITS-1:0] divider = 0;
    reg [32:0] cpu_sample = 0;
    reg [63:0] registers = 0;
    reg captured_sample = 0;
    reg toggle = 0;
    always @(posedge cpu_clk) begin
        divider <= divider + 1'b1;
        if (&divider) begin
            cpu_sample <= {halted, opcode_pc};
            registers <= {debug_d6, debug_d7};
            captured_sample <= captured; // rows are stable through reset
            toggle <= !toggle;
        end
    end

    (* async_reg = "true" *) reg [1:0] sync = 0;
    reg seen = 0, prev_ack, io_read;
    reg [11:0] count;
    reg [31:0] io_addr;
    reg [7:0] data;
    wire transfer = !as_n && ack;
    // E33B2724 serial monitor: show the test result instead of two
    // addresses that mostly repeat the SCC receive-status register.
    wire monitor_poll = (cpu_sample[31:0] >= 32'h408b98ea && cpu_sample[31:0] <= 32'h408b98f4) ||
                        (cpu_sample[31:0] >= 32'h408b9a10 && cpu_sample[31:0] <= 32'h408b9ab2) ||
                        (cpu_sample[31:0] >= 32'h408ba0a0 && cpu_sample[31:0] <= 32'h408ba0ce);
    reg [127:0] pending;
    reg ready, pending_history, show_history;
    reg [127:0] rows [0:3];
    integer i;
    always @(posedge clk) begin
        sync <= {sync[0], toggle};
        seen <= sync[1];
        prev_ack <= transfer;
        if (!reset_n) begin
            count <= 0;
            io_addr <= 0;
            data <= 0;
            io_read <= 0;
            ready <= 0;
            show_history <= 0;
            for (i = 0; i < 4; i = i + 1) rows[i] <= 0;
        end else begin
            if (transfer && !prev_ack) begin
                count <= count + 1'b1;
                if (io_cycle) begin
                    io_addr <= addr;
                    data <= io_data;
                    io_read <= read_cycle;
                end
            end
            // Keep sampling while hidden so the first Live frame is useful.
            // Change displayed rows only during vertical blanking.
            if (mode == 2) ready <= 0;
            else if (seen != sync[1]) begin
                pending_history <= monitor_poll && captured_sample;
                pending <= {cpu_sample[31:0], monitor_poll ? registers : {addr, io_addr}, data,
                            cpu_sample[32], !pmu_halt_n, pmreq_n, pmack_n,
                            !as_n, ~ipl_n, io_read, disp_blank, scsi_irq, sound_irq, count};
                ready <= 1;
            end else if (!vblank_n && ready) begin
                for (i = 1; i < 4; i = i + 1) rows[i] <= rows[i-1];
                rows[0] <= pending;
                show_history <= pending_history;
                ready <= 0;
            end
        end
    end

    // Four groups of 8 digits in 10 cells each. Shift at cell boundaries
    // so the pixel path needs only a single hex digit and a small glyph ROM.
    reg [3:0] dx = 0, cell_x = 0;
    reg [8:0] y = 0;
    reg was_de = 0;
    reg [127:0] line;
    always @(posedge clk) begin
        was_de <= de;
        if (!vblank_n) y <= 0;
        else if (was_de && !de) y <= y + 1'b1;
        if (!de) begin
            dx <= 0;
            cell_x <= 0;
            if (show_history && y[6])
                line <= y[5] ? trap_row : entry_row;
            else
                line <= rows[y[6:5]];
        end else begin
            dx <= dx + 1'b1;
            if (&dx) begin
                cell_x <= cell_x == 9 ? 0 : cell_x + 1'b1;
                if (cell_x >= 1 && cell_x <= 8) line <= {line[123:0], 4'd0};
            end
        end
    end

    // 5 x 7 font, top row first.
    reg [34:0] glyph;
    always @* case (line[127:124])
        4'h0: glyph = 35'b01110_10001_10011_10101_11001_10001_01110;
        4'h1: glyph = 35'b00100_01100_00100_00100_00100_00100_01110;
        4'h2: glyph = 35'b01110_10001_00001_00010_00100_01000_11111;
        4'h3: glyph = 35'b11110_00001_00001_01110_00001_00001_11110;
        4'h4: glyph = 35'b00010_00110_01010_10010_11111_00010_00010;
        4'h5: glyph = 35'b11111_10000_10000_11110_00001_00001_11110;
        4'h6: glyph = 35'b01110_10000_10000_11110_10001_10001_01110;
        4'h7: glyph = 35'b11111_00001_00010_00100_01000_01000_01000;
        4'h8: glyph = 35'b01110_10001_10001_01110_10001_10001_01110;
        4'h9: glyph = 35'b01110_10001_10001_01111_00001_00001_01110;
        4'ha: glyph = 35'b01110_10001_10001_11111_10001_10001_10001;
        4'hb: glyph = 35'b11110_10001_10001_11110_10001_10001_11110;
        4'hc: glyph = 35'b01111_10000_10000_10000_10000_10000_01111;
        4'hd: glyph = 35'b11110_10001_10001_10001_10001_10001_11110;
        4'he: glyph = 35'b11111_10000_10000_11110_10000_10000_11111;
        4'hf: glyph = 35'b11111_10000_10000_11110_10000_10000_10000;
    endcase
    // Load during the left margin, then output each dot twice.
    reg [4:0] dots;
    wire [2:0] gy = y[3:1] - 3'd4;
    always @(posedge clk) begin
        if (dx == 0)
            dots <= cell_x >= 1 && cell_x <= 8 && y[4:0] >= 8 && y[4:0] < 22 ?
                    glyph[34 - 5 * gy -: 5] : 5'd0;
        else if (!dx[0]) dots <= {dots[3:0], 1'b0};
    end
    wire ink = dx != 0 && dots[4];
    assign luma = mode != 0 && de && y < 128 ? {8{ink}} : pixel;
endmodule
