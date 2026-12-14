// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Main sends one WIDE transfer per file. Only a completed, contiguous
// replacement qualifies a slot. Slot 1 is a second system ROM on Portable
// and reserved for future video firmware on standalone 030 targets.
module mac_raw_firmware #(
    parameter PORTABLE = 0
) (
    input  wire        clk, download, write_word, pb100,
    input  wire [15:0] index,
    input  wire [26:0] byte_addr,
    output wire        loading, rom_write, pmu_write,
    output wire        system_ready, pmu_ready
);
    localparam [26:0] SYSTEM_BYTES = PORTABLE ? 27'h40000 : 27'h100000;
    wire [1:0] slot = index[7:6];
    wire recognized = index == 16'h0000 || index == 16'h0080 ||
                      (PORTABLE && index == 16'h0040);
    reg [2:0] complete = 0;
    reg [1:0] active_slot = 0;
    reg active = 0, bad = 0;
    reg [26:0] next_addr = 0;
    wire [26:0] limit = (active ? active_slot : slot) == 2 ? 27'h1800 : SYSTEM_BYTES;
    wire valid = recognized && (!active || slot == active_slot) &&
                 !bad && byte_addr == next_addr && byte_addr < limit;

    assign loading = download && (active || recognized);
    assign rom_write = loading && write_word && valid && slot != 2;
    assign pmu_write = loading && write_word && valid && slot == 2;
    assign system_ready = (PORTABLE && pb100) ? complete[1] : complete[0];
    assign pmu_ready = complete[2];

    always @(posedge clk) begin
        if (loading) begin
            if (!active) begin
                active <= 1;
                active_slot <= slot;
                complete[slot] <= 0;
            end
            if (!recognized || (active && slot != active_slot))
                bad <= 1;
            if (write_word) begin
                if (valid) next_addr <= next_addr + 27'd2;
                else bad <= 1;
            end
        end else if (active) begin
            complete[active_slot] <= !bad && next_addr == limit;
            next_addr <= 0;
            active <= 0;
            bad <= 0;
        end
    end
endmodule
