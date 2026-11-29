// Mix signed stereo ASC and CD-DA samples with saturation.
module cd_mix (
	input      signed [15:0] mac_l_in,
	input      signed [15:0] mac_r_in,
	input      signed [15:0] cd_l_in,
	input      signed [15:0] cd_r_in,
	input              [1:0] cd_vol,    // 0 full, 1 three-quarter, 2 half, 3 off
	output     signed [15:0] out_l,
	output     signed [15:0] out_r
);
	// ---- CD volume ------------------------------------------------------
	// Independent of the Mac's own volume control, because on real hardware the
	// Mac's setting had no effect on the drive -- the drive had its own knob.
	// Multiplier-free steps. Index 0 MUST be Full: `status` defaults to zero
	// and unity is the wanted default.
	function signed [15:0] volscale(input signed [15:0] v, input [1:0] sel);
		case (sel)
			2'd0: volscale = v;
			2'd1: volscale = v - (v >>> 2);   // three quarters
			2'd2: volscale = v >>> 1;         // half
			default: volscale = 16'sd0;       // off
		endcase
	endfunction

	wire signed [15:0] cdl = volscale(cd_l_in, cd_vol);
	wire signed [15:0] cdr = volscale(cd_r_in, cd_vol);

	wire signed [17:0] mix_l = {{2{mac_l_in[15]}}, mac_l_in} + {{2{cdl[15]}}, cdl};
	wire signed [17:0] mix_r = {{2{mac_r_in[15]}}, mac_r_in} + {{2{cdr[15]}}, cdr};

	// NOTE `16'sh8000`, not `-16'sd32768`. A signed 16-bit literal tops out at
	// +32767, so 16'sd32768 overflows and the unary minus then negates an
	// already-wrapped value -- Quartus flags it (warning 10259). 16'sh8000 IS
	// -32768 in two's complement, with nothing to overflow. The 18-bit
	// comparison operand is fine as written: 18'sd32768 has room.
	function signed [15:0] sat(input signed [17:0] v);
		sat = (v >  18'sd32767) ? 16'sh7fff :
		      (v < -18'sd32768) ? 16'sh8000 : v[15:0];
	endfunction

	assign out_l = sat(mix_l);
	assign out_r = sat(mix_r);
endmodule
