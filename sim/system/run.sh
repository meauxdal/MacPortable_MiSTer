#!/bin/sh
# run.sh -- whole-core simulation: the real MacPortable.sv top with the real
# Mac ROM and PMU firmware, under Verilator (run it in WSL or Linux).
#
#   sh sim/system/run.sh [ms] [extra plusargs...]
#   MODEL=1 sh sim/system/run.sh 2000      # backlit / PowerBook 100 ROM
#   PB030_FIRMWARE=/path/to/boot3.rom PB030_MODEL=1 sh sim/system/run.sh 800
#   PB160_DIR=/path/to/MacPowerBook160 sh sim/system/run.sh 320
#   STATUS=0 PB160_DIR=/path/to/MacPowerBook160 sh sim/system/run.sh 420 +keyboot
#   LINT_ONLY=1 TV525=1 sh sim/system/run.sh
#
# Needs verilator (5.x). Builds in $WORK (default
# ~/macportable_syssim, outside the repo). For 030 targets pc.log samples
# CPU activity and LCD blanking, and io.log records board bus errors.
# Add +trace030 for PMU handshake and blanking changes and acknowledged
# I/O cycles (raw 32-bit bus data, target IDs in rtl/pb030_bus.vh).
# The fetch address is the last observed program fetch, not an instruction PC.
# The legacy 68000 also produces screen.pbm. Use absolute firmware paths.
set -e
REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${WORK:-$HOME/macportable_syssim}
MS=${1:-1500}
[ $# -gt 0 ] && shift
MODEL=${MODEL:-0}
mkdir -p "$WORK"
cd "$WORK"

if [ -n "${PB160_DIR:-}" ]; then
	[ "$(wc -c < "$PB160_DIR/boot0.rom")" = 1048576 ] &&
	[ "$(wc -c < "$PB160_DIR/boot2.rom")" = 6144 ] ||
		{ echo 'Expected 1 MiB boot0.rom and 6 KiB boot2.rom' >&2; exit 1; }
	STATUS=${STATUS:-00200000}
	od -An -v -tx1 -w1 "$PB160_DIR/boot0.rom" > boot0.hex
	od -An -v -tx1 -w1 "$PB160_DIR/boot2.rom" > boot2.hex
	set -- +pb030 "$@"
elif [ -n "${PB030_FIRMWARE:-}" ]; then
	PB030_MODEL=${PB030_MODEL:-1}
	case $PB030_MODEL in
		[1-7]) ;;
		*) echo 'PB030_MODEL must be a model index from 1 through 7' >&2; exit 1 ;;
	esac
	bytes=$(wc -c < "$PB030_FIRMWARE")
	case "$bytes:$PB030_MODEL" in
		1054720:[1-4]|2109440:[1-7]) ;;
		*) echo 'PB030_FIRMWARE does not contain the selected model pair' >&2; exit 1 ;;
	esac
	STATUS=${STATUS:-$(printf '%x' "$(( (PB030_MODEL << 39) | 0x200000 ))")}
	od -An -v -tx1 -w1 "$PB030_FIRMWARE" > boot3.hex
	set -- +pb030="$bytes" "$@"
elif [ "$MODEL" = 1 ]; then
	ROM="$REPO/rom/Macintosh Portable (backlit), PowerBook 100 (1991-06-06) [96645F9C].rom"
	STATUS=${STATUS:-00280000}
else
	ROM="$REPO/rom/Macintosh Portable (1989-02) [96CA3846].rom"
	STATUS=${STATUS:-00200000}
fi
if [ -z "${PB030_FIRMWARE:-}${PB160_DIR:-}" ] && [ "${LINT_ONLY:-0}" != 1 ]; then
	od -An -v -tx1 -w1 "$ROM" > boot0.hex
	od -An -v -tx1 -w1 "$REPO"/rom/PMU*.bin > boot2.hex
fi
cp "$REPO/rtl/fx68k/microrom.mem" "$REPO/rtl/fx68k/nanorom.mem" .
cp "$REPO"/rtl/fpu/ucode/ucode.*.hex .

# EXT_DRIVE=0: build a copy of the top with no external floppy drive, as
# MAME's macprtb has, so the two can be compared access for access
TOP="$REPO/MacPortable.sv"
if [ -n "$EXT_DRIVE" ]; then
	sed "s/portable_floppy #(.EXT_DRIVE([01]))/portable_floppy #(.EXT_DRIVE($EXT_DRIVE))/" \
		"$TOP" > MacPortable_sim.sv
	TOP="$WORK/MacPortable_sim.sv"
fi

