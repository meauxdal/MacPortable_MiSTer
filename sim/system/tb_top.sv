// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// tb_top.sv -- whole-core simulation of MacPortable.sv under Verilator.
//
// Runs the real emu top (stand-ins for the PLL, hps_io and SDRAM in
// stubs.sv) with the real Mac ROM and PMU firmware, and writes to the run
// folder:
//   io.log      every 68000 access to I/O (anything but RAM, ROM and video
//               RAM), with repeats of the same access folded into a count;
//               interrupt acknowledges too
//   pc.log      every +report_ms (default 50 ms) of simulated time: the
//               256-byte code pages the CPU fetched from most, so a stall
//               shows up as one page taking every fetch
//   screen.pbm  the 640x400 video RAM at the end (1 = black, as stored)
// and prints the last 48 jump targets at the end.
//
// Plusargs: +ms=<simulated milliseconds> (default 1500), +report_ms=<n>,
// +status=<hex> (OSD status bits; see stubs.sv), +screen_ms=<n> (also dump
// video RAM to screen_<ms>.pbm every n ms).

`timescale 1ps/1ps

module tb_top;
	// clk_mem: 62.6688 MHz, twice the 31.3344 MHz clk_sys
	reg clk = 0;
	always #7978 clk = ~clk;

	emu emu (
		.CLK_50M(clk),
		.RESET(1'b0),
		.OSD_STATUS(1'b0),
		.UART_RXD(1'b1),
		.UART_CTS(1'b0),
		.UART_DSR(1'b0),
		.SD_MISO(1'b0),
		.SD_CD(1'b0),
		.USER_IN(7'h7F)
	);

	wire        sclk = emu.clk_sys;
	wire        as_n = emu._cpuAS;
	wire [23:0] addr = {emu.cpuAddr[23:1], 1'b0};
	wire  [2:0] fc   = emu.cpuFC;
	wire        rw   = emu._cpuRW;
	wire        uds  = !emu._cpuUDS;
	wire        lds  = !emu._cpuLDS;

	integer ms = 1500, report_ms = 50;
	integer io_f, pc_f;
	initial begin
		void'($value$plusargs("ms=%d", ms));
		void'($value$plusargs("report_ms=%d", report_ms));
		io_f = $fopen("io.log", "w");
		pc_f = $fopen("pc.log", "w");
	end

	// ---- one bus cycle: latch at AS fall, report at AS rise ----
	reg        as_d = 1'b1;
	reg [23:0] c_addr;
	reg  [2:0] c_fc;
	reg        c_rw, c_uds, c_lds;
	reg [15:0] c_data;
	reg  [3:0] c_kind;   // 0 none, 1 VIA, 2 SCC, 3 SCSI, 4 SWIM, 5 ASC,
	                     // 6 PDS ID, 7 unmapped, 8 IACK

`ifdef MAC_POWERBOOK_030
	reg pb030_entry = 0;
