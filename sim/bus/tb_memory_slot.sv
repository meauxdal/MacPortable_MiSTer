`timescale 1ns/1ps

module tb_memory_slot;
	reg clk = 0;
	always #5 clk = ~clk;
	reg as_n = 1, uds_n = 1, lds_n = 1, rw = 1;
	reg [23:0] addr = 24'h900002;
	reg load_req = 0;
	wire ready, latch, cpu_slot, rom_n, ram_oe_n, ram_we_n, load_ack;

	addrController_top dut (
		.clk(clk), .ramMB(4'd1), .cpuAddr(addr), .memoryOverlayOn(1'b0),
		._cpuAS(as_n), ._cpuUDS(uds_n), ._cpuLDS(lds_n), ._cpuRW(rw),
		.memoryReady(ready), .memoryLatch(latch), .cpuBusControl(cpu_slot),
		._romOE(rom_n), ._ramOE(ram_oe_n), ._ramWE(ram_we_n),
		.dskLoadReqInt(load_req), .dskLoadReqExt(1'b0), .dskLoadAckInt(load_ack),
		.dskLoadAddrInt(22'd0), .dskLoadAddrExt(22'd0),
		.dskFetchReqInt(1'b0), .dskFetchReqExt(1'b0),
		.dskFetchAddrInt(22'd0), .dskFetchAddrExt(22'd0)
	);

	task automatic check_completion;
		if (ready !== 1'b0) $fatal(1, "Memory ready before the slot finished");
		@(posedge clk);
		@(negedge clk);
		if (ready !== 1'b1) $fatal(1, "Completed memory cycle was not acknowledged");
	endtask

	initial begin
		// Arrive after the slot begins. The ROM command must wait for the next one.
		wait (cpu_slot);
		@(negedge clk);
		as_n = 0;
		{uds_n, lds_n} = 2'b00;
		#1;
		if ({ready, rom_n} !== 2'b01) $fatal(1, "Late ROM request used an active slot");
		wait (latch);
		if (rom_n !== 1'b0) $fatal(1, "ROM select missing from granted slot");
		check_completion;
		as_n = 1;
		{uds_n, lds_n} = 2'b11;

		@(negedge clk);
		addr = 24'h000010;
		as_n = 0;
		rw = 0;
		repeat (16) begin
			@(negedge clk);
			if ({ready, ram_we_n} !== 2'b01) $fatal(1, "Write started before its byte strobe");
		end
		lds_n = 0;
		load_req = 1;
		wait (latch);
		if ({ram_oe_n, ram_we_n} !== 2'b10) $fatal(1, "Wrong SDRAM command for a RAM write");
		check_completion;

		// A change of direction under AS must invalidate the previous acknowledgment.
		lds_n = 1;
		rw = 1;
		@(negedge clk);
		lds_n = 0;
		#1;
		if (ready !== 1'b0) $fatal(1, "New transfer inherited the previous acknowledgment");
		wait (latch);
		if ({ram_oe_n, ram_we_n} !== 2'b01) $fatal(1, "Wrong SDRAM command for a RAM read");
		check_completion;
		as_n = 1;
		lds_n = 1;
		wait (load_ack);
		if ({cpu_slot, rom_n, ram_oe_n, ram_we_n} !== 4'b0111)
			$fatal(1, "Floppy write conflicted with a CPU slot");
		$display("PASS: SDRAM slot boundaries, late strobes, direction changes and floppy arbitration");
		$finish;
	end

	initial #4000 $fatal(1, "SDRAM slot test timed out");
endmodule