R="$REPO/rtl"
CPU_DEFINE=-DSIM_LEGACY_68000
CPU_FILES=
if [ -n "${PB030_FIRMWARE:-}${PB160_DIR:-}" ]; then
	CPU_DEFINE="-DTG68K_GHDL -DMAC_POWERBOOK_030"
	if [ -n "${PB160_DIR:-}" ]; then CPU_DEFINE="$CPU_DEFINE -DMAC_POWERBOOK_160"; fi
	ghdl -a --std=08 -fsynopsys "$R/tg68k/TG68K_Pack.vhd" "$R/tg68k/TG68K_ALU.vhd" \
		"$R/tg68k/TG68K_PMMU_030.vhd" "$R/tg68k/TG68KdotC_Kernel.vhd"
	ghdl synth --std=08 -fsynopsys --latches --out=verilog -gSR_Read=2 -gVBR_Stackframe=2 \
		-gextAddr_Mode=2 -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 \
		-gMUL_Hardware=1 -gDATA_WIDTH=32 -gATC_ENTRIES=8 TG68KdotC_Kernel > pb030_kernel.v
	CPU_FILES=pb030_kernel.v
fi
TV_DEFINE=
if [ "${TV525:-0}" = 1 ]; then TV_DEFINE=-DMAC_TV525; fi
MODE=--binary
if [ "${LINT_ONLY:-0}" = 1 ]; then MODE=--lint-only; fi
verilator "$MODE" --timing -j 2 -O3 --x-assign fast --x-initial fast \
	-DSIMULATION $CPU_DEFINE $TV_DEFINE $CPU_FILES \
	--noassert -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	-Wno-PINMISSING -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-COMBDLY \
	-Wno-INITIALDLY -Wno-LATCH -Wno-BLKANDNBLK \
	--timescale-override 1ps/1ps \
	--top-module tb_top -Mdir obj -o Vtb \
	-I"$REPO" -I"$R" -I"$R/pmu" -I"$R/fx68k" \
	-I"$R/fpu" -I"$R/fpu/ucode" \
	"$REPO/sim/system/stubs.sv" "$REPO/sim/system/tb_top.sv" \
	"$REPO/sys/video_freak.sv" "$REPO/sys/math.sv" "$R/se30_via.v" \
	"$R/fx68k/fx68k.sv" "$R/fx68k/fx68kAlu.sv" "$R/fx68k/uaddrPla.sv" \
	"$R/scsi.v" "$R/se30_ncr53c80.v" "$R/se30_scsi.v" "$R/cd_audio.sv" "$R/cd_mix.v" \
	"$R/adb_bus.sv" "$R/se30_scc.v" "$R/se30_scc_chan.v" \
	"$R/uart/txuart.v" "$R/uart/rxuart.v" "$R/portable_pc_trace.sv" \
	"$R/se30_swim.v" "$R/se30_fdhd.v" "$R/se30_flp_loader.v" \
	"$R/se30_flp_encoder.v" "$R/se30_flp_decoder.v" "$R/se30_flp_sdwriter.v" \
	"$R/se30_flp_dkmux.v" "$R/portable_floppy.sv" \
	"$R/addrDecoder.v" "$R/addrController_top.v" \
	"$R/pmu/m740.sv" "$R/pmu/m50753.sv" "$R/pmu/pmu_glue.sv" \
	"$R/pb030_firmware.sv" \
	"$R/tg68k/tg68k.v" "$R/tg68k/se30_cache030.v" "$R/tg68k/se30_pace030.v" \
	"$R/pb030_cpu.sv" "$R/pb030_bus.sv" "$R/pb030_memory.sv" "$R/pb030_board.sv" \
	"$R/pb030_models.sv" "$R/pll_pb030.v" \
	"$R/fpu/se30_fpu.v" "$R/fpu/se30_fpu_apu.v" "$R/fpu/se30_fpu_cond.v" "$R/fpu/se30_fpu_unpack.v" \
	"$R/pb030_misc_glu.sv" "$R/pb030_via.sv" "$R/pmu/pb030_pmu.sv" "$R/se30_pram.v" "$R/se30_rtc.v" \
	"$R/pb030_gsc.sv" "$R/pb160_trace.sv" "$R/pb030_dfac.sv" "$R/easc.sv" "$R/rate_enable.sv" \
	"$R/pb030_vsc_regs.sv" "$R/pb030_vsc_scanout.sv" \
	"$R/tv525_pipeline.sv" "$R/tv525_timing.sv" "$R/tv525_video.sv" \
	"$R/dataController_top.sv" "$R/portableVideo.v" "$R/se30_asc.v" \
	"$TOP"

if [ "$MODE" = --lint-only ]; then exit 0; fi
./obj/Vtb +ms="$MS" +status="$STATUS" "$@"
echo "logs in $WORK: io.log pc.log"
