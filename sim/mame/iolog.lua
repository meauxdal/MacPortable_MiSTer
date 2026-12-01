-- iolog.lua -- MAME's macprtb I/O, written in sim/system/tb_top.sv's io.log
-- format so the two can be lined up: every 68000 access to $F60000-$FEFFFF
-- (SWIM, VIA, SCSI, ASC, PDS ID, SCC, $FE0000), repeats folded into a count.
--
--   mame macprtb -flop1 disk.dsk -seconds_to_run 10 -nothrottle \
--        -video none -sound none -autoboot_script iolog.lua
--
-- Writes mame_io.log in the current folder; stops logging after
-- IOLOG_MS (environment, default 8000) ms of emulated time.

local cpu   = manager.machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local f     = io.open("mame_io.log", "w")
local limit = tonumber(os.getenv("IOLOG_MS") or "8000")

local function kind(a)
	local hi = a >> 16
	if hi == 0xf6 then return "SWIM" end
	if hi == 0xf7 then return "VIA " end
	if hi == 0xf9 then return "SCSI" end
	if hi == 0xfb then return "ASC " end
	if hi == 0xfc then return "PDS " end
	if hi == 0xfd then return "SCC " end
	return "NONE"
end

local last, reps, done = nil, 0, false

local function emit(rw, offset, data, mask)
	if done then return end
	local ms = manager.machine.time:as_double() * 1000
	if ms > limit then
		if reps > 0 then f:write(string.format("    ... x%d\n", reps + 1)) end
		f:close()
		done = true
		return
	end
	local a = offset & 0xfffffe
	local lanes = ((mask & 0xff00) ~= 0 and "U" or "-") ..
	              ((mask & 0x00ff) ~= 0 and "L" or "-")
	local key = string.format("%s %s %06x %s %04x", kind(a), rw, a, lanes,
	                          data & 0xffff)
	if key == last then reps = reps + 1; return end
	if reps > 0 then f:write(string.format("    ... x%d\n", reps + 1)) end
	reps, last = 0, key
	f:write(string.format("%10.3f ms  pc~%06x  %s\n", ms,
	                      cpu.state["CURPC"].value & 0xffffff, key))
end

-- the taps must stay referenced or they are collected
taps = {
	space:install_read_tap(0xf60000, 0xfeffff, "iolog_r",
		function(offset, data, mask) emit("R", offset, data, mask) end),
	space:install_write_tap(0xf60000, 0xfeffff, "iolog_w",
		function(offset, data, mask) emit("W", offset, data, mask) end),
}
