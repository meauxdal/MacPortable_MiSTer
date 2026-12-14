# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

# run.ps1 -- simulate the PMU firmware on m50753.sv with ModelSim ASE.
#
#   .\sim\pmu\run.ps1 [-Ms 1200] [-KeyMs 500] [-CheckClock] [-CheckPram] [-CheckPower] [-CheckSleep]
#
# -CheckPram wants no key press and about 200 ms: -KeyMs -1 -Ms 200.
# -CheckPower wants a key press and about 6 s: -KeyMs 500 -Ms 6000.
# -CheckSleep wants no key press and about 4 s: -KeyMs -1 -Ms 4000.
#
# Builds in a work folder under $env:TEMP, converts rom/PMU*.bin to hex and
# writes pmu_trace.txt there (instruction trace and port changes).
param(
	[int]$Ms = 1200,
	[int]$KeyMs = 500,
	[switch]$CheckClock,
	[switch]$CheckPram,
	[switch]$CheckPower,
	[switch]$CheckSleep
)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path "$PSScriptRoot\..\.."
$msim = 'C:\intelFPGA_lite\17.0\modelsim_ase\win32aloem'
$work = Join-Path $env:TEMP 'macportable_pmusim'
New-Item -ItemType Directory -Force $work | Out-Null
$rom = Get-ChildItem "$repo\rom\PMU*.bin" | Select-Object -First 1
python -I "$repo\sim\pmu\rom2hex.py" $rom.FullName "$work\pmu.hex"
Push-Location $work
try {
	if (-not (Test-Path work)) { & "$msim\vlib.exe" work | Out-Null }
	& "$msim\vlog.exe" -quiet -sv "+incdir+$repo\rtl\pmu" `
		"$repo\rtl\pmu\m740.sv" "$repo\rtl\pmu\m50753.sv" "$repo\rtl\pmu\pmu_glue.sv" `
		"$repo\sim\pmu\tb_pmu.sv"
	if ($LASTEXITCODE -ne 0) { throw 'PMU simulation compile failed' }
	$simArgs = @('+rom=pmu.hex', "+ms=$Ms", "+key=$KeyMs")
	if ($CheckClock) { $simArgs += '+check_clock' }
	if ($CheckPram) { $simArgs += '+check_pram' }
	if ($CheckPower) { $simArgs += '+check_power' }
	if ($CheckSleep) { $simArgs += '+check_sleep' }
	& "$msim\vsim.exe" -c -onfinish stop `
		-do 'run -all; quit -code [expr {[examine -radix binary /tb_pmu/test_passed] ne "1"}]' tb_pmu @simArgs
	if ($LASTEXITCODE -ne 0) { throw 'PMU simulation failed' }
	Write-Host "trace: $work\pmu_trace.txt"
} finally {
	Pop-Location
}
