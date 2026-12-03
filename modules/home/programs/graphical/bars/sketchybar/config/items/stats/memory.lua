#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local icons = require("helpers.icons")
local logger = require("helpers.logger")

local memory = Sbar.add("item", "memory", {
	background = {
		padding_left = settings.spacing.compact,
	},
	label = {
		font = {
			family = settings.font,
			size = settings.font_sizes.stats_label,
			style = "Heavy",
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		align = "right",
		color = colors.text,
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.none,
		width = settings.widths.percent_label,
	},
	icon = {
		string = icons.stats.memory,
		color = colors.green,
		font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.stats_icon,
		},
	},
	popup = {
		align = "right",
		height = settings.dimensions.popup_height,
	},
	update_freq = 60,
	position = "right",
})

local popupVisible = false
local isActive = true
local process_monitor = require("items.stats.process_monitor")

local monitor = process_monitor(
	memory.name,
	settings.widths.popup_process,
	" PID    MEM  CPU  PROC",
	colors.green,
	[[
		ps -Arcwwwxo pid=,%mem=,%cpu=,comm= | sort -k2 -nr | awk 'NR <= 5 {
				cmd = $4
				sub(".*/", "", cmd)
				if (length(cmd) > 16) {
					cmd = substr(cmd, 1, 16)
				}
				printf "%5s  %4.1f %4.1f  %s\n", $1, $2, $3, cmd
			}'
	]],
	function(row_string)
		local pid = row_string:match("^%s*(%d+)")
		local command = row_string:match("^%s*%d+%s+[%d%.]+%s+[%d%.]+%s+(.+)$")
		return pid, command
	end
)

local function refresh_memory()
	if not isActive or IS_SYSTEM_SLEEPING then
		return
	end

	Sbar.exec(
		"memory_pressure | grep 'System-wide memory free percentage:' | awk '{ printf(\"%02.0f\\n\", 100-$5\"%\") }'",
		function(memoryUsage)
			memoryUsage = STR_TRIM(memoryUsage)
			if IS_EMPTY(memoryUsage) then
				logger.warn("memory", "empty_usage", {})
				return
			end
			memory:set({ label = memoryUsage .. "%" })
		end
	)

	if popupVisible then
		monitor.update()
	end
end

memory:subscribe({
	"routine",
	"forced",
	"system_woke_debounced",
}, refresh_memory)

memory:subscribe("mouse.clicked", function()
	logger.debug("memory", "open_activity_monitor", {})
	Sbar.exec("open -a 'Activity Monitor'")
end)

memory:subscribe("mouse.entered", function()
	popupVisible = true
	monitor.update()
	memory:set({ popup = { drawing = true } })
	logger.debug("memory", "popup_opened", {})
end)

memory:subscribe({
	"mouse.exited",
	"mouse.exited.global",
}, function()
	popupVisible = false
	memory:set({ popup = { drawing = false } })
	logger.debug("memory", "popup_closed", {})
end)

function memory.activate()
	if isActive then
		return
	end

	isActive = true
	refresh_memory()
end

function memory.deactivate()
	if not isActive then
		return
	end

	isActive = false
	popupVisible = false
	memory:set({ popup = { drawing = false } })
end

return memory
