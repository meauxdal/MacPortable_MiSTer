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

// Legacy combined 030 projects only.
// Main sends boot3.rom at index $00C0: a 1 MiB system ROM immediately
// followed by the 6 KiB Jaws PMU ROM and, optionally, the Niagara pair
// in the same layout. Each transfer starts at byte zero.
module pb030_firmware (
    input  wire        clk,
    input  wire        download,
    input  wire [15:0] index,
    input  wire        write_word,
    input  wire [26:0] byte_addr,
    output wire        loading,
    output wire        rom_write,
    output wire        pmu_write,
    output wire        niagara,
    output wire [18:0] rom_word_addr,
    output wire [12:0] pmu_byte_addr,
    output reg         jaws_ready = 1'b0,
    output reg         niagara_ready = 1'b0
);
    localparam [26:0] PMU_START = 27'h100000;
    localparam [26:0] PAIR_END  = 27'h101800;
    localparam [26:0] FILE_END  = 27'h203000;

    reg was_loading = 1'b0;
    reg [26:0] next_addr = 0;
    reg bad_transfer = 1'b0;

    assign loading = download && index == 16'h00c0;
    wire valid_word = loading && write_word && byte_addr < FILE_END &&
                      byte_addr == next_addr && !bad_transfer;
    assign niagara = byte_addr >= PAIR_END;
    wire [26:0] pair_addr = niagara ? byte_addr - PAIR_END : byte_addr;
    assign rom_write = valid_word && pair_addr < PMU_START;
    assign pmu_write = valid_word && pair_addr >= PMU_START;
    assign rom_word_addr = pair_addr[19:1];
    assign pmu_byte_addr = pair_addr[12:0];

    always @(posedge clk) begin
        was_loading <= loading;
        if (loading) begin
            jaws_ready <= 1'b0;
            niagara_ready <= 1'b0;
            if (valid_word)
                next_addr <= next_addr + 27'd2;
            else if (write_word)
                bad_transfer <= 1'b1;
        end else if (was_loading) begin
            jaws_ready <= next_addr >= PAIR_END;
            niagara_ready <= next_addr == FILE_END && !bad_transfer;
            next_addr <= 0;
            bad_transfer <= 1'b0;
        end
    end
endmodule
