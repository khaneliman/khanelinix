#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local icons = require("helpers.icons")
local logger = require("helpers.logger")
local popup = require("helpers.popup")
require("helpers.utils")

local popupWidth = 304
local network = {}

network.down = Sbar.add("item", "network.down", {
	background = {
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
	},
	label = {
		font = {
			family = settings.font,
			size = settings.font_sizes.stats_network_label,
			style = "Heavy",
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		align = "right",
		color = colors.text,
		padding_left = settings.spacing.hairline,
		padding_right = settings.spacing.none,
		width = settings.widths.network_label,
	},
	icon = {
		font = {
			family = settings.nerd_font,
			size = settings.font_sizes.stats_large_icon,
			style = "Bold",
		},
		align = "center",
		string = icons.stats.network_down,
		color = colors.green,
		highlight_color = colors.blue,
		width = settings.widths.network_icon,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
	position = "right",
	width = settings.widths.network_stack,
	y_offset = settings.offsets.network_down_y,
})

network.up = Sbar.add("item", "network.up", {
	background = {
		padding_left = settings.spacing.none,
		padding_right = settings.offsets.network_stack_overlap,
	},
	label = {
		font = {
			family = settings.font,
			size = settings.font_sizes.stats_network_label,
			style = "Heavy",
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		align = "right",
		color = colors.text,
		padding_left = settings.spacing.hairline,
		padding_right = settings.spacing.none,
		width = settings.widths.network_label,
	},
	icon = {
		font = {
			family = settings.nerd_font,
			size = settings.font_sizes.stats_large_icon,
			style = "Bold",
		},
		align = "center",
		string = icons.stats.network_up,
		color = colors.green,
		highlight_color = colors.blue,
		width = settings.widths.network_icon,
	},
	position = "right",
	y_offset = settings.offsets.network_up_y,
})

local helper_command = "killall sketchy_network_load >/dev/null 2>&1; sketchy_network_load en0 network_update 10.0"
local stop_helper_command = "killall sketchy_network_load >/dev/null 2>&1"
local updateTopConnections
local recentProcesses = {}
local recentOrder = {}
local recentTtlSeconds = 20
local updateTopConnectionsInFlight = false
local isActive = true
local controller
local row_texts = {}

local function refreshPopupLoop()
	if not controller or not controller.is_open then
		return
	end

	updateTopConnections()
	DELAY(2, refreshPopupLoop)
end

controller = popup.new(network.down, {
	targets = { network.down, network.up },
	on_open = function()
		refreshPopupLoop()
	end,
	on_right_click = function()
		if updateTopConnections then
			updateTopConnections()
		end
	end,
})

local network_header = controller:add_header("network.header", popupWidth, {
	icon = icons.stats.network_sf,
	icon_color = colors.blue,
	title = "Network",
	summary = "Activity  ↗",
	icon_ratio = 0.42,
	on_click = function()
		Sbar.exec("open -a 'Activity Monitor'", function() end)
		controller:close()
	end,
	on_right_click = function()
		if updateTopConnections then
			updateTopConnections()
		end
	end,
})

controller:add_separator("network.rule", popupWidth)

network.header = controller:add_row("network.details.header", popupWidth, {
	icon = { drawing = false },
	label = {
		string = " PROC              IN        OUT",
		font = {
			family = settings.nerd_font,
			size = settings.font_sizes.popup_label,
			style = "Bold",
			features = settings.nerd_caps_font_features,
		},
		align = "left",
		color = colors.subtext0,
		padding_left = settings.spacing.wide,
		padding_right = settings.spacing.wide,
		width = popupWidth,
	},
	background = {
		height = settings.dimensions.github_popup_row_height,
	},
}, false)

network.rows = {}
for i = 1, 5 do
	network.rows[i] = controller:add_row("network.details." .. i, popupWidth, {
		icon = { drawing = false },
		label = {
			string = "",
			font = {
				family = settings.nerd_font,
				size = settings.font_sizes.popup_label,
				style = "Regular",
				features = settings.nerd_numeric_font_features,
			},
			align = "left",
			color = colors.text,
			padding_left = settings.spacing.wide,
			padding_right = settings.spacing.wide,
			width = popupWidth,
		},
		background = {
			height = settings.dimensions.github_popup_row_height,
		},
	}, true)

	network.rows[i]:subscribe("mouse.clicked", function()
		local current = row_texts[i] or ""
		if current == "" then
			return
		end
		popup.copy_with_feedback(network.rows[i], STR_TRIM(current), function()
			network.rows[i]:set({
				label = {
					string = row_texts[i] or current,
					color = colors.text,
				},
			})
		end)
	end)
end

controller:add_width_floor("network.details.width_floor", popupWidth)

local function start_helper()
	Sbar.exec(helper_command)
end

local function stop_helper()
	Sbar.exec(stop_helper_command)
end

start_helper()

local function formatBytes(bytes)
	local value = tonumber(bytes) or 0
	local units = { "B", "K", "M", "G" }
	local unitIndex = 1

	while value >= 1024 and unitIndex < #units do
		value = value / 1024
		unitIndex = unitIndex + 1
	end

	if unitIndex == 1 then
		return string.format("%4d%s", value, units[unitIndex])
	end

	return string.format("%4.1f%s", value, units[unitIndex])
end

local function touchRecentProcess(proc, inb, outb, active)
	recentProcesses[proc] = {
		inb = inb,
		outb = outb,
		isActive = active,
		lastSeen = os.time(),
	}

	for index, value in ipairs(recentOrder) do
		if value == proc then
			table.remove(recentOrder, index)
			break
		end
	end

	table.insert(recentOrder, 1, proc)
end

local function expireRecentProcesses()
	local now = os.time()
	local nextOrder = {}

	for _, proc in ipairs(recentOrder) do
		local entry = recentProcesses[proc]
		if entry ~= nil and (now - entry.lastSeen) <= recentTtlSeconds then
			table.insert(nextOrder, proc)
		else
			recentProcesses[proc] = nil
		end
	end

	recentOrder = nextOrder
end

updateTopConnections = function()
	if updateTopConnectionsInFlight then
		return
	end
	updateTopConnectionsInFlight = true
	Sbar.exec(
		"nettop -P -L 1 -t wifi -t wired -k time,interface,state,rx_dupe,rx_ooo,re-tx,rtt_avg,rcvsize,tx_win,tc_class,tc_mgt,cc_algo,P,C,R,W,arch 2>/dev/null",
		function(output)
			updateTopConnectionsInFlight = false
			if IS_EMPTY(output) then
				logger.warn("network", "nettop_empty", {})
				return
			end

			local processes = {}
			for line in output:gmatch("[^\r\n]+") do
				if not line:match("^time") then
					local fields = STR_SPLIT(line, ",")
					local proc = fields[1]
					local inb = tonumber(fields[2]) or 0
					local outb = tonumber(fields[3]) or 0
					if proc and proc ~= "" and not proc:match("^bytes_in") then
						local cleanProc = proc:gsub("%.%d+$", "")
						if #cleanProc > 16 then
							cleanProc = cleanProc:sub(1, 16)
						end

						if not processes[cleanProc] then
							processes[cleanProc] = { inb = 0, outb = 0 }
						end
						processes[cleanProc].inb = processes[cleanProc].inb + inb
						processes[cleanProc].outb = processes[cleanProc].outb + outb
					end
				end
			end

			local activeProcs = {}
			for proc, data in pairs(processes) do
				if data.inb > 0 or data.outb > 0 then
					table.insert(activeProcs, { proc = proc, inb = data.inb, outb = data.outb })
				end
			end

			table.sort(activeProcs, function(a, b)
				return (a.inb + a.outb) > (b.inb + b.outb)
			end)

			for _, item in ipairs(activeProcs) do
				touchRecentProcess(item.proc, item.inb, item.outb, true)
			end

			for proc, entry in pairs(recentProcesses) do
				if not processes[proc] or (processes[proc].inb == 0 and processes[proc].outb == 0) then
					entry.isActive = false
				end
			end

			expireRecentProcesses()

			local visibleRows = {}
			for i = 1, math.min(5, #recentOrder) do
				local proc = recentOrder[i]
				local entry = recentProcesses[proc]
				if entry then
					local formatted =
						string.format("%-16s %5s %5s", proc, formatBytes(entry.inb), formatBytes(entry.outb))
					table.insert(visibleRows, " " .. formatted)
				end
			end

			logger.debug("network", "top_connections_updated", { active = #activeProcs, recent = #recentOrder })

			for i, row in ipairs(network.rows) do
				local text = visibleRows[i] or ""
				row_texts[i] = text
				row:set({
					label = {
						string = text,
					},
				})
			end
		end
	)
end

network.down:subscribe("network_update", function(env)
	if not isActive then
		return
	end
	if IS_SYSTEM_SLEEPING then
		return
	end
	if env == nil or IS_EMPTY(env.upload) or IS_EMPTY(env.download) then
		logger.warn("network", "update_missing_fields", {
			upload = tostring(env and env.upload or ""),
			download = tostring(env and env.download or ""),
		})
		return
	end

	local up_color = (env.upload == "000 Bps") and colors.subtext0 or colors.green
	local down_color = (env.download == "000 Bps") and colors.subtext0 or colors.blue
	network.up:set({
		icon = { color = up_color },
		label = {
			string = env.upload,
		},
	})
	network.down:set({
		icon = { color = down_color },
		label = {
			string = env.download,
		},
	})
	network_header:set({
		label = {
			string = "↓ " .. env.download .. " · ↑ " .. env.upload .. "  ↗",
		},
	})

	if controller.is_open then
		updateTopConnections()
	end
end)

function network.activate()
	if isActive then
		return
	end

	isActive = true
	start_helper()
end

function network.deactivate()
	if not isActive then
		return
	end

	isActive = false
	controller:close()
	stop_helper()
end

return network
