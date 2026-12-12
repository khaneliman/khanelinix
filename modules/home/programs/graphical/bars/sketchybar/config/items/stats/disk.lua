#!/usr/bin/env lua

local colors = require("helpers.colors")
local icons = require("helpers.icons")
local logger = require("helpers.logger")
local metric = require("items.stats.metric")

local accent = colors.blue
local disk = metric("disk", icons.stats.disk_sf, accent, 60)

local isActive = true
local process_monitor = require("items.stats.process_monitor")

local monitor = process_monitor(
	disk,
	312,
	"Disk I/O",
	icons.stats.disk_sf,
	"  PID   PGINS   FLTS  PROC",
	accent,
	[=[
		top -l 1 -o pageins -stats pid,command,pageins,faults,mem | awk '
			/^PID[[:space:]]+COMMAND/ {
				capture = 1
				next
			}
			capture && count < 5 && NF >= 5 {
				cmd = $2
				if (length(cmd) > 16) {
					cmd = substr(cmd, 1, 16)
				}
				printf " %5s  %6s  %5s  %s\n", $1, $3, $4, cmd
				count++
			}
		'
	]=],
	function(row_string)
		local pid = row_string:match("^%s*(%d+)")
		local command = row_string:match("^%s*%d+%s+%d+%s+%d+%s+(.+)$")
		return pid, command
	end
)

local function refresh_disk()
	if not isActive or IS_SYSTEM_SLEEPING then
		return
	end

	Sbar.exec("df -H | grep -E '^(/dev/disk3s1s1 ).' | awk '{ printf (\"%s\\n\", $5) }'", function(diskUsage)
		diskUsage = STR_TRIM(diskUsage)
		if IS_EMPTY(diskUsage) then
			logger.warn("disk", "empty_usage", {})
			return
		end
		disk:set({ label = diskUsage })
		monitor.set_summary(diskUsage, colors.subtext0)
	end)

	if monitor.is_open() then
		monitor.update()
	end
end

disk:subscribe({
	"routine",
	"forced",
	"system_woke_debounced",
}, refresh_disk)

function disk.activate()
	if isActive then
		return
	end

	isActive = true
	refresh_disk()
end

function disk.deactivate()
	if not isActive then
		return
	end

	isActive = false
	monitor.close()
end

return disk
