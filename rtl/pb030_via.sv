// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// VIA1 and the battery-backed serial RTC on the 68030 PowerBook boards.
module pb030_via (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        c16_en,
    input  wire        e_clk,
    input  wire        select_via,
    input  wire        strobe,
    input  wire [3:0]  reg_select,
    input  wire        read_cycle,
    input  wire [7:0]  write_data,
    output wire [7:0]  read_data,
    output wire        irq_n,
    input  wire [3:0]  cpu_id,
    input  wire        via_test,
    input  wire        via_cb1,
    input  wire        tick60,
    output wire        rtc_1hz,
    output wire        floppy_head,
    output wire        scc_req,
    input  wire [32:0] timestamp,
    input  wire        pram_we,
    input  wire [7:0]  pram_write_addr,
    input  wire [7:0]  pram_write_data,
    input  wire [7:0]  pram_read_addr,
    output wire [7:0]  pram_read_data,
    output wire        pram_dirty
);
    wire [7:0] pa_o, pa_oe, pb_o, pb_oe;
    wire [7:0] pa_i = {1'b1, cpu_id[3], 1'b0, cpu_id[2], 1'b0, cpu_id[1:0], via_test};
    wire rtc_out, rtc_oe;
    wire rtc_clk = pb_oe[1] && pb_o[1];
    wire rtc_cs_n = !pb_oe[2] || pb_o[2];
    wire rtc_data = !pb_oe[0] || pb_o[0];
    assign floppy_head = pa_oe[5] && pa_o[5];
    assign scc_req = !pa_oe[7] || pa_o[7];

    se30_via via1 (
        .clk(clk), .c16_en(c16_en), .reset_n(reset_n), .e_clk(e_clk),
        .sel(select_via), .strobe(strobe), .rs(reg_select), .rw(read_cycle),
        .wdata(write_data), .rdata(read_data), .irq_n(irq_n),
        .pa_in(pa_i), .pa_out(pa_o), .pa_oe(pa_oe),
        .pb_in({4'b0000, 1'b1, rtc_cs_n, rtc_clk, !rtc_oe || rtc_out}),
        .pb_out(pb_o), .pb_oe(pb_oe), .ca1(tick60), .ca2_in(rtc_1hz),
        .ca2_out(), .ca2_oe(), .cb1_in(via_cb1), .cb1_out(), .cb1_oe(),
        .cb2_in(1'b1), .cb2_out(), .cb2_oe(), .dbg_ifr(), .dbg_ier()
    );

    se30_rtc rtc (
        .clk(clk), .timestamp(timestamp), .cs_n(rtc_cs_n), .sck(rtc_clk),
        .d_in(rtc_data), .d_out(rtc_out), .d_oe(rtc_oe), .one_hz(rtc_1hz),
        .h_we(pram_we), .h_addr(pram_write_addr), .h_wdata(pram_write_data),
        .h_raddr(pram_read_addr), .h_rdata(pram_read_data), .pram_wr(pram_dirty), .dbg()
    );
endmodule
