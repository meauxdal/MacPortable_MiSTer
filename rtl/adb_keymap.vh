// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

//
// adb_keymap.vh -- PS/2 scan code set 2 (MiSTer ps2_key[8:0], bit 8 = E0
// prefix) to ADB key code, as the SE core's adb.sv mapped it. 7F = no key.
// Included inside a module.
//

function [6:0] ps2_to_adb(input [8:0] code);
	case (code)
	9'h001: ps2_to_adb = 7'h65;	//F9
	9'h003: ps2_to_adb = 7'h60;	//F5
	9'h004: ps2_to_adb = 7'h63;	//F3
	9'h005: ps2_to_adb = 7'h7A;	//F1
	9'h006: ps2_to_adb = 7'h78;	//F2
	9'h009: ps2_to_adb = 7'h6D;	//F10
	9'h00a: ps2_to_adb = 7'h64;	//F8
	9'h00b: ps2_to_adb = 7'h61;	//F6
	9'h00c: ps2_to_adb = 7'h76;	//F4
	9'h00d: ps2_to_adb = 7'h30;	//TAB
	9'h00e: ps2_to_adb = 7'h32;	//~ (`)
	9'h011: ps2_to_adb = 7'h37;	//LEFT ALT (command)
	9'h012: ps2_to_adb = 7'h38;	//LEFT SHIFT
	9'h014: ps2_to_adb = 7'h36;	//CTRL
	9'h015: ps2_to_adb = 7'h0C;	//q
	9'h016: ps2_to_adb = 7'h12;	//1
	9'h01a: ps2_to_adb = 7'h06;	//z
	9'h01b: ps2_to_adb = 7'h01;	//s
	9'h01c: ps2_to_adb = 7'h00;	//a
	9'h01d: ps2_to_adb = 7'h0D;	//w
	9'h01e: ps2_to_adb = 7'h13;	//2
	9'h021: ps2_to_adb = 7'h08;	//c
	9'h022: ps2_to_adb = 7'h07;	//x
	9'h023: ps2_to_adb = 7'h02;	//d
	9'h024: ps2_to_adb = 7'h0E;	//e
	9'h025: ps2_to_adb = 7'h15;	//4
	9'h026: ps2_to_adb = 7'h14;	//3
	9'h029: ps2_to_adb = 7'h31;	//SPACE
	9'h02a: ps2_to_adb = 7'h09;	//v
	9'h02b: ps2_to_adb = 7'h03;	//f
	9'h02c: ps2_to_adb = 7'h11;	//t
	9'h02d: ps2_to_adb = 7'h0F;	//r
	9'h02e: ps2_to_adb = 7'h17;	//5
	9'h031: ps2_to_adb = 7'h2D;	//n
	9'h032: ps2_to_adb = 7'h0B;	//b
	9'h033: ps2_to_adb = 7'h04;	//h
	9'h034: ps2_to_adb = 7'h05;	//g
	9'h035: ps2_to_adb = 7'h10;	//y
	9'h036: ps2_to_adb = 7'h16;	//6
	9'h03a: ps2_to_adb = 7'h2E;	//m
	9'h03b: ps2_to_adb = 7'h26;	//j
	9'h03c: ps2_to_adb = 7'h20;	//u
	9'h03d: ps2_to_adb = 7'h1A;	//7
	9'h03e: ps2_to_adb = 7'h1C;	//8
	9'h041: ps2_to_adb = 7'h2B;	//<,
	9'h042: ps2_to_adb = 7'h28;	//k
	9'h043: ps2_to_adb = 7'h22;	//i
	9'h044: ps2_to_adb = 7'h1F;	//o
	9'h045: ps2_to_adb = 7'h1D;	//0
	9'h046: ps2_to_adb = 7'h19;	//9
	9'h049: ps2_to_adb = 7'h2F;	//>.
	9'h04a: ps2_to_adb = 7'h2C;	//FORWARD SLASH
	9'h04b: ps2_to_adb = 7'h25;	//l
	9'h04c: ps2_to_adb = 7'h29;	//;
	9'h04d: ps2_to_adb = 7'h23;	//p
	9'h04e: ps2_to_adb = 7'h1B;	//-
	9'h052: ps2_to_adb = 7'h27;	//'"
	9'h054: ps2_to_adb = 7'h21;	//[
	9'h055: ps2_to_adb = 7'h18;	// = 
	9'h058: ps2_to_adb = 7'h39;	//CAPSLOCK
	9'h059: ps2_to_adb = 7'h7B;	//RIGHT SHIFT
	9'h05a: ps2_to_adb = 7'h24;	//ENTER
	9'h05b: ps2_to_adb = 7'h1E;	//]
	9'h05d: ps2_to_adb = 7'h2A;	//BACKSLASH
	9'h066: ps2_to_adb = 7'h33;	//BACKSPACE
	9'h069: ps2_to_adb = 7'h53;	//KP 1
	9'h06b: ps2_to_adb = 7'h56;	//KP 4
	9'h06c: ps2_to_adb = 7'h59;	//KP 7
	9'h070: ps2_to_adb = 7'h52;	//KP 0
	9'h071: ps2_to_adb = 7'h41;	//KP .
	9'h072: ps2_to_adb = 7'h54;	//KP 2
	9'h073: ps2_to_adb = 7'h57;	//KP 5
	9'h074: ps2_to_adb = 7'h58;	//KP 6
	9'h075: ps2_to_adb = 7'h5B;	//KP 8
	9'h076: ps2_to_adb = 7'h35;	//ESCAPE
	9'h077: ps2_to_adb = 7'h47;	//NUMLOCK (Mac keypad clear?)
	9'h078: ps2_to_adb = 7'h67;	//F11 <OSD>
	9'h079: ps2_to_adb = 7'h45;	//KP +
	9'h07a: ps2_to_adb = 7'h55;	//KP 3
	9'h07b: ps2_to_adb = 7'h4E;	//KP -
	9'h07c: ps2_to_adb = 7'h43;	//KP *
	9'h07d: ps2_to_adb = 7'h5C;	//KP 9
	9'h083: ps2_to_adb = 7'h62;	//F7
	9'h111: ps2_to_adb = 7'h37;	//RIGHT ALT (command)
	9'h11f: ps2_to_adb = 7'h3A;	//WINDOWS OR APPLICATION KEY (option)
	9'h14a: ps2_to_adb = 7'h4B;	//KP /
	9'h15a: ps2_to_adb = 7'h4C;	//KP ENTER
	9'h169: ps2_to_adb = 7'h77;	//END
	9'h16b: ps2_to_adb = 7'h3B;	//ARROW LEFT
	9'h16c: ps2_to_adb = 7'h73;	//HOME
	9'h170: ps2_to_adb = 7'h72;	//INSERT = HELP
	9'h171: ps2_to_adb = 7'h75;	//DELETE (KP clear?)
	9'h172: ps2_to_adb = 7'h3D;	//ARROW DOWN
	9'h174: ps2_to_adb = 7'h3C;	//ARROW RIGHT
	9'h175: ps2_to_adb = 7'h3E;	//ARROW UP
	9'h17a: ps2_to_adb = 7'h79;	//PGDN <OSD>
	9'h17c: ps2_to_adb = 7'h69;	//PRTSCR (F13)
	9'h17d: ps2_to_adb = 7'h74;	//PGUP <OSD>
	9'h17e: ps2_to_adb = 7'h71;	//ctrl+break (F15)
	default: ps2_to_adb = 7'h7F;
	endcase
endfunction
