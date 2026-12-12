#!/usr/bin/env lua

local icons = require("helpers.icons")
local colors = require("helpers.colors")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 312
local max_rows_per_section = 10
local refresh_generation = 0
local icon_refresh_in_flight = false
local icon_refresh_pending = false
local popup_refresh_in_flight = false
local popup_refresh_pending = false
local blueutil_in_flight = false
local blueutil_queue = {}

local bluetooth = Sbar.add("item", "bluetooth", {
	position = "right",
	align = "right",
	update_freq = 120,
	icon = {
		drawing = true,
		string = icons.bluetooth,
		color = colors.peach,
		y_offset = -1,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.default,
		font = {
			family = settings.nerd_font,
			style = "Bold",
			size = settings.font_sizes.control_nerd_icon,
		},
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local function trim(value)
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_device_entry(line)
	local raw = trim(line)
	if raw == "" then
		return nil
	end

	local quoted_label = raw:match('"(.-)"')
	local name = quoted_label and trim(quoted_label) or raw
	if name == "" then
		return nil
	end

	local address = raw:match("address:%s*([%x%-:]+)")
	local connected = raw:find(", connected", 1, true) ~= nil and raw:find("not connected", 1, true) == nil
	return {
		name = name,
		address = address,
		connected = connected,
	}
end

local function parse_device_list(result)
	local devices = {}
	for line in tostring(result or ""):gmatch("[^\n]+") do
		local entry = parse_device_entry(line)
		if entry ~= nil then
			table.insert(devices, entry)
		end
	end
	return devices
end

local function device_icon_for(name)
	local source = string.lower(name or "")

	if source:find("head") or source:find("airpods") then
		return icons.bluetooth_devices.headphones
	end
	if source:find("phone") or source:find("iphone") then
		return icons.bluetooth_devices.phone
	end
	if source:find("watch") then
		return icons.bluetooth_devices.watch
	end
	if source:find("speaker") or source:find("home theater") or source:find("sound") then
		return icons.bluetooth_devices.speaker
	end
	if source:find("keyboard") or source:find("kinesis") or source:find("advantage") then
		return icons.bluetooth_devices.keyboard
	end
	if source:find("mouse") or source:find("trackpad") then
		return icons.bluetooth_devices.mouse
	end
	if source:find("controller") or source:find("game") then
		return icons.bluetooth_devices.controller
	end

	return icons.bluetooth_devices.default
end

local function run_next_blueutil()
	if blueutil_in_flight or #blueutil_queue == 0 then
		return
	end

	blueutil_in_flight = true
	local job = table.remove(blueutil_queue, 1)
	Sbar.exec(job.command, function(result)
		blueutil_in_flight = false
		if type(job.callback) == "function" then
			job.callback(result)
		end
		run_next_blueutil()
	end)
end

local function exec_blueutil(command, callback)
	table.insert(blueutil_queue, {
		command = command,
		callback = callback,
	})
	run_next_blueutil()
end

local refresh_popup
local toggle_power

local controller = popup.new(bluetooth, {
	on_open = function()
		if refresh_popup then
			refresh_popup()
		end
	end,
	on_close = function()
		refresh_generation = refresh_generation + 1
		popup_refresh_pending = false
	end,
	on_right_click = function()
		if toggle_power then
			toggle_power()
		end
	end,
})

local function add_device_row(entry, is_connected)
	local row = controller:add_item_row(controller:next_name("device"), popup_width, {
		icon = device_icon_for(entry.name),
		icon_color = is_connected and colors.green or colors.blue,
		label = entry.name,
		label_color = is_connected and colors.text or colors.subtext0,
		indent = settings.spacing.bar_left,
	})

	row:subscribe("mouse.clicked", function()
		if IS_EMPTY(entry.address) then
			return
		end
		local verb = is_connected and "--disconnect" or "--connect"
		local pending_text = is_connected and "Disconnecting…" or "Connecting…"
		row:set({
			label = {
				string = pending_text,
				color = colors.yellow,
			},
		})
		exec_blueutil("blueutil " .. verb .. " " .. SHELL_QUOTE(entry.address), function()
			DELAY(1, function()
				if controller.is_open then
					refresh_popup()
				end
			end)
		end)
	end)
end

local function render_loading()
	controller:clear()
	controller:add_header("bluetooth.header", popup_width, {
		icon = icons.bluetooth_devices.default,
		icon_color = colors.blue,
		title = "Bluetooth",
		summary = "Loading…  ↗",
		icon_ratio = 0.55,
		on_click = function()
			Sbar.exec("open 'x-apple.systempreferences:com.apple.BluetoothSettings'", function() end)
			controller:close()
		end,
		on_right_click = function()
			refresh_popup()
		end,
	})
	controller:add_separator("bluetooth.rule", popup_width)
	controller:add_item_row("bluetooth.loading", popup_width, {
		icon = icons.loading,
		icon_color = colors.subtext0,
		label = "Scanning devices…",
		label_color = colors.subtext0,
		interactive = false,
	})
	controller:add_width_floor("bluetooth.width_floor", popup_width)
end

local function render_popup_state(power_enabled, paired_devices, connected_devices)
	local connected_by_addr = {}
	local connected_by_name = {}
	for _, dev in ipairs(connected_devices) do
		if dev.address then
			connected_by_addr[dev.address] = true
		end
		connected_by_name[dev.name] = true
	end

	local connected_list = {}
	local paired_only = {}
	local seen_connected = {}

	for _, dev in ipairs(paired_devices) do
		local is_conn = dev.connected
			or (dev.address ~= nil and connected_by_addr[dev.address])
			or connected_by_name[dev.name] == true
		if is_conn then
			table.insert(connected_list, dev)
			seen_connected[dev.address or dev.name] = true
		else
			table.insert(paired_only, dev)
		end
	end

	for _, dev in ipairs(connected_devices) do
		local key = dev.address or dev.name
		if not seen_connected[key] then
			table.insert(connected_list, dev)
		end
	end

	local is_on = power_enabled ~= 0
	local summary = is_on and (tostring(#connected_list) .. " connected  ↗") or "Off  ↗"

	controller:clear()
	controller:add_header("bluetooth.header", popup_width, {
		icon = icons.bluetooth_devices.default,
		icon_color = is_on and colors.blue or colors.subtext0,
		title = "Bluetooth",
		summary = summary,
		summary_color = is_on and colors.subtext0 or colors.red,
		icon_ratio = 0.52,
		on_click = function()
			Sbar.exec("open 'x-apple.systempreferences:com.apple.BluetoothSettings'", function() end)
			controller:close()
		end,
		on_right_click = function()
			refresh_popup()
		end,
	})
	controller:add_separator("bluetooth.rule", popup_width)

	local power_row = controller:add_kv_row("bluetooth.power", popup_width, {
		icon = icons.bluetooth_devices.default,
		key = "Bluetooth Power",
		key_color = colors.text,
		value = is_on and "On" or "Off",
		value_color = is_on and colors.blue or colors.subtext0,
		left_width = 180,
	})
	power_row:subscribe("mouse.clicked", function()
		if toggle_power then
			toggle_power()
		end
	end)

	if #connected_list > 0 then
		controller:add_spacer(controller:next_name("spacer"), popup_width, settings.spacing.row_gap)
		controller:add_section_header("bluetooth.connected.header", popup_width, {
			title = "Connected (" .. tostring(#connected_list) .. ")",
			color = colors.blue,
		})
		for i = 1, math.min(#connected_list, max_rows_per_section) do
			add_device_row(connected_list[i], true)
		end
	end

	if #paired_only > 0 then
		controller:add_spacer(controller:next_name("spacer"), popup_width, settings.spacing.row_gap)
		controller:add_section_header("bluetooth.paired.header", popup_width, {
			title = "Paired (" .. tostring(#paired_only) .. ")",
			color = colors.blue,
		})
		for i = 1, math.min(#paired_only, max_rows_per_section) do
			add_device_row(paired_only[i], false)
		end
	elseif #connected_list == 0 then
		controller:add_spacer(controller:next_name("spacer"), popup_width, settings.spacing.row_gap)
		controller:add_item_row("bluetooth.empty", popup_width, {
			icon = icons.bluetooth_devices.default,
			icon_color = colors.subtext0,
			label = "No paired devices",
			label_color = colors.subtext0,
			interactive = false,
		})
	end

	controller:add_width_floor("bluetooth.width_floor", popup_width)
end

local function refresh_icon()
	if IS_SYSTEM_SLEEPING then
		return
	end

	if icon_refresh_in_flight then
		icon_refresh_pending = true
		logger.debug("bluetooth", "refresh_icon_coalesced", {})
		return
	end

	icon_refresh_in_flight = true
	exec_blueutil("blueutil -p", function(state)
		icon_refresh_in_flight = false
		local enabled = PARSE_NUMBER(state)
		if enabled == nil then
			logger.warn("bluetooth", "refresh_icon_parse_failed", { state = tostring(state) })
		else
			logger.debug("bluetooth", "refresh_icon", { enabled = (enabled == 1) })
			if enabled == 0 then
				bluetooth:set({ icon = icons.bluetooth_off })
			else
				bluetooth:set({ icon = icons.bluetooth })
			end
		end

		if icon_refresh_pending then
			icon_refresh_pending = false
			refresh_icon()
		end
	end)
end

local function finish_popup_refresh()
	popup_refresh_in_flight = false
	if popup_refresh_pending and controller.is_open then
		popup_refresh_pending = false
		refresh_popup()
		return
	end

	popup_refresh_pending = false
end

refresh_popup = function()
	refresh_generation = refresh_generation + 1
	local generation = refresh_generation

	if popup_refresh_in_flight then
		popup_refresh_pending = true
		logger.debug("bluetooth", "refresh_popup_coalesced", { generation = generation })
		return
	end

	popup_refresh_in_flight = true
	render_loading()

	exec_blueutil("blueutil -p", function(power_state)
		if generation ~= refresh_generation or not controller.is_open then
			finish_popup_refresh()
			return
		end

		local enabled = PARSE_NUMBER(power_state) or 1
		exec_blueutil("blueutil --paired", function(paired_result)
			if generation ~= refresh_generation or not controller.is_open then
				logger.debug(
					"bluetooth",
					"refresh_paired_stale",
					{ generation = generation, current = refresh_generation }
				)
				finish_popup_refresh()
				return
			end

			local paired_devices = parse_device_list(paired_result)
			exec_blueutil("blueutil --connected", function(connected_result)
				if generation ~= refresh_generation or not controller.is_open then
					logger.debug(
						"bluetooth",
						"refresh_connected_stale",
						{ generation = generation, current = refresh_generation }
					)
					finish_popup_refresh()
					return
				end

				local connected_devices = parse_device_list(connected_result)
				render_popup_state(enabled, paired_devices, connected_devices)
				finish_popup_refresh()
			end)
		end)
	end)
end

local function apply_toggle(parsed)
	if parsed == 0 then
		logger.debug("bluetooth", "toggle_turning_on", {})
		exec_blueutil("blueutil -p 1")
	else
		logger.debug("bluetooth", "toggle_turning_off", {})
		exec_blueutil("blueutil -p 0")
	end

	DELAY(1, function()
		Sbar.trigger("bluetooth_update")
		if controller.is_open then
			refresh_popup()
		end
	end)
end

toggle_power = function()
	logger.debug("bluetooth", "toggle_requested", {})
	exec_blueutil("blueutil -p", function(state)
		local parsed = PARSE_NUMBER(state)
		if parsed == nil then
			logger.warn("bluetooth", "toggle_state_parse_failed", { state = tostring(state) })
			return
		end
		apply_toggle(parsed)
	end)
end

bluetooth:subscribe({
	"routine",
	"forced",
	"bluetooth_update",
	"system_woke_debounced",
}, function()
	refresh_icon()
end)

return bluetooth
