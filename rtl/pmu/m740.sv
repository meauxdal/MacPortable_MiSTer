// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

//
// m740.sv -- Mitsubishi 740-series CPU (as in the M50753 Power Manager).
//
// The 740 is a 6502 with extra instructions: bit set/clear/test on the
// accumulator and zero page (SEB, CLB, BBS, BBC), LDM, COM, TST, RRF, BRA,
// JMP/JSR through zero page, JSR to the special page $FFxx, WIT and STP,
// and the T flag (P bit 5). With T set, ADC/AND/CMP/EOR/LDA/ORA/SBC use the
// zero-page byte addressed by X in place of A. The stack lives in page 0.
// Opcode map and behaviour follow MAME's dm740.lst and om740.lst.
//
// Timing model: an instruction does all its bus accesses in its first few
// clk cycles, then waits until it has used as many CPU cycles (ce pulses)
// as the real part takes. m740_cycles.vh holds those counts, generated from
// MAME's microcode by tools/m740_cycles.py. Accesses therefore land early
// within an instruction, but instruction and interrupt timing match. ce
// must leave at least 24 clk cycles between pulses.
//
// Bus: a read raises re for one clk with addr, which then holds; the
// slave may register it (block RAM), and the core samples din two clks
// after re. A write raises we with addr and dout. Dummy cycles of the real
// part make no access here.
//

module m740
(
	input  wire        clk,
	input  wire        ce,          // one pulse per CPU cycle
	input  wire        reset,       // synchronous, active high

	input  wire        irq,         // an enabled request is pending
	input  wire [15:0] irq_vector,  // its vector address

	output reg  [15:0] addr,
	output reg  [7:0]  dout,
	output reg         re,
	output reg         we,
	input  wire [7:0]  din,

	output wire        waiting      // in WIT or STP
);

