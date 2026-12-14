# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Elle Ball

# Run the bounded VRAM and scanout test with ModelSim ASE.
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path "$PSScriptRoot\..\.."
$msim = Split-Path (Get-Command vsim.exe -ErrorAction Stop).Source
$work = Join-Path $env:TEMP 'macportable_videosim'
New-Item -ItemType Directory -Force $work | Out-Null
Push-Location $work
try {
	if (-not (Test-Path work)) {
		& "$msim\vlib.exe" work
		if ($LASTEXITCODE -ne 0 -or !(Test-Path work)) { throw 'Could not create ModelSim library' }
	}
	& "$msim\vlog.exe" -quiet -sv "+incdir+$repo\rtl" `
		"$repo\rtl\addrDecoder.v" "$repo\rtl\addrController_top.v" `
		"$repo\rtl\portableVideo.v" "$repo\sim\video\tb_video.sv"
	if ($LASTEXITCODE -ne 0) { throw 'Video simulation compile failed' }
	& "$msim\vsim.exe" -c -onfinish stop `
		-do 'run -all; quit -code [expr {[examine -radix binary /tb_video/test_passed] ne "1"}]' tb_video
	if ($LASTEXITCODE -ne 0) { throw 'Video simulation failed' }
} finally {
	Pop-Location
}
