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