`include "m740_cycles.vh"

	localparam FC = 0, FZ = 1, FI = 2, FD = 3, FB = 4, FT = 5, FV = 6, FN = 7;

	reg  [7:0]  A, X, Y, S, P;
	reg  [15:0] PC;

	// -------------------------------------------------------------------
	// decode

	localparam [4:0]
		M_IMP = 0,  M_IMM = 1,  M_ZPG = 2,  M_ZPX = 3,  M_ZPY = 4,
		M_ABA = 5,  M_ABX = 6,  M_ABY = 7,  M_IDX = 8,  M_IDY = 9,
		M_REL = 10, M_BZR = 11, M_BAR = 12, M_IMZ = 13, M_ZPI = 14,
		M_SPG = 15, M_IND = 16, M_ADR = 17;

	localparam [4:0]
		K_NOP  = 0,  K_LD   = 1,  K_ALU  = 2,  K_ST   = 3,  K_RMW  = 4,
		K_BIT  = 5,  K_TST  = 6,  K_BR   = 7,  K_BB   = 8,  K_SEB  = 9,
		K_LDM  = 10, K_JMP  = 11, K_JSR  = 12, K_RTS  = 13, K_RTI  = 14,
		K_BRK  = 15, K_PUSH = 16, K_PULL = 17, K_IMPL = 18, K_WAIT = 19;

	// register selects for loads, stores and compares
	localparam [1:0] R_A = 0, R_X = 1, R_Y = 2;

	reg  [7:0] op;
	reg  [4:0] mode, kind;
	reg  [1:0] reg_sel;
	reg  [2:0] alu_op;     // ORA AND EOR ADC (unused) LDA CMP SBC by aaa
	reg  [2:0] rmw_op;     // ASL ROL LSR ROR INC DEC COM RRF
	reg        to_acc;     // RMW / SEB / CLB on A

	localparam [2:0]
		RMW_ASL = 0, RMW_ROL = 1, RMW_LSR = 2, RMW_ROR = 3,
		RMW_INC = 4, RMW_DEC = 5, RMW_COM = 6, RMW_RRF = 7;

	always @(*) begin
		mode    = M_IMP;
		kind    = K_NOP;
		reg_sel = R_A;
		alu_op  = op[7:5];
		rmw_op  = RMW_ASL;
		to_acc  = 1'b0;

		casez (op)
		// 740 bit operations: the bit number is op[7:5]
		8'b???_00011: begin mode = M_BAR; kind = K_BB;  to_acc = 1; end // BBS A
		8'b???_10011: begin mode = M_BAR; kind = K_BB;  to_acc = 1; end // BBC A
		8'b???_00111: begin mode = M_BZR; kind = K_BB;  end              // BBS zp
		8'b???_10111: begin mode = M_BZR; kind = K_BB;  end              // BBC zp
		8'b???_01011: begin mode = M_IMP; kind = K_SEB; to_acc = 1; end // SEB A
		8'b???_11011: begin mode = M_IMP; kind = K_SEB; to_acc = 1; end // CLB A
		8'b???_01111: begin mode = M_ZPG; kind = K_SEB; end              // SEB zp
		8'b???_11111: begin mode = M_ZPG; kind = K_SEB; end              // CLB zp

		// column 0
		8'h00: begin mode = M_IMP; kind = K_BRK;  end
		8'h20: begin mode = M_ADR; kind = K_JSR;  end
		8'h40: begin mode = M_IMP; kind = K_RTI;  end
		8'h60: begin mode = M_IMP; kind = K_RTS;  end
		8'h80: begin mode = M_REL; kind = K_BR;   end                   // BRA
		8'hA0: begin mode = M_IMM; kind = K_LD;   reg_sel = R_Y; end
		8'hC0: begin mode = M_IMM; kind = K_ALU;  reg_sel = R_Y; alu_op = 3'd6; end // CPY
		8'hE0: begin mode = M_IMM; kind = K_ALU;  reg_sel = R_X; alu_op = 3'd6; end // CPX
		8'b???_10000: begin mode = M_REL; kind = K_BR; end              // Bcc

		// column 2: 740 specials
		8'h02: begin mode = M_ZPI; kind = K_JSR;  end                   // JSR (zp)
		8'h12: begin mode = M_IMP; kind = K_IMPL; end                   // CLT
		8'h22: begin mode = M_SPG; kind = K_JSR;  end                   // JSR \zp
		8'h32: begin mode = M_IMP; kind = K_IMPL; end                   // SET
		8'h42: begin mode = M_IMP; kind = K_WAIT; end                   // STP
		8'h82: begin mode = M_ZPG; kind = K_RMW;  rmw_op = RMW_RRF; end
		8'hA2: begin mode = M_IMM; kind = K_LD;   reg_sel = R_X; end
		8'hB2: begin mode = M_ZPI; kind = K_JMP;  end                   // JMP (zp)
		8'hC2: begin mode = M_IMP; kind = K_WAIT; end                   // WIT
		8'hE2: begin mode = M_IMM; kind = K_NOP;  end
		8'h62: begin mode = M_IMP; kind = K_NOP;  end                   // KIL: treat as NOP
		8'b???_10010: begin mode = M_IMP; kind = K_NOP; end             // KIL: treat as NOP

		// column 4
		8'h04: begin mode = M_ZPG; kind = K_NOP; end
		8'h24: begin mode = M_ZPG; kind = K_BIT; end
		8'h44: begin mode = M_ZPG; kind = K_RMW; rmw_op = RMW_COM; end
		8'h64: begin mode = M_ZPG; kind = K_TST; end
		8'h84: begin mode = M_ZPG; kind = K_ST;  reg_sel = R_Y; end
		8'h94: begin mode = M_ZPX; kind = K_ST;  reg_sel = R_Y; end
		8'hA4: begin mode = M_ZPG; kind = K_LD;  reg_sel = R_Y; end
		8'hB4: begin mode = M_ZPX; kind = K_LD;  reg_sel = R_Y; end
		8'hC4: begin mode = M_ZPG; kind = K_ALU; reg_sel = R_Y; alu_op = 3'd6; end
		8'hE4: begin mode = M_ZPG; kind = K_ALU; reg_sel = R_X; alu_op = 3'd6; end
		8'b???_10100: begin mode = M_ZPX; kind = K_NOP; end

		// column 8
		8'h08: begin mode = M_IMP; kind = K_PUSH; end                   // PHP
		8'h28: begin mode = M_IMP; kind = K_PULL; end                   // PLP
		8'h48: begin mode = M_IMP; kind = K_PUSH; end                   // PHA
		8'h68: begin mode = M_IMP; kind = K_PULL; end                   // PLA
		8'b???_?1000: begin mode = M_IMP; kind = K_IMPL; end            // flags, DEY, TYA, TAY, CLV, INY, INX

		// column A
		8'h0A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_ASL; end
		8'h1A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_DEC; end
		8'h2A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_ROL; end
		8'h3A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_INC; end
		8'h4A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_LSR; end
		8'h6A: begin mode = M_IMP; kind = K_RMW; to_acc = 1; rmw_op = RMW_ROR; end
		8'h8A, 8'h9A, 8'hAA, 8'hBA, 8'hCA, 8'hE8:
			begin mode = M_IMP; kind = K_IMPL; end                      // TXA TXS TAX TSX DEX (E8 above)
		8'b???_?1010: begin mode = M_IMP; kind = K_NOP; end

		// column C
		8'h0C: begin mode = M_ABA; kind = K_NOP; end
		8'h2C: begin mode = M_ABA; kind = K_BIT; end
		8'h3C: begin mode = M_IMZ; kind = K_LDM; end
		8'h4C: begin mode = M_ADR; kind = K_JMP; end
		8'h6C: begin mode = M_IND; kind = K_JMP; end
		8'h8C: begin mode = M_ABA; kind = K_ST;  reg_sel = R_Y; end
		8'h9C: begin mode = M_ABX; kind = K_NOP; end                    // SHY: unimplemented
		8'hAC: begin mode = M_ABA; kind = K_LD;  reg_sel = R_Y; end
		8'hBC: begin mode = M_ABX; kind = K_LD;  reg_sel = R_Y; end
		8'hCC: begin mode = M_ABA; kind = K_ALU; reg_sel = R_Y; alu_op = 3'd6; end
		8'hEC: begin mode = M_ABA; kind = K_ALU; reg_sel = R_X; alu_op = 3'd6; end
		8'b???_11100: begin mode = M_ABX; kind = K_NOP; end

		// group 1 (cc = 01): ORA AND EOR ADC STA LDA CMP SBC
		8'b???_???01: begin
			case (op[4:2])
				3'd0: mode = M_IDX;
				3'd1: mode = M_ZPG;
				3'd2: mode = M_IMM;
				3'd3: mode = M_ABA;
				3'd4: mode = M_IDY;
				3'd5: mode = M_ZPX;
				3'd6: mode = M_ABY;
				3'd7: mode = M_ABX;
			endcase
			case (op[7:5])
				3'd4: kind = (op[4:2] == 3'd2) ? K_NOP : K_ST;          // $89: NOP #
				3'd5: kind = K_LD;
				default: kind = K_ALU;
			endcase
		end

		// group 2 (cc = 10): ASL ROL LSR ROR STX LDX DEC INC
		8'b???_???10: begin
			case (op[4:2])
				3'd1: mode = M_ZPG;
				3'd3: mode = M_ABA;
				3'd5: mode = (op[7:6] == 2'b10) ? M_ZPY : M_ZPX;
				3'd7: mode = (op[7:5] == 3'd5) ? M_ABY : M_ABX;
				default: mode = M_IMP;
			endcase
			reg_sel = R_X;
			case (op[7:5])
				3'd0: begin kind = K_RMW; rmw_op = RMW_ASL; end
				3'd1: begin kind = K_RMW; rmw_op = RMW_ROL; end
				3'd2: begin kind = K_RMW; rmw_op = RMW_LSR; end
				3'd3: begin kind = K_RMW; rmw_op = RMW_ROR; end
				3'd4: kind = (op[4:2] == 3'd7) ? K_NOP : K_ST;          // $9E: SHX
				3'd5: kind = K_LD;
				3'd6: begin kind = K_RMW; rmw_op = RMW_DEC; end
				3'd7: begin kind = K_RMW; rmw_op = RMW_INC; end
			endcase
		end

		default: ;
		endcase
	end

	// instruction length in bytes
	reg [1:0] len;
	always @(*) begin
		case (mode)
			M_IMP:                                  len = 2'd1;
			M_ABA, M_ABX, M_ABY, M_ADR, M_IND,
			M_BZR, M_IMZ:                           len = 2'd3;
			default:                                len = 2'd2;
		endcase
	end

	// -------------------------------------------------------------------
	// ALU

	function automatic [7:0] nz(input [7:0] p, input [7:0] v);
		nz = {v[7], p[6:2], v == 8'd0, p[0]};
	endfunction

	// ADC / SBC, binary and NMOS decimal (MAME do_adc_d / do_sbc_d)
	function automatic [15:0] adc(input [7:0] a, input [7:0] m, input [7:0] p);
		reg [8:0] sum;
		reg [4:0] al;
		reg [4:0] ah;
		reg [7:0] f;
		reg [7:0] r;
		begin
			sum = a + m + p[FC];
			f   = p;
			if (!p[FD]) begin
				r     = sum[7:0];
				f[FC] = sum[8];
				f[FV] = ~(a[7] ^ m[7]) & (a[7] ^ r[7]);
				f[FZ] = r == 8'd0;
				f[FN] = r[7];
			end else begin
				al = a[3:0] + m[3:0] + p[FC];
				if (al > 5'd9) al = al + 5'd6;
				ah = a[7:4] + m[7:4] + (al > 5'd15);
				f[FZ] = sum[7:0] == 8'd0;
				f[FN] = (sum[7:0] != 8'd0) && ah[3];
				f[FV] = ~(a[7] ^ m[7]) & (a[7] ^ ah[3]);
				if (ah > 5'd9) ah = ah + 5'd6;
				f[FC] = ah > 5'd15;
				r = {ah[3:0], al[3:0]};
			end
			adc = {f, r};
		end
	endfunction

	function automatic [15:0] sbc(input [7:0] a, input [7:0] m, input [7:0] p);
		reg [8:0] diff;
		reg [7:0] al;
		reg [7:0] ah;
		reg [7:0] f;
		reg [7:0] r;
		begin
			diff = {1'b0, a} - {1'b0, m} - {8'd0, ~p[FC]};
			f    = p;
			f[FC] = ~diff[8];
			f[FV] = (a[7] ^ m[7]) & (a[7] ^ diff[7]);
			f[FZ] = diff[7:0] == 8'd0;
			f[FN] = diff[7];
			if (!p[FD]) begin
				r = diff[7:0];
			end else begin
				al = {4'd0, a[3:0]} - {4'd0, m[3:0]} - {7'd0, ~p[FC]};
				ah = {4'd0, a[7:4]} - {4'd0, m[7:4]} - {7'd0, al[7]};
				if (al[7]) al = al - 8'd6;
				if (ah[7]) ah = ah - 8'd6;
				r = {ah[3:0], al[3:0]};
			end
			sbc = {f, r};
		end
	endfunction

	// group-1 operation on accumulator value acc with operand m: {P, result}
	function automatic [15:0] alu(input [2:0] o, input [7:0] acc, input [7:0] m,
	                              input [7:0] p);
		reg [8:0] c;
		begin
			case (o)
				3'd0: alu = {nz(p, acc | m), acc | m};
				3'd1: alu = {nz(p, acc & m), acc & m};
				3'd2: alu = {nz(p, acc ^ m), acc ^ m};
				3'd3: alu = adc(acc, m, p);
				3'd5: alu = {nz(p, m), m};
				3'd6: begin
					c   = {1'b0, acc} - {1'b0, m};
					alu = {nz({p[7:1], ~c[8]}, c[7:0]), acc};
				end
				3'd7: alu = sbc(acc, m, p);
				default: alu = {p, acc};
			endcase
		end
	endfunction

	// read-modify-write: {P, result}
	function automatic [15:0] rmw(input [2:0] o, input [7:0] v, input [7:0] p);
		reg [7:0] r;
		reg [7:0] f;
		begin
			f = p;
			case (o)
				RMW_ASL: begin r = {v[6:0], 1'b0};  f[FC] = v[7]; end
				RMW_ROL: begin r = {v[6:0], p[FC]}; f[FC] = v[7]; end
				RMW_LSR: begin r = {1'b0, v[7:1]};  f[FC] = v[0]; end
				RMW_ROR: begin r = {p[FC], v[7:1]}; f[FC] = v[0]; end
				RMW_INC: r = v + 8'd1;
				RMW_DEC: r = v - 8'd1;
				RMW_COM: r = ~v;
				RMW_RRF: r = {v[3:0], v[7:4]};
			endcase
			// RRF leaves the flags alone
			rmw = (o == RMW_RRF) ? {p, r} : {nz(f, r), r};
		end
	endfunction

	// branch condition for opcodes xxy10000 (BPL BMI BVC BVS BCC BCS BNE BEQ)
	// and BRA ($80)
	function automatic cond(input [7:0] o, input [7:0] p);
		reg f;
		begin
			case (o[7:6])
				2'd0: f = p[FN];
				2'd1: f = p[FV];
				2'd2: f = p[FC];
				2'd3: f = p[FZ];
			endcase
			cond = (o == 8'h80) ? 1'b1 : (f == o[5]);
		end
	endfunction

	// -------------------------------------------------------------------
	// sequencer

	localparam [4:0]
		S_RESET  = 0,  S_RESET2 = 1,  S_FETCH  = 2,  S_OP     = 3,
		S_ARG1   = 4,  S_ARG2   = 5,  S_EA     = 6,  S_PTRLO  = 7,
		S_PTRHI  = 8,  S_EXEC   = 9,  S_MEM    = 10, S_TACC   = 11,
		S_WB     = 12, S_PUSH1  = 13, S_PUSH2  = 14, S_PUSH3  = 15,
		S_PULL1  = 16, S_PULL2  = 17, S_PULL3  = 18, S_VEC1   = 19,
		S_VEC2   = 20, S_WAIT   = 21, S_SLEEP  = 22, S_VEC0   = 23;

	reg  [4:0]  state;
	reg  [7:0]  arg1, arg2, mval, tval;
	reg  [15:0] ea, vec;
	reg  [3:0]  cyc;          // CPU cycles since it started
	reg         is_irq;       // the current BRK sequence is an interrupt
	reg         taken;
	reg         tmode;        // T was set when the opcode was fetched
	reg         in_reset;     // the reset sequence is the current "instruction"
	reg         stall;        // a read is in flight: hold the sequencer

	assign waiting = state == S_SLEEP;

	wire [7:0] cyc_tab = m740_cycles({tmode, op});

	// the zero-page byte at X stands in for A when T is set
	wire uses_t = tmode && kind == K_ALU && reg_sel == R_A &&
	              (op[1:0] == 2'b01);

	wire [7:0] bit_mask = 8'd1 << op[7:5];

	wire        is_jsr = kind == K_JSR && !is_irq;
	wire [15:0] pc_m1  = PC - 16'd1;

	// cycles for the current instruction: interrupts and reset take 7 and
	// 6; branches and BBC/BBS have a taken count (NOP abs,X's page-cross
	// count is never used)
	wire [3:0] need_now = is_irq ? 4'd7 :
	                      in_reset ? 4'd6 :
	                      taken ? cyc_tab[7:4] : cyc_tab[3:0];

	task automatic bus_read(input [15:0] a);
		begin addr <= a; re <= 1'b1; stall <= 1'b1; end
	endtask

	task automatic bus_write(input [15:0] a, input [7:0] d);
		begin addr <= a; dout <= d; we <= 1'b1; end
	endtask

	always @(posedge clk) begin
		re <= 1'b0;
		we <= 1'b0;

		if (ce && cyc != 4'hF)
			cyc <= cyc + 4'd1;

		if (reset) begin
			state  <= S_RESET;
			P      <= 8'h14;   // I and B set, T clear
			S      <= 8'hFC;   // MAME: $FF less the three reset pushes
			A      <= 8'd0;
			X      <= 8'd0;
			Y      <= 8'd0;
			cyc      <= 4'd0;
			is_irq   <= 1'b0;
			in_reset <= 1'b1;
			taken    <= 1'b0;
			tmode    <= 1'b0;
			op       <= 8'hEA;
			stall    <= 1'b0;
		end else if (stall) begin
			stall <= 1'b0;
		end else case (state)

		// reset vector at $FFFE
		S_RESET: begin
			bus_read(16'hFFFE);
			state <= S_RESET2;
		end
		S_RESET2: begin
			PC[7:0] <= din;
			bus_read(16'hFFFF);
			state <= S_VEC2;
		end

		S_FETCH: begin
			cyc      <= 4'd0;
			tmode    <= P[FT];
			taken    <= 1'b0;
			in_reset <= 1'b0;
			if (irq && !P[FI]) begin
				// interrupt: the BRK sequence without the PC bump
				is_irq <= 1'b1;
				op     <= 8'h00;
				vec    <= irq_vector;
				state  <= S_PUSH1;
			end else begin
				is_irq <= 1'b0;
				bus_read(PC);
				PC    <= PC + 16'd1;
				state <= S_OP;
			end
		end

		S_OP: begin
			op    <= din;
			state <= S_ARG1;
		end

		// operand bytes (len is valid now that op is latched)
		S_ARG1: begin
			if (len == 2'd1) begin
				state <= S_EA;
			end else begin
				bus_read(PC);
				PC    <= PC + 16'd1;
				state <= S_ARG2;
			end
		end
		S_ARG2: begin
			arg1 <= din;
			if (len == 2'd3) begin
				bus_read(PC);
				PC <= PC + 16'd1;
			end
			state <= S_EA;
		end

		// effective address; arg2 arrives here for three-byte forms
		S_EA: begin
			if (len == 2'd3)
				arg2 <= din;
			case (mode)
				M_ZPG:  begin ea <= {8'h00, arg1};      state <= S_EXEC; end
				M_ZPX:  begin ea <= {8'h00, arg1 + X};  state <= S_EXEC; end
				M_ZPY:  begin ea <= {8'h00, arg1 + Y};  state <= S_EXEC; end
				M_ABA, M_ADR:
					begin ea <= {din, arg1};            state <= S_EXEC; end
				M_ABX:  begin ea <= {din, arg1} + X;    state <= S_EXEC; end
				M_ABY:  begin ea <= {din, arg1} + Y;    state <= S_EXEC; end
				M_IDX:  begin bus_read({8'h00, arg1 + X});  state <= S_PTRLO; end
				M_IDY, M_ZPI:
					begin bus_read({8'h00, arg1});      state <= S_PTRLO; end
				M_IND:  begin bus_read({din, arg1});    state <= S_PTRLO; end
				M_SPG:  begin ea <= {8'hFF, arg1};      state <= S_EXEC; end
				M_BZR:  begin ea <= {8'h00, arg1};      state <= S_EXEC; end
				M_IMZ:  begin ea <= {8'h00, din};       state <= S_EXEC; end
				default: state <= S_EXEC;
			endcase
		end

		// pointer low byte arrived; fetch the high byte (page-zero or
		// in-page wrap, as the NMOS JMP (abs) bug)
		S_PTRLO: begin
			ea[7:0] <= din;
			case (mode)
				M_IDX:  bus_read({8'h00, arg1 + X + 8'd1});
				M_IND:  bus_read({arg2, arg1 + 8'd1});
				default: bus_read({8'h00, arg1 + 8'd1});
			endcase
			state <= S_PTRHI;
		end
		S_PTRHI: begin
			if (mode == M_IDY)
				ea <= {din, ea[7:0]} + Y;
			else
				ea <= {din, ea[7:0]};
			state <= S_EXEC;
		end

		// first data access, or the whole job for register-only forms
		S_EXEC: begin
			state <= S_WAIT;
			case (kind)
				K_NOP: ;

				K_LD, K_ALU, K_BIT, K_TST, K_RMW, K_SEB: begin
					if (mode == M_IMM) begin
						mval  <= arg1;
						state <= S_MEM;
					end else if (to_acc) begin
						mval  <= A;
						state <= S_MEM;
					end else begin
						bus_read(ea);
						state <= S_MEM;
					end
				end

				K_ST:
					bus_write(ea, reg_sel == R_X ? X : reg_sel == R_Y ? Y : A);

				K_LDM:
					bus_write(ea, arg1);

				K_BR: begin
					taken <= cond(op, P);
					if (cond(op, P))
						PC <= PC + {{8{arg1[7]}}, arg1};
				end

				K_BB: begin
					if (to_acc) begin
						taken <= (A[op[7:5]] == ~op[4]);
						if (A[op[7:5]] == ~op[4])
							PC <= PC + {{8{arg1[7]}}, arg1};
					end else begin
						bus_read(ea);
						state <= S_MEM;
					end
				end

				K_JMP:
					PC <= ea;

				K_JSR: begin
					// push the address of the instruction's last byte
					vec   <= ea;
					state <= S_PUSH1;
				end

				K_BRK: begin
					// BRK skips its padding byte
					PC    <= PC + 16'd1;
					vec   <= irq_vector;
					state <= S_PUSH1;
				end

				K_RTS, K_RTI, K_PULL: begin
					bus_read({8'h00, S + 8'd1});
					S     <= S + 8'd1;
					state <= S_PULL1;
				end

				K_PUSH: begin
					bus_write({8'h00, S}, op == 8'h08 ? (P | 8'h10) : A);
					S <= S - 8'd1;
				end

				K_IMPL: case (op)
					8'h18: P[FC] <= 1'b0;
					8'h38: P[FC] <= 1'b1;
					8'h58: P[FI] <= 1'b0;
					8'h78: P[FI] <= 1'b1;
					8'hB8: P[FV] <= 1'b0;
					8'hD8: P[FD] <= 1'b0;
					8'hF8: P[FD] <= 1'b1;
					8'h12: P[FT] <= 1'b0;
					8'h32: P[FT] <= 1'b1;
					8'h88: begin Y <= Y - 8'd1; P <= nz(P, Y - 8'd1); end
					8'hC8: begin Y <= Y + 8'd1; P <= nz(P, Y + 8'd1); end
					8'hCA: begin X <= X - 8'd1; P <= nz(P, X - 8'd1); end
					8'hE8: begin X <= X + 8'd1; P <= nz(P, X + 8'd1); end
					8'h8A: begin A <= X; P <= nz(P, X); end
					8'h98: begin A <= Y; P <= nz(P, Y); end
					8'hA8: begin Y <= A; P <= nz(P, A); end
					8'hAA: begin X <= A; P <= nz(P, A); end
					8'hBA: begin X <= S; P <= nz(P, S); end
					8'h9A: S <= X;
					default: ;
				endcase

				K_WAIT:
					state <= S_SLEEP;

				default: ;
			endcase
		end

		// operand in hand (din for a bus read, else mval); act on it
		S_MEM: begin : mem
			reg [7:0]  m;
			reg [15:0] r;
			m = (mode == M_IMM || to_acc) ? mval : din;
			state <= S_WAIT;
			case (kind)
				K_LD: begin
					if (uses_t || (tmode && op[1:0] == 2'b01)) begin
						// LDT: load the zero-page byte at X
						bus_write({8'h00, X}, m);
						P <= nz(P, m);
					end else begin
						case (reg_sel)
							R_X: X <= m;
							R_Y: Y <= m;
							default: A <= m;
						endcase
						P <= nz(P, m);
					end
				end

				K_ALU: begin
					if (uses_t) begin
						// fetch the zero-page byte at X, then combine
						tval  <= m;
						bus_read({8'h00, X});
						state <= S_TACC;
					end else begin
						r = alu(alu_op,
						        reg_sel == R_X ? X : reg_sel == R_Y ? Y : A,
						        m, P);
						P <= r[15:8];
						if (alu_op != 3'd6)
							A <= r[7:0];
					end
				end

				K_BIT: P <= {m[7], m[6], P[5:2], (A & m) == 8'd0, P[0]};

				K_TST: P <= nz(P, m);

				K_RMW: begin
					r = rmw(rmw_op, m, P);
					P <= r[15:8];
					if (to_acc)
						A <= r[7:0];
					else
						bus_write(ea, r[7:0]);
				end

				K_SEB: begin
					// op[4] = 1: CLB, else SEB
					r[7:0] = op[4] ? (m & ~bit_mask) : (m | bit_mask);
					if (to_acc)
						A <= r[7:0];
					else
						bus_write(ea, r[7:0]);
				end

				K_BB: begin
					// op[4] = 1: BBC, else BBS
					taken <= (m[op[7:5]] == ~op[4]);
					if (m[op[7:5]] == ~op[4])
						PC <= PC + {{8{arg2[7]}}, arg2};
				end

				default: ;
			endcase
		end

		// T-mode accumulator byte in din; tval holds the operand
		S_TACC: begin : tacc
			reg [15:0] r;
			r = alu(alu_op, din, tval, P);
			P <= r[15:8];
			if (alu_op != 3'd6)
				bus_write({8'h00, X}, r[7:0]);
			state <= S_WAIT;
		end

		// pushes for JSR, BRK and interrupts: PC high, PC low, then P for
		// BRK/IRQ. JSR pushes the address of its last byte (PC - 1).
		S_PUSH1: begin
			bus_write({8'h00, S}, is_jsr ? pc_m1[15:8] : PC[15:8]);
			S     <= S - 8'd1;
			state <= S_PUSH2;
		end
		S_PUSH2: begin
			bus_write({8'h00, S}, is_jsr ? pc_m1[7:0] : PC[7:0]);
			S <= S - 8'd1;
			if (is_jsr) begin
				PC    <= vec;
				state <= S_WAIT;
			end else begin
				state <= S_PUSH3;
			end
		end
		S_PUSH3: begin
			bus_write({8'h00, S}, is_irq ? (P & ~8'h10) : (P | 8'h10));
			S     <= S - 8'd1;
			P[FI] <= 1'b1;
			state <= S_VEC0;
		end
		S_VEC0: begin
			bus_read(vec);
			state <= S_VEC1;
		end
		S_VEC1: begin
			PC[7:0] <= din;
			bus_read(vec + 16'd1);
			state <= S_VEC2;
		end
		S_VEC2: begin
			PC[15:8] <= din;
			state    <= S_WAIT;
		end

		// pulls for PLA, PLP, RTS and RTI; the first byte is in din
		S_PULL1: begin
			case (kind)
				K_PULL: begin
					if (op == 8'h28)
						P <= din | 8'h10;
					else begin
						A <= din;
						P <= nz(P, din);
					end
					state <= S_WAIT;
				end
				K_RTS: begin
					PC[7:0] <= din;
					bus_read({8'h00, S + 8'd1});
					S     <= S + 8'd1;
					state <= S_PULL2;
				end
				default: begin // RTI
					P <= din | 8'h10;
					bus_read({8'h00, S + 8'd1});
					S     <= S + 8'd1;
					state <= S_PULL2;
				end
			endcase
		end
		S_PULL2: begin
			if (kind == K_RTS) begin
				PC    <= {din, PC[7:0]} + 16'd1;
				state <= S_WAIT;
			end else begin
				PC[7:0] <= din;
				bus_read({8'h00, S + 8'd1});
				S     <= S + 8'd1;
				state <= S_PULL3;
			end
		end
		S_PULL3: begin
			PC[15:8] <= din;
			state    <= S_WAIT;
		end

		// WIT / STP: sleep until an interrupt request appears
		S_SLEEP:
			if (irq)
				state <= S_WAIT;

		// hold until the instruction has used its CPU cycles
		S_WAIT:
			if (ce && cyc + 4'd1 >= need_now)
				state <= S_FETCH;

		default: state <= S_FETCH;
		endcase
	end

endmodule
