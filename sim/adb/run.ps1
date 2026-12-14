# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

# run.ps1 -- check rtl/adb_bus.sv with ModelSim ASE (sim/adb/tb_adb.sv).
#
#   .\sim\adb\run.ps1
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path "$PSScriptRoot\..\.."
$msim = 'C:\intelFPGA_lite\17.0\modelsim_ase\win32aloem'
$work = Join-Path $env:TEMP 'macportable_adbsim'
New-Item -ItemType Directory -Force $work | Out-Null
Push-Location $work
try {
	if (-not (Test-Path work)) { & "$msim\vlib.exe" work | Out-Null }
	& "$msim\vlog.exe" -quiet -sv "+incdir+$repo\rtl" `
		"$repo\rtl\adb_bus.sv" "$repo\sim\adb\tb_adb.sv"
	& "$msim\vsim.exe" -c -do 'run -all; quit' tb_adb
} finally {
	Pop-Location
}
