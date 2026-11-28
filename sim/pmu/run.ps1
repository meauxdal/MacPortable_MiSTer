# run.ps1 -- simulate the PMU firmware on m50753.sv with ModelSim ASE.
#
#   .\sim\pmu\run.ps1 [-Ms 1200] [-KeyMs 500]
#
# Builds in a work folder under $env:TEMP, converts rom/PMU*.bin to hex and
# writes pmu_trace.txt there (instruction trace and port changes).
param(
	[int]$Ms = 1200,
	[int]$KeyMs = 500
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
		"$repo\rtl\pmu\m740.sv" "$repo\rtl\pmu\m50753.sv" "$repo\sim\pmu\tb_pmu.sv"
	& "$msim\vsim.exe" -c -do 'run -all; quit' tb_pmu +rom=pmu.hex "+ms=$Ms" "+key=$KeyMs"
	Write-Host "trace: $work\pmu_trace.txt"
} finally {
	Pop-Location
}
