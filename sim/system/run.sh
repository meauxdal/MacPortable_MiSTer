#!/bin/sh
# run.sh -- whole-core simulation: the real MacPortable.sv top with the real
# Mac ROM and PMU firmware, under Verilator (run it in WSL or Linux).
#
#   sh sim/system/run.sh [ms] [extra plusargs...]
#   MODEL=1 sh sim/system/run.sh 2000      # backlit / PowerBook 100 ROM
#
# Needs verilator (5.x) and ghdl (for rtl/via6522.vhd, converted to Verilog
# here; the FPGA build keeps using the VHDL). Builds in $WORK (default
# ~/macportable_syssim, outside the repo) and leaves io.log, pc.log and
# screen.pbm there; see tb_top.sv for what they hold.
set -e
REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${WORK:-$HOME/macportable_syssim}
MS=${1:-1500}
[ $# -gt 0 ] && shift
MODEL=${MODEL:-0}
mkdir -p "$WORK"
cd "$WORK"

if [ "$MODEL" = 1 ]; then
	ROM="$REPO/rom/Macintosh Portable (backlit), PowerBook 100 (1991-06-06) [96645F9C].rom"
	STATUS=00280000
else
	ROM="$REPO/rom/Macintosh Portable (1989-02) [96CA3846].rom"
	STATUS=00200000
fi
od -An -v -tx1 -w1 "$ROM" > boot0.hex
od -An -v -tx1 -w1 "$REPO"/rom/PMU*.bin > boot2.hex
cp "$REPO/rtl/fx68k/microrom.mem" "$REPO/rtl/fx68k/nanorom.mem" .

if [ ! -f via6522.v ] || [ "$REPO/rtl/via6522.vhd" -nt via6522.v ]; then
	ghdl -a --std=08 -fsynopsys -frelaxed "$REPO/rtl/via6522.vhd"
	ghdl synth --std=08 -fsynopsys -frelaxed --out=verilog via6522 \
		> via6522.v 2>/dev/null
fi

# EXT_DRIVE=0: build a copy of the top with no external floppy drive, as
# MAME's macprtb has, so the two can be compared access for access
TOP="$REPO/MacPortable.sv"
if [ -n "$EXT_DRIVE" ]; then
	sed "s/portable_floppy #(.EXT_DRIVE([01]))/portable_floppy #(.EXT_DRIVE($EXT_DRIVE))/" \
		"$TOP" > MacPortable_sim.sv
	TOP="$WORK/MacPortable_sim.sv"
fi

R="$REPO/rtl"
verilator --binary --timing -j 0 -O3 --x-assign fast --x-initial fast \
	--noassert -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	-Wno-PINMISSING -Wno-MULTIDRIVEN -Wno-UNOPTFLAT -Wno-COMBDLY \
	-Wno-INITIALDLY -Wno-LATCH -Wno-BLKANDNBLK \
	--timescale-override 1ps/1ps \
	--top-module tb_top -Mdir obj -o Vtb \
	-I"$REPO" -I"$R" -I"$R/pmu" -I"$R/fx68k" \
	"$REPO/sim/system/stubs.sv" "$REPO/sim/system/tb_top.sv" \
	"$REPO/sys/video_freak.sv" "$REPO/sys/math.sv" via6522.v \
	"$R/fx68k/fx68k.sv" "$R/fx68k/fx68kAlu.sv" "$R/fx68k/uaddrPla.sv" \
	"$R/scsi.v" "$R/ncr5380.sv" "$R/cd_audio.sv" "$R/cd_mix.v" \
	"$R/floppy_track_encoder.v" "$R/floppy_track_decoder.v" \
	"$R/floppy_write_committer.v" "$R/floppy.v" \
	"$R/floppy_moof.v" "$R/adb_bus.sv" "$R/scc.v" \
	"$R/uart/txuart.v" "$R/uart/rxuart.v" "$R/iwm.v" \
	"$R/se30_swim.v" "$R/se30_fdhd.v" "$R/se30_flp_loader.v" \
	"$R/se30_flp_encoder.v" "$R/se30_flp_decoder.v" "$R/se30_flp_sdwriter.v" \
	"$R/se30_flp_dkmux.v" "$R/portable_floppy.sv" \
	"$R/dcd.v" "$R/dcd_link.v" "$R/dcd_disk.v" "$R/disk_pwm_duty.v" \
	"$R/addrDecoder.v" "$R/addrController_top.v" "$R/cpu_wait.v" \
	"$R/pmu/m740.sv" "$R/pmu/m50753.sv" "$R/pmu/pmu_glue.sv" \
	"$R/dataController_top.sv" "$R/portableVideo.v" "$R/portableASC.sv" \
	"$R/rtc.v" "$TOP"

./obj/Vtb +ms="$MS" +status="$STATUS" "$@"
echo "logs in $WORK: io.log pc.log screen.pbm"