`ifdef MAC_POWERBOOK_160
	reg key_sent = 0;
	initial if ($test$plusargs("keyboot")) begin
		wait (emu.powerbook.reset_n);
		if (emu.powerbook.auto_power) $fatal(1, "Use STATUS=0 for +keyboot");
		// Leave enough time for an unintended automatic boot, then tap Space.
		#65_000_000_000;
		@(negedge sclk);
		key_sent = 1;
		emu.hps_io.sim_key = {2'b11, 9'h029};
		#5_000_000_000;
		@(negedge sclk);
		emu.hps_io.sim_key = {2'b00, 9'h029};
	end
	always @(posedge sclk)
		if ($test$plusargs("keyboot") && !key_sent && emu.pb030_cpu_reset_n)
			$fatal(1, "160 released CPU reset before key press");
`endif
	reg [31:0] last_030_fetch = 0;
	integer transfers = 0;
	// Sample the acknowledged value. At device_start a peripheral such as
	// SCSI may still be waiting for data. DSACK can span several clocks.
	wire [2:0] pb_pins = {emu.powerbook.pmreq_n, emu.powerbook.pmack_n,
	                      emu.powerbook.disp_blank};
	wire pb_ack = !emu.powerbook.as_n && !emu.powerbook.ds_n &&
	              emu.powerbook.dsack_n != 2'b11;
	reg [2:0] prev_pins = 0;
	reg prev_ack = 0;
	always @(posedge sclk) if ($test$plusargs("trace030")) begin
		prev_pins <= pb_pins;
		prev_ack <= pb_ack;
		if (prev_pins != pb_pins)
			$fwrite(io_f, "%10.4f ms REQ/ACK=%b blank=%b PMU=%h fetch=%h\n",
			        $realtime / 1e9, pb_pins[2:1], pb_pins[0],
			        emu.powerbook.pmu.mcu.addr, last_030_fetch);
		if (pb_ack && !prev_ack && !emu.powerbook.memory && !emu.powerbook.display)
			$fwrite(io_f, "%10.4f ms target=%h addr=%h read=%b data=%h fetch=%h\n",
			        $realtime / 1e9, emu.powerbook.target, emu.powerbook.addr,
			        emu.powerbook.read_cycle,
			        emu.powerbook.read_cycle ? emu.powerbook.rdata : emu.powerbook.wdata,
			        last_030_fetch);
	end
	always @(posedge sclk) if (!emu.powerbook.as_n && emu.powerbook.berr)
		$fwrite(io_f, "%10.3f ms BERR addr=%h read=%b fetch=%h\n",
		        $realtime / 1e9, emu.powerbook.addr, emu.powerbook.read_cycle, last_030_fetch);
	always @(posedge sclk) if (emu.powerbook.device_start) begin
		transfers <= transfers + 1;
		if (emu.powerbook.read_cycle && emu.powerbook.fc[1:0] == 2)
			last_030_fetch <= emu.powerbook.addr;
		if (transfers < 16 || transfers % 8192 == 0)
			$display("[%0t ps] 030 #%0d addr=%h read=%b", $time, transfers,
			         emu.powerbook.addr, emu.powerbook.read_cycle);
	end
	final $display("030 transfers=%0d fetch=%h addr=%h halt_n=%b blank=%b PMU=%h REQ/ACK=%b%b",
	               transfers, last_030_fetch, emu.powerbook.addr, emu.powerbook.pmu_halt_n,
	               emu.powerbook.disp_blank, emu.powerbook.pmu.mcu.addr,
	               emu.powerbook.pmreq_n, emu.powerbook.pmack_n);
	always @(posedge emu.clk_sys) begin
		if ($test$plusargs("pb030") && emu.powerbook.device_start &&
		    emu.powerbook.addr[31:28] == 4'h4 && !pb030_entry) begin
			pb030_entry <= 1;
			$display("68030 PowerBook entered high ROM at %h (%0t ps)", emu.powerbook.addr, $time);
		end
	end

	final begin
		if ($test$plusargs("pb030"))
			$display("68030 PowerBook summary: model=%d pair=%b CPU reset released=%b entered high ROM=%b",
			         emu.pb030_model, emu.firmware_ready, emu.pb030_cpu_reset_n, pb030_entry);
	end
`endif

	function automatic [3:0] kind_of(input [2:0] f);
		if (f == 3'b111)           kind_of = 4'd8;
		else if (emu.selectVIA)    kind_of = 4'd1;
		else if (emu.selectSCC)    kind_of = 4'd2;
		else if (emu.selectSCSI)   kind_of = 4'd3;
		else if (emu.selectSWIM)    kind_of = 4'd4;
		else if (emu.selectASC)    kind_of = 4'd5;
		else if (emu.selectPDSID)  kind_of = 4'd6;
		else if (emu.selectNone)   kind_of = 4'd7;
		else                       kind_of = 4'd0;
	endfunction

	function automatic string kind_name(input [3:0] k);
		case (k)
		1: kind_name = "VIA ";
		2: kind_name = "SCC ";
		3: kind_name = "SCSI";
		4: kind_name = "SWIM";
		5: kind_name = "ASC ";
		6: kind_name = "PDS ";
		7: kind_name = "NONE";
		8: kind_name = "IACK";
		default: kind_name = "?   ";
		endcase
	endfunction

	// fold identical consecutive I/O accesses
	reg [63:0] last_key = '1;
	integer    repeat_n = 0;
	integer    io_lines = 0;
	reg [23:0] last_pc;      // last program fetch, shown with each access

	task automatic io_emit(input [3:0] k);
		reg [63:0] key;
		key = {k, c_addr, c_rw, c_uds, c_lds, c_data, 1'b0};
		if (key == last_key) begin
			repeat_n++;
			return;
		end
		if (repeat_n) $fwrite(io_f, "    ... x%0d\n", repeat_n + 1);
		repeat_n = 0;
		last_key = key;
		if (io_lines < 2000000) begin
			$fwrite(io_f, "%10.3f ms  pc~%06h  %s %s %06h %s%s = %04h\n",
			        $realtime / 1e9, last_pc, kind_name(k), c_rw ? "R" : "W",
			        c_addr, c_uds ? "U" : "-", c_lds ? "L" : "-", c_data);
			io_lines++;
		end
	endtask

	// ---- program fetches ----
	reg [23:0] last_fetch = 0;
	reg [23:0] jumps [0:47];
	integer    jump_i = 0;
	int        page_hits [int];
	longint    fetches = 0;

	always @(posedge sclk) begin
		as_d <= as_n;
		if (as_d && !as_n) begin
			c_addr = addr; c_fc = fc; c_rw = rw; c_uds = uds; c_lds = lds;
			c_kind = kind_of(fc);
			if (fc[1:0] == 2'b10) begin
				if (addr != last_fetch + 24'd2) begin
					jumps[jump_i] = addr;
					jump_i = (jump_i + 1) % 48;
				end
				last_fetch = addr;
				last_pc = addr;
				page_hits[addr[23:8]]++;
				fetches++;
			end
		end
		if (!as_n)
			c_data = c_rw ? emu.dataControllerDataOut : emu.cpuDataOut;
		if (!as_d && as_n && c_kind != 0)
			io_emit(c_kind);
	end

	// ---- the power-up chain: report each change ----
	wire [7:0] pwr_chain = {emu.pmu_reset, emu.n_reset, emu.dc0.autoKey,
	                        emu.dc0.anykey, emu.dc0.pmuCpuRun,
	                        emu.dc0.isResetting, emu._cpuReset,
	                        emu.dio_download};
	reg  [7:0] pwr_chain_d = 8'hFF;
	wire [7:0] pmu_p0 = emu.dc0.pmu.p0_out & emu.dc0.pmu.p0_dir;
	reg  [7:0] pmu_p0_d = 8'h00;
	always @(posedge sclk) if (!$test$plusargs("pb030")) begin
		pwr_chain_d <= pwr_chain;
		pmu_p0_d <= pmu_p0;
		if (pwr_chain != pwr_chain_d)
			$display("%10.3f ms  pmu_reset=%0d n_reset=%0d autoKey=%0d anykey=%0d cpu_run=%0d isResetting=%0d _cpuReset=%0d download=%0d",
			         $realtime / 1e9, pwr_chain[7], pwr_chain[6], pwr_chain[5],
			         pwr_chain[4], pwr_chain[3], pwr_chain[2], pwr_chain[1],
			         pwr_chain[0]);
		if (pmu_p0 != pmu_p0_d)
			$display("%10.3f ms  PMU P0 (power) = %02h", $realtime / 1e9, pmu_p0);
	end

	// ---- +dbg_adb: each ADB command the PMU sends, as adb_bus decodes it
	// (the first 80, then a count every 500 ms) ----
	reg  [2:0] adb_state_d = 3'd0;
	integer adb_n = 0, adb_rst = 0;
	real    adb_next = 500.0;
	reg     adb_host_d = 1'b1;
	integer adb_edges = 0;
	real    adb_t = 0.0;
	always @(posedge sclk)
		if ($test$plusargs("dbg_adb")) begin
			adb_state_d <= emu.dc0.adb.state;
			if (adb_state_d == 3'd2 && emu.dc0.adb.state == 3'd3) begin
				adb_n = adb_n + 1;
				if (adb_n <= 80)
					$display("%10.3f ms  ADB cmd %02h", $realtime / 1e9,
					         emu.dc0.adb.cmd);
			end
			if (adb_n <= 40 && emu.dc0.adb.state != adb_state_d)
				$display("%10.3f ms  ADB state %0d -> %0d (high %0d us, low %0d us)",
				         $realtime / 1e9, adb_state_d, emu.dc0.adb.state,
				         emu.dc0.adb.high_us, emu.dc0.adb.low_us);
			if (emu.dc0.adb.kbd_listen3 || emu.dc0.adb.mouse_listen3)
				$display("%10.3f ms  ADB listen R3 %s data %04h", $realtime / 1e9,
				         emu.dc0.adb.mouse_listen3 ? "mouse" : "kbd",
				         emu.dc0.adb.rx_data);
			if (emu.dc0.adb.bus_reset)
				adb_rst = adb_rst + 1;
			// the first 120 edges of the PMU's line drive, with the time
			// spent in the previous level
			adb_host_d <= emu.dc0.adb.host_n;
			if (adb_host_d != emu.dc0.adb.host_n) begin
				adb_edges = adb_edges + 1;
				if (adb_edges <= 120)
					$display("%10.3f ms  ADB host %s after %0.1f us %s, bus %0d",
					         $realtime / 1e9,
					         emu.dc0.adb.host_n ? "release" : "pull",
					         ($realtime - adb_t) / 1e6,
					         emu.dc0.adb.host_n ? "low" : "high",
					         emu.dc0.pmu.adb_line);
				adb_t = $realtime;
			end
			if ($realtime / 1e9 >= adb_next) begin
				$display("%10.3f ms  ADB commands so far %0d, reset clocks %0d",
				         $realtime / 1e9, adb_n, adb_rst);
				adb_next = adb_next + 500.0;
			end
		end

	// ---- +dbg_dl: the first download handshakes, clock by clock ----
	integer dl_n = 0;
	always @(posedge sclk)
		if ($test$plusargs("dbg_dl") && emu.dio_download && dl_n < 120) begin
			dl_n++;
			$display("dl %0d wr=%0d wait=%0d dio=%0d dio_write=%0d st=%0d addr=%0h",
			         dl_n, emu.ioctl_write, emu.ioctl_wait, emu.dioBusControl,
			         emu.dio_write, emu.hps_io.st, emu.ioctl_addr);
		end

	// ---- periodic report of the busiest code pages ----
	always begin
		#(report_ms * 64'd1_000_000_000);
`ifdef MAC_POWERBOOK_030
		$fwrite(pc_f, "%8.1f ms reset_n=%b transfers=%0d fetch=%h addr=%h blank=%b\n",
		        $realtime / 1e9, emu.pb030_cpu_reset_n, transfers, last_030_fetch,
		        emu.powerbook.addr, emu.powerbook.disp_blank);
		$fflush(pc_f);
		$fflush(io_f);
`else
		begin
			int best [3];
			int best_n [3];
			for (int i = 0; i < 3; i++) begin best[i] = -1; best_n[i] = 0; end
			foreach (page_hits[p]) begin
				int n = page_hits[p];
				for (int i = 0; i < 3; i++) begin
					if (n > best_n[i]) begin
						for (int j = 2; j > i; j--) begin
							best[j] = best[j-1]; best_n[j] = best_n[j-1];
						end
						best[i] = p; best_n[i] = n;
						break;
					end
				end
			end
			$fwrite(pc_f, "%8.1f ms  reset=%0d  fetches=%0d ", $realtime / 1e9,
			        !emu._cpuReset, fetches);
			for (int i = 0; i < 3; i++)
				if (best[i] >= 0)
					$fwrite(pc_f, " %06h:%0d", best[i] << 8, best_n[i]);
			$fwrite(pc_f, "\n");
			$fflush(pc_f);
			$fflush(io_f);
			page_hits.delete();
			fetches = 0;
		end
`endif
	end

	// ---- end of run ----
	initial begin
		#(ms * 64'd1_000_000_000);
		finish_run();
	end

	// ---- optional screen dumps every +screen_ms: screen_<ms>.pbm ----
	integer screen_ms = 0;
	initial void'($value$plusargs("screen_ms=%d", screen_ms));
	always begin
		#(64'd1_000_000_000);
		if (!$test$plusargs("pb030") && screen_ms > 0 && int'($realtime / 1e9) % screen_ms == 0)
			dump_screen($sformatf("screen_%0d.pbm", int'($realtime / 1e9)));
	end

	task automatic dump_screen(string name);
		integer f;
		f = $fopen(name, "w");
		$fwrite(f, "P1\n640 400\n");
		for (int a = 0; a < 16000; a++) begin
			reg [15:0] w;
			w = {emu.lcd.vram_hi[a], emu.lcd.vram_lo[a]};
			for (int b = 15; b >= 0; b--) $fwrite(f, "%0d", w[b]);
			if (a % 40 == 39) $fwrite(f, "\n");
		end
		$fclose(f);
	endtask

	task automatic finish_run();
`ifdef MAC_POWERBOOK_160
		if ($test$plusargs("keyboot")) begin
			if (!key_sent || !pb030_entry || !emu.pb030_cpu_reset_n)
				$fatal(1, "160 did not boot after key press before deadline");
			$display("PASS 160 waited for key and entered high ROM");
		end
`endif
`ifndef MAC_POWERBOOK_030
		$display("[%0t ps] end of run; last PC fetch %06h", $time, last_pc);
		$write("last jump targets, oldest first:");
		for (int i = 0; i < 48; i++) begin
			if (i % 8 == 0) $write("\n ");
			$write(" %06h", jumps[(jump_i + i) % 48]);
		end
		$write("\n");
		dump_screen("screen.pbm");
`endif
		if (repeat_n) $fwrite(io_f, "    ... x%0d\n", repeat_n + 1);
		$fclose(io_f);
		$fclose(pc_f);
		$finish;
	endtask
endmodule
