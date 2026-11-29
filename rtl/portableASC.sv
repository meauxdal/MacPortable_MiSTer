// Original Apple Sound Chip used by the Macintosh Portable and PowerBook 100.
module portableASC (
	input clk, reset,
	input selectASC,
	input [15:1] cpuAddr,
	input [15:0] cpuDataIn,
	input cpuRW, uds_n, lds_n,
	output [15:0] cpuDataOut,
	output irq,
	output signed [15:0] sample_l, sample_r
);
	reg [1:0] mode;
	reg [7:0] control, fifo_control, wave_control, volume, rate;
	reg [7:0] record_control, test_control;
	wire [3:0] fifo_status;
	reg [23:0] phase [0:3], increment [0:3];
	wire stereo = control[1];
	wire fifo_mode = mode == 1;
	wire wave_mode = mode == 2;

	// selectASC includes AS. The byte strobes can arrive after AS on writes.
	reg accessed;
	wire access = selectASC && (!uds_n || !lds_n) && !accessed && !reset;
	always @(posedge clk) begin
		if (reset || !selectASC) accessed <= 0;
		else if (access) accessed <= 1;
	end

	wire at_ram = cpuAddr[15:11] == 0;
	wire reg_hi = access && !cpuRW && !uds_n;
	wire reg_lo = access && !cpuRW && !lds_n;
	wire mode_write = reg_lo && cpuAddr == (16'h0800 >> 1);
	wire fifo_clear = reg_lo && cpuAddr == (16'h0802 >> 1) && cpuDataIn[7];
	wire fifo_reset = fifo_clear || (mode_write && mode != cpuDataIn[1:0]);
	wire status_read = access && cpuRW && !uds_n && cpuAddr == (16'h0804 >> 1);
	wire status_write = reg_hi && cpuAddr == (16'h0804 >> 1);
	wire [1:0] fifo_irq;
	assign irq = |fifo_irq;

	// The nominal Mac rate is the ASC's 15.6672 MHz input clock / 704.
	// The other documented rates use the nearest clk periods.
	reg [10:0] sample_div;
	wire [10:0] sample_last = rate[1:0] == 3 ? 11'd710 :
	                          rate[1:0] == 2 ? 11'd1420 : 11'd1407;
	wire sample_tick = sample_div >= sample_last;
	always @(posedge clk)
		if (reset || sample_tick) sample_div <= 0;
		else sample_div <= sample_div + 1'b1;

	always @(posedge clk) begin
		if (reset) begin
			mode <= 0;
			control <= 0;
			fifo_control <= 0;
			wave_control <= 0;
			volume <= 0;
			rate <= 0;
			record_control <= 0;
			test_control <= 0;
		end else begin
			if (mode_write) mode <= cpuDataIn[1:0];
			if (reg_hi && cpuAddr == (16'h0802 >> 1)) control <= cpuDataIn[15:8];
			if (reg_lo && cpuAddr == (16'h0802 >> 1)) fifo_control <= cpuDataIn[7:0];
			if (reg_lo && cpuAddr == (16'h0804 >> 1)) wave_control <= cpuDataIn[7:0];
			if (reg_hi && cpuAddr == (16'h0806 >> 1)) volume <= cpuDataIn[15:8];
			if (reg_lo && cpuAddr == (16'h0806 >> 1)) rate <= cpuDataIn[7:0];
			if (reg_hi && cpuAddr == (16'h080a >> 1)) record_control <= cpuDataIn[15:8];
			if (reg_lo && cpuAddr == (16'h080e >> 1)) test_control <= cpuDataIn[7:0];
		end
	end

	// Snapshot the status before acknowledgement and hold it through DTACK.
	reg [15:0] reg_read_data;
	wire [1:0] read_voice = {cpuAddr[5], cpuAddr[3]};
	always @(posedge clk) if (access && cpuRW && !at_ram) begin
		case (cpuAddr)
			16'h0800 >> 1: reg_read_data <= {8'h00, 6'b0, mode};
			16'h0802 >> 1: reg_read_data <= {control, fifo_control};
			16'h0804 >> 1: reg_read_data <= {4'b0, fifo_status, wave_control};
			16'h0806 >> 1: reg_read_data <= {volume, rate};
			16'h080a >> 1: reg_read_data <= {record_control, 8'h00};
			16'h080e >> 1: reg_read_data <= {8'h00, test_control};
			default: begin
				if (cpuAddr >= (16'h0810 >> 1) && cpuAddr < (16'h0830 >> 1)) begin
					case (cpuAddr[2:1])
						0: reg_read_data <= {8'h00, phase[read_voice][23:16]};
						1: reg_read_data <= phase[read_voice][15:0];
						2: reg_read_data <= {8'h00, increment[read_voice][23:16]};
						3: reg_read_data <= increment[read_voice][15:0];
					endcase
				end else reg_read_data <= cpuAddr[15:12] == 0 ? 16'h0000 : 16'hffff;
			end
		endcase
	end

	wire [9:0] rd_ptr [0:1], wr_even [0:1], wr_odd [0:1];
	wire [1:0] pop, push_even, push_odd, first_is_odd;
	wire [7:0] fifo_first = uds_n ? cpuDataIn[7:0] : cpuDataIn[15:8];
	wire [15:0] ram_read_data [0:3];
	wire signed [7:0] tap [0:3];
	assign cpuDataOut = at_ram ? ram_read_data[cpuAddr[10:9]] : reg_read_data;

	genvar ch, voice;
	generate
	for (ch = 0; ch < 2; ch = ch + 1) begin : fifo
		reg [9:0] read_ptr, write_ptr;
		reg [10:0] count;
		reg [1:0] status;
		reg pending_irq;
		wire enabled = ch == 0 || stereo;
		wire push = access && !cpuRW && at_ram && cpuAddr[10] == ch &&
		            fifo_mode && enabled && count < 1024;
		wire push_second = push && !uds_n && !lds_n && count < 1023;
		wire [1:0] pushed = {1'b0, push} + {1'b0, push_second};
		wire [10:0] after_push = count + {9'b0, pushed};
		wire full_event = push && after_push >= 1023;
		wire half_event = pop[ch] && count == 512 && !push;

		assign rd_ptr[ch] = read_ptr;
		assign pop[ch] = sample_tick && fifo_mode && enabled && count != 0 && !fifo_reset;
		assign push_even[ch] = push && (!write_ptr[0] || push_second);
		assign push_odd[ch] = push && (write_ptr[0] || push_second);
		assign wr_even[ch] = write_ptr + {9'b0, write_ptr[0]};
		assign wr_odd[ch] = write_ptr + {9'b0, !write_ptr[0]};
		assign first_is_odd[ch] = write_ptr[0];
		assign fifo_status[2*ch +: 2] = status;
		assign fifo_irq[ch] = pending_irq;

		always @(posedge clk) begin
			if (reset || fifo_reset) begin
				read_ptr <= 0;
				write_ptr <= 0;
				count <= 0;
			end else begin
				count <= after_push - {10'b0, pop[ch]};
				if (push) write_ptr <= write_ptr + {8'b0, pushed};
				if (pop[ch]) read_ptr <= read_ptr + 1'b1;
			end
		end

		always @(posedge clk) begin
			if (reset) begin
				status <= 0;
				pending_irq <= 0;
			end
			else if (fifo_clear) status <= status | 2'b10;
			else begin
				if (status_read) begin
					status <= 0;
					pending_irq <= 0;
				end
				if (status_write) begin
					status <= cpuDataIn[8 + 2*ch +: 2];
					if (|cpuDataIn[8 + 2*ch +: 2]) pending_irq <= 1;
				end
				if (push) begin
					if (after_push >= 512) status[0] <= 0;
					if (full_event) status[1] <= 1;
					else if (after_push < 512) status[1] <= 0;
				end
				if (half_event) status <= 2'b01;
				if (full_event || half_event) pending_irq <= 1;
			end
		end
	end

	for (voice = 0; voice < 4; voice = voice + 1) begin : bank
		localparam [15:1] PHASE_ADDR = 15'((16'h0810 + 8*voice) >> 1);
		localparam integer CH = voice / 2;
		wire [23:0] phase_step = phase[voice] + increment[voice];
		wire [23:0] live_phase = sample_tick && wave_mode ? phase_step : phase[voice];
		wire [8:0] audio_addr = wave_mode ? phase_step[23:15] : rd_ptr[CH][8:0];

		always @(posedge clk) begin
			if (reset) begin
				phase[voice] <= 0;
				increment[voice] <= 0;
			end else begin
				phase[voice] <= live_phase;
				if (reg_lo && cpuAddr == PHASE_ADDR) phase[voice][23:16] <= cpuDataIn[7:0];
				if (reg_hi && cpuAddr == PHASE_ADDR + 1) phase[voice][15:8] <= cpuDataIn[15:8];
				if (reg_lo && cpuAddr == PHASE_ADDR + 1) phase[voice][7:0] <= cpuDataIn[7:0];
				if (reg_lo && cpuAddr == PHASE_ADDR + 2) increment[voice][23:16] <= cpuDataIn[7:0];
				if (reg_hi && cpuAddr == PHASE_ADDR + 3) increment[voice][15:8] <= cpuDataIn[15:8];
				if (reg_lo && cpuAddr == PHASE_ADDR + 3) increment[voice][7:0] <= cpuDataIn[7:0];
			end
		end

		// Four 512-byte wavetable banks also form the two 1 KiB FIFOs.
		// Split parity so a FIFO word at an odd pointer still fits in one clock.
		(* ramstyle = "M10K, no_rw_check" *) reg [7:0] even_ram [0:255];
		(* ramstyle = "M10K, no_rw_check" *) reg [7:0] odd_ram [0:255];
		initial begin
			for (integer word_index = 0; word_index < 256; word_index = word_index + 1) begin
				even_ram[word_index] = 0;
				odd_ram[word_index] = 0;
			end
		end
		reg [7:0] cpu_even, cpu_odd, audio_even, audio_odd;
		reg audio_odd_lane;
		wire ram_access = access && at_ram && cpuAddr[10:9] == voice;
		wire direct_write = ram_access && !cpuRW && !fifo_mode;
		wire fifo_even = push_even[CH] && wr_even[CH][9] == (voice % 2);
		wire fifo_odd = push_odd[CH] && wr_odd[CH][9] == (voice % 2);
		wire [7:0] even_addr = fifo_even ? wr_even[CH][8:1] : cpuAddr[8:1];
		wire [7:0] odd_addr = fifo_odd ? wr_odd[CH][8:1] : cpuAddr[8:1];
		wire [7:0] even_data = fifo_even && first_is_odd[CH] ? cpuDataIn[7:0] : fifo_first;
		wire [7:0] odd_data = fifo_odd && first_is_odd[CH] ? fifo_first : cpuDataIn[7:0];

		always @(posedge clk) begin
			if (fifo_even || (direct_write && !uds_n)) even_ram[even_addr] <= even_data;
			else if (ram_access && cpuRW) cpu_even <= even_ram[even_addr];

			if (fifo_odd || (direct_write && !lds_n)) odd_ram[odd_addr] <= odd_data;
			else if (ram_access && cpuRW) cpu_odd <= odd_ram[odd_addr];
		end

		always @(posedge clk) if (sample_tick) begin
			audio_even <= even_ram[audio_addr[8:1]];
			audio_odd <= odd_ram[audio_addr[8:1]];
			audio_odd_lane <= audio_addr[0];
		end

		wire [7:0] sample = audio_odd_lane ? audio_odd : audio_even;
		assign tap[voice] = sample ^ 8'h80;
		assign ram_read_data[voice] = {cpu_even, cpu_odd};
	end
	endgenerate

	reg wave_sample, sample_stereo;
	reg [1:0] fifo_sample, fifo_bank;
	reg signed [7:0] left_fifo, right_fifo;
	reg signed [9:0] left_pcm, right_pcm;
	wire signed [9:0] wave_a = {{2{tap[0][7]}}, tap[0]} + {{2{tap[1][7]}}, tap[1]};
	wire signed [9:0] wave_b = {{2{tap[2][7]}}, tap[2]} + {{2{tap[3][7]}}, tap[3]};
	wire signed [9:0] wave_mono = (wave_a + wave_b) >>> 2;
	wire signed [7:0] fifo_l = fifo_sample[0] ? (fifo_bank[0] ? tap[1] : tap[0]) : left_fifo;
	wire signed [7:0] fifo_r = fifo_sample[1] ? (fifo_bank[1] ? tap[3] : tap[2]) : right_fifo;

	always @(posedge clk) begin
		if (reset || fifo_reset) begin
			wave_sample <= 0;
			fifo_sample <= 0;
			left_fifo <= 0;
			right_fifo <= 0;
			left_pcm <= 0;
			right_pcm <= 0;
		end else begin
			wave_sample <= sample_tick && wave_mode;
			fifo_sample <= pop;
			if (sample_tick) begin
				sample_stereo <= stereo;
				fifo_bank <= {rd_ptr[1][9], rd_ptr[0][9]};
			end

			if (wave_sample) begin
				left_pcm <= sample_stereo ? wave_a >>> 1 : wave_mono;
				right_pcm <= sample_stereo ? wave_b >>> 1 : wave_mono;
			end
			if (|fifo_sample) begin
				left_fifo <= fifo_l;
				right_fifo <= fifo_r;
				left_pcm <= {{2{fifo_l[7]}}, fifo_l};
				right_pcm <= sample_stereo ? {{2{fifo_r[7]}}, fifo_r} : {{2{fifo_l[7]}}, fifo_l};
			end
		end
	end

	// Approximate the external Sony volume stage with a linear digital gain.
	wire signed [3:0] gain = $signed({1'b0, volume[7:5]});
	wire signed [13:0] scaled_l = left_pcm * gain;
	wire signed [13:0] scaled_r = right_pcm * gain;
	assign sample_l = {scaled_l[10:0], 5'b0};
	assign sample_r = {scaled_r[10:0], 5'b0};
endmodule
