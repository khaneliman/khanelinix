#!/usr/bin/env lua

local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 276
local percent = 0
local charging = false
local status_label = "Unknown"
local remaining_label = "—"
local source_label = "Battery"
local refresh_in_flight = false
local last_pushed_percent = nil
local last_pushed_charging = nil

local battery = Sbar.add("item", "battery", {
	position = "right",
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	icon = {
		y_offset = -1,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.default,
		font = {
			family = settings.nerd_font,
			style = "Regular",
			size = settings.font_sizes.control_battery_icon,
		},
	},
	label = {
		drawing = false,
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.default,
		font = {
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		align = "right",
		width = settings.widths.percent_label,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
	update_freq = 120,
})

local refresh_battery

local controller = popup.new(battery, {
	on_right_click = function()
		if refresh_battery then
			refresh_battery()
		end
	end,
})

local header_item = controller:add_header("battery.header", popup_width, {
	icon = icons.battery_header,
	icon_color = colors.green,
	title = "Battery",
	summary = "0%  ↗",
	icon_ratio = 0.52,
	on_click = function()
		Sbar.exec("open 'x-apple.systempreferences:com.apple.Battery-Settings.extension'", function() end)
		controller:close()
	end,
	on_right_click = function()
		if refresh_battery then
			refresh_battery()
		end
	end,
})

controller:add_separator("battery.rule", popup_width)

local status_row = controller:add_kv_row("battery.status", popup_width, {
	key = "Status",
	value = status_label,
	left_width = 132,
})

local remaining_row = controller:add_kv_row("battery.remaining", popup_width, {
	key = "Time Remaining",
	value = remaining_label,
	left_width = 132,
})

local source_row = controller:add_kv_row("battery.source", popup_width, {
	key = "Power Source",
	value = source_label,
	left_width = 132,
})

local function update_popup_rows(accent_color)
	local header_icon = charging and icons.battery_charging or icons.battery_header
	local short_source = (source_label == "AC Power") and "AC" or "Batt"
	header_item:set({
		icon = {
			string = header_icon .. "  Battery",
			color = accent_color or colors.green,
		},
		label = {
			string = tostring(percent) .. "% · " .. short_source .. "  ↗",
		},
	})
	status_row:set({
		label = {
			string = status_label,
			color = accent_color or colors.text,
		},
	})
	remaining_row:set({
		label = {
			string = remaining_label,
			color = colors.text,
		},
	})
	source_row:set({
		label = {
			string = source_label,
			color = colors.text,
		},
	})
end

local function parse_battery_info(batt_info)
	local found, _, charge = batt_info:find("(%d+)%%")
	local parsed_percent = found and tonumber(charge) or nil
	local is_charging = batt_info:find("AC Power", 1, true) ~= nil
	local power_source = is_charging and "AC Power" or "Battery"

	local raw_state = batt_info:match("%d+%%%s*;%s*([^;\r\n]+)")
	raw_state = raw_state and (raw_state:gsub("^%s+", ""):gsub("%s+$", ""):lower()) or ""
	local readable_status = "Unknown"
	if raw_state == "charged" then
		readable_status = "Charged"
	elseif raw_state == "finishing charge" then
		readable_status = "Finishing Charge"
	elseif raw_state == "charging" then
		readable_status = "Charging"
	elseif raw_state == "discharging" then
		readable_status = "Discharging"
	elseif raw_state == "ac attached" then
		readable_status = "AC Attached"
	elseif raw_state ~= "" then
		readable_status = raw_state:gsub("^%l", string.upper)
	end

	local time_left = batt_info:match("(%d+:%d+)%s+remaining")
	local readable_remaining = "—"
	if time_left then
		readable_remaining = time_left .. " left"
	elseif raw_state == "charged" then
		readable_remaining = "Full"
	elseif batt_info:find("no estimate", 1, true) then
		readable_remaining = "Calculating…"
	end

	return parsed_percent, is_charging, readable_status, readable_remaining, power_source
end

local thresholds = {
	{
		percent = 100,
		charging_icon = icons.battery.charging._100,
		non_charging_icon = icons.battery.non_charging._100,
		color = colors.green,
	},
	{
		percent = 90,
		charging_icon = icons.battery.charging._90,
		non_charging_icon = icons.battery.non_charging._90,
		color = colors.green,
	},
	{
		percent = 80,
		charging_icon = icons.battery.charging._80,
		non_charging_icon = icons.battery.non_charging._80,
		color = colors.green,
	},
	{
		percent = 70,
		charging_icon = icons.battery.charging._70,
		non_charging_icon = icons.battery.non_charging._70,
		color = colors.green,
	},
	{
		percent = 60,
		charging_icon = icons.battery.charging._60,
		non_charging_icon = icons.battery.non_charging._60,
		color = colors.yellow,
	},
	{
		percent = 50,
		charging_icon = icons.battery.charging._50,
		non_charging_icon = icons.battery.non_charging._50,
		color = colors.yellow,
	},
	{
		percent = 40,
		charging_icon = icons.battery.charging._40,
		non_charging_icon = icons.battery.non_charging._40,
		color = colors.peach,
	},
	{
		percent = 30,
		charging_icon = icons.battery.charging._30,
		non_charging_icon = icons.battery.non_charging._30,
		color = colors.peach,
	},
	{
		percent = 20,
		charging_icon = icons.battery.charging._20,
		non_charging_icon = icons.battery.non_charging._20,
		color = colors.red,
	},
	{
		percent = 10,
		charging_icon = icons.battery.charging._10,
		non_charging_icon = icons.battery.non_charging._10,
		color = colors.red,
	},
	{
		percent = 0,
		charging_icon = icons.battery.charging._0,
		non_charging_icon = icons.battery.non_charging._0,
		color = colors.red,
	},
}

local function attach_copy_row(row, get_value, get_restore)
	row:subscribe("mouse.clicked", function()
		local value, restore_color = get_restore()
		popup.copy_with_feedback(row, get_value, function()
			row:set({
				label = {
					string = value,
					color = restore_color or colors.text,
				},
			})
		end)
	end)
end

local last_color = colors.green

attach_copy_row(status_row, function()
	return string.format("%d%% %s (%s, %s)", percent, status_label, remaining_label, source_label)
end, function()
	return status_label, last_color
end)
attach_copy_row(remaining_row, function()
	return remaining_label
end, function()
	return remaining_label, colors.text
end)
attach_copy_row(source_row, function()
	return source_label
end, function()
	return source_label, colors.text
end)

refresh_battery = function()
	if IS_SYSTEM_SLEEPING or refresh_in_flight then
		return
	end

	refresh_in_flight = true
	logger.debug("battery", "refresh", {})
	Sbar.exec("pmset -g batt", function(batt_info)
		refresh_in_flight = false
		if IS_EMPTY(batt_info) then
			logger.warn("battery", "pmset_empty", {})
			return
		end

		local previous_percent = percent
		local parsed_percent, is_charging, parsed_status, parsed_remaining, parsed_source =
			parse_battery_info(batt_info)
		if parsed_percent ~= nil then
			percent = parsed_percent
		else
			logger.warn("battery", "percent_parse_failed", { output = batt_info })
		end

		charging = is_charging
		status_label = parsed_status
		remaining_label = parsed_remaining
		source_label = parsed_source

		if percent ~= previous_percent then
			logger.info("battery", "charge_changed", { previous = previous_percent, current = percent })
		end

		if parsed_percent ~= nil and (percent ~= last_pushed_percent or charging ~= last_pushed_charging) then
			last_pushed_percent = percent
			last_pushed_charging = charging
			Sbar.exec(
				string.format(
					"dynamic-island-sketchybar --trigger battery_state_changed PERCENT=%d CHARGING=%d >/dev/null 2>&1 || true",
					percent,
					charging and 1 or 0
				)
			)
		end

		if percent <= 15 then
			logger.warn("battery", "low_battery", { percent = percent, charging = charging })
		end

		local icon = "!"
		local color = colors.green
		for _, threshold in ipairs(thresholds) do
			if percent >= threshold.percent then
				icon = charging and threshold.charging_icon or threshold.non_charging_icon
				color = threshold.color
				break
			end
		end
		last_color = color

		battery:set({
			icon = {
				string = icon,
				color = color,
				padding_right = (percent < 50) and settings.spacing.tight or settings.spacing.default,
			},
			label = {
				string = percent .. "%",
				drawing = percent < 50,
			},
		})
		update_popup_rows(color)
	end)
end

battery:subscribe({
	"routine",
	"forced",
	"power_source_change",
	"system_woke_debounced",
}, function(_)
	refresh_battery()
end)

return battery
