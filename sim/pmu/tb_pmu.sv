// tb_pmu.sv -- run the Portable PMU firmware on m50753.sv standalone.
//
// Usage (ModelSim): see sim/pmu/run.ps1. The firmware image is not in git;
// pass it as +rom=<hex file> (one byte per line, $E800 first), made by
// sim/pmu/rom2hex.py from rom/PMU*.bin.
//
// Port inputs idle as MAME's macprtb driver has them: IN port $20 (normal
// boot), P1 $08 (on charger), P2 floating high, P3 bit 7 = PMREQ/ high,
// P4 ADB line high with external pull-ups. INT1 is the 60.15 Hz tick.
// P1 bit 1 is "any key down"; +key=<ms> presses one, which wakes the PMU
// from its power-off loop.

`timescale 1ns/1ps

module tb_pmu;
	reg clk = 0;
	always #15.957 clk = ~clk;          // 31.3344 MHz

	reg reset = 1;
	reg int1 = 0;
	reg [7:0] p2_in = 8'hFF;
	reg       pmreq_n = 1'b1;
	reg       anykey = 1'b0;    // P1 bit 1: a key is down (+key=<ms>)
	integer   key_ms;

	wire [7:0] p0_out, p1_out, p2_out, p3_out, p0_dir, p1_dir, p2_dir, p3_dir;
	wire [3:0] p4_out, p4_dir;
	wire [2:0] ad_channel;
	wire       cycle_ce;

	m50753 dut
	(
		.clk        ( clk ),
		.reset      ( reset ),
		.rom_wr     ( 1'b0 ),
		.rom_addr   ( 13'd0 ),
		.rom_data   ( 8'd0 ),
		.p0_in      ( 8'hFF ),
		.p1_in      ( {6'h02, anykey, 1'b0} ),
		.p2_in      ( p2_in ),
		.p3_in      ( {pmreq_n, 7'h7F} ),
		.p4_in      ( 4'h0F ),
		.p0_out     ( p0_out ), .p1_out ( p1_out ), .p2_out ( p2_out ),
		.p3_out     ( p3_out ), .p4_out ( p4_out ),
		.p0_dir     ( p0_dir ), .p1_dir ( p1_dir ), .p2_dir ( p2_dir ),
		.p3_dir     ( p3_dir ), .p4_dir ( p4_dir ),
		.in_port    ( 8'h20 ),
		.ad_channel ( ad_channel ),
		.ad_value   ( 8'hFF ),
		.int1       ( int1 ),
		.int2       ( 1'b0 ),
		.cycle_ce   ( cycle_ce )
	);

	string romfile;
	integer trace, ms;
	initial begin
		if (!$value$plusargs("rom=%s", romfile)) begin
			$display("need +rom=<hex>");
			$finish;
		end
		$readmemh(romfile, dut.rom);
		if (!$value$plusargs("ms=%d", ms)) ms = 20;
		if (!$value$plusargs("key=%d", key_ms)) key_ms = -1;
		trace = $fopen("pmu_trace.txt", "w");
		repeat (20) @(posedge clk);
		reset = 0;
	end

	// 60.15 Hz INT1: a short pulse every 16.625 ms
	always begin
		#16_625_000;
		int1 = 1;
		#10_000;
		int1 = 0;
	end

	// press a key at key_ms for 100 ms: the PMU's cue to power the Mac on
	initial begin
		wait (!reset);
		if (key_ms >= 0) begin
			#(key_ms * 1_000_000.0);
			anykey = 1;
			#100_000_000;
			anykey = 0;
		end
	end

	// trace each instruction fetch: cycle count, PC, A X Y S P
	longint cycles = 0;
	always @(posedge clk) if (cycle_ce) cycles <= cycles + 1;

	always @(posedge clk)
		if (!reset && dut.cpu.state == 5'd2 && !(dut.cpu.irq && !dut.cpu.P[2]))
			$fdisplay(trace, "%0d %04X A=%02X X=%02X Y=%02X S=%02X P=%02X",
			          cycles, dut.cpu.PC, dut.cpu.A, dut.cpu.X, dut.cpu.Y,
			          dut.cpu.S, dut.cpu.P);
		else if (!reset && dut.cpu.state == 5'd2)
			$fdisplay(trace, "%0d IRQ vec=%04X", cycles, dut.irq_vector);

	// port output changes
	reg [7:0] last0, last1, last2, last3;
	reg [3:0] last4;
	always @(posedge clk) begin
		last0 <= p0_out & p0_dir; last1 <= p1_out & p1_dir;
		last2 <= p2_out & p2_dir; last3 <= p3_out & p3_dir;
		last4 <= p4_out & p4_dir;
		if (!reset && ((p0_out & p0_dir) != last0 || (p1_out & p1_dir) != last1 ||
		    (p2_out & p2_dir) != last2 || (p3_out & p3_dir) != last3 ||
		    (p4_out & p4_dir) != last4))
			$fdisplay(trace, "%0d PORTS P0=%02X/%02X P1=%02X/%02X P2=%02X/%02X P3=%02X/%02X P4=%X/%X",
			          cycles, p0_out, p0_dir, p1_out, p1_dir, p2_out, p2_dir,
			          p3_out, p3_dir, p4_out, p4_dir);
	end

	initial begin
		#1;
		wait (!reset);
		#(ms * 1_000_000.0);
		$fclose(trace);
		$finish;
	end
endmodule
