// Apple's 140/170 developer note describes a linear 16-bit, byte-addressed
// VRAM window. FEE00000 and FEE08000 share the same 32 KiB SRAM.
module pb030_ddc (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        read_cycle,
    input  wire [14:0] addr,
    input  wire [3:0]  byte_enable,
    input  wire [31:0] wdata,
    output wire [31:0] rdata,
    output reg         done,
    input  wire        blank,
    output wire        hsync,
    output wire        vsync,
    output wire        vblank_n,
    output wire        de,
    output wire        pixel
);
    wire [1:0] lanes = addr[1] ? byte_enable[1:0] : byte_enable[3:2];
    wire [15:0] word_in = addr[1] ? wdata[15:0] : wdata[31:16];
    wire [15:0] word_out;
    assign rdata = {word_out, word_out};

    always @(posedge clk) done <= reset_n && start;
    portableVideo scanout (
        .clk(clk), .selectVRAM(reset_n && start), .cpuAddr(addr[14:1]),
        .cpuDataIn(word_in), ._cpuRW(read_cycle), ._cpuUDS(!lanes[1]), ._cpuLDS(!lanes[0]),
        .cpuDataOut(word_out), .dispBlank(blank), .hsync(hsync), .vsync(vsync),
        ._vblank(vblank_n), .de(de), .pixelOut(pixel)
    );
endmodule
