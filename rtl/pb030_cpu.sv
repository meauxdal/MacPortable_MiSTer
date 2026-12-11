// PowerBook 68030 bus wrapper. The board supplies the alternating CPU
// phase enables and can stop them during HALT while leaving reset live.
module pb030_cpu (
    input  wire        clk,
    input  wire        phi1,
    input  wire        phi2,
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
    output wire        peripheral_reset_n
);
`ifdef SIM_LEGACY_68000
    // The legacy-only Verilator harness can run without GHDL.
    assign {addr, fc, size, wdata} = 0;
    assign {as_n, ds_n, read_cycle, peripheral_reset_n} = 4'b1111;
`else
    wire run_phases = halt_n || !reset_n;
    tg68k cpu (
        .clk(clk), .clk_k(1'b0), .phi1(phi1 && run_phases), .phi2(phi2 && run_phases),
        .reset_n(reset_n), .ecs(), .cpu_addr(addr), .cpu_as_n(as_n), .cpu_ds_n(ds_n),
        .cpu_rw_n(read_cycle), .cpu_fc(fc), .cpu_siz(size), .cpu_dout(wdata),
        .cpu_din(rdata), .dsack_n(dsack_n), .berr(berr), .cbreq(), .cback(1'b0),
        .ipl_n(ipl_n), .cdis(cache_disable), .coff(2'b00), .pace_en(1'b1), .post_en(1'b0),
        .xc_en(1'b0), .xc_flush(1'b0), .xc_big(1'b0), .dbg_xc(),
        .reset_out_n(peripheral_reset_n), .halted(),
        .dbg_d6(), .dbg_d7(), .dbg_trg(), .dbg_exc(), .dbg_pace(), .dbg_wrap(),
        .dbg_cache(), .dbg_mmuf(), .dbg_rpr(), .dbg_rpk(), .dbg_jtp(), .dbg_jte()
    );
`endif
endmodule
