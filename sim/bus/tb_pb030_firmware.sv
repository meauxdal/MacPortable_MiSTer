`timescale 1ns/1ps

module tb_pb030_firmware;
    reg clk = 0;
    always #5 clk = !clk;

    reg download = 0, write_word = 0;
    reg [15:0] index = 0;
    reg [26:0] byte_addr = 0;
    wire loading, rom_write, pmu_write, niagara, jaws_ready, niagara_ready;
    wire [18:0] rom_word_addr;
    wire [12:0] pmu_byte_addr;
    pb030_firmware dut (.*);

    localparam PAIR_BYTES = 'h101800;
    localparam ROM_BYTES = 'h100000;

    task send(input integer length);
        integer offset;
        begin
            @(negedge clk);
            download = 1;
            write_word = 1;
            for (integer addr = 0; addr < length; addr += 2) begin
                byte_addr = addr[26:0];
                offset = addr % PAIR_BYTES;
                #1;
                if (!loading || niagara != (addr >= PAIR_BYTES) ||
                    rom_write != (offset < ROM_BYTES) || pmu_write != (offset >= ROM_BYTES))
                    $fatal(1, "incorrect routing at byte %h", addr);
                if ((rom_write && rom_word_addr != offset[19:1]) ||
                    (pmu_write && pmu_byte_addr != offset[12:0]))
                    $fatal(1, "incorrect destination at byte %h", addr);
                @(negedge clk);
            end
            download = 0;
            write_word = 0;
            @(negedge clk);
        end
    endtask

    initial begin
        download = 1;
        write_word = 1;
        for (integer slot = 0; slot < 3; slot++) begin
            index = {8'd0, slot[1:0], 6'd0};
            @(negedge clk);
            if (loading || rom_write || pmu_write || jaws_ready || niagara_ready)
                $fatal(1, "legacy slot intercepted");
        end
        index = 16'h01c0;
        @(negedge clk);
        if (loading || rom_write || pmu_write) $fatal(1, "index alias");
        download = 0;
        write_word = 0;
        index = 16'h00c0;

        send(16);
        if (jaws_ready || niagara_ready) $fatal(1, "truncated Jaws accepted");
        send(2 * PAIR_BYTES);
        if (!jaws_ready || !niagara_ready) $fatal(1, "complete pairs rejected");
        send(PAIR_BYTES);
        if (!jaws_ready || niagara_ready) $fatal(1, "Jaws-only replacement failed");
        $display("PASS PowerBook firmware slots, boundaries, and pair readiness");
        $finish;
    end
endmodule
