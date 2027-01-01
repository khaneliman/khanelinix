#!/usr/bin/env lua

local colors = require("helpers.colors")
local icons = require("helpers.icons")
local power_config = require("helpers.power_config")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

Sbar.add("event", "power_mode_change")

local popup_width = 304
-- One row per mode of the clamshell helper.
local modes = {
	{ id = "awake", key = "Keep Screen On", icon = icons.moon, color = colors.blue, summary = "Screen on" },
	{
		id = "system",
		key = "Keep System Awake",
		icon = icons.activity,
		color = colors.cyan,
		summary = "System awake",
	},
	{ id = "clamshell", key = "Clamshell", icon = icons.power_sf, color = colors.green, summary = "Clamshell on" },
}
local current_states = {}

local power_modes = Sbar.add("item", "power_modes", {
	position = "right",
	updates = true,
	update_freq = 300,
	icon = {
		string = icons.moon,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.default,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.control_icon,
		},
	},
	background = {
		drawing = false,
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	label = {
		drawing = false,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local update_item

local controller = popup.new(power_modes, {
	on_open = function()
		if update_item then
			update_item()
		end
	end,
	on_right_click = function()
		if update_item then
			update_item()
		end
	end,
})

power_modes.summary = controller:add_header("power_modes.summary", popup_width, {
	icon = icons.moon,
	icon_color = colors.blue,
	title = "Power Modes",
	summary = "All off",
	icon_ratio = 0.60,
	on_click = function()
		if update_item then
			update_item()
		end
	end,
	on_right_click = function()
		if update_item then
			update_item()
		end
	end,
})

controller:add_separator("power_modes.rule", popup_width)

for _, mode in ipairs(modes) do
	power_modes[mode.id] = controller:add_kv_row("power_modes." .. mode.id, popup_width, {
		icon = mode.icon,
		key = mode.key,
		key_color = colors.text,
		value = "Off",
		value_color = colors.subtext0,
		left_width = 200,
	})
end

controller:add_width_floor("power_modes.width_floor", popup_width)

local function parse_snapshot(output)
	local states = {}

	for line in string.gmatch(output or "", "[^\n]+") do
		local key, value = string.match(line, "^(%w+)=([%w_-]+)$")
		if key ~= nil and value ~= nil then
			states[key] = value
		end
	end

	return states
end

local function apply_states(states)
	local active = {}
	for _, mode in ipairs(modes) do
		local state = states[mode.id]
		local on = state == "on"
		if on then
			table.insert(active, mode)
		end
		power_modes[mode.id]:set({
			icon = {
				color = on and mode.color or colors.text,
			},
			label = {
				string = on and "On" or state == "waiting" and "Waiting" or "Off",
				color = on and mode.color or colors.subtext0,
			},
		})
	end

	local icon_string = #active > 0 and icons.power_sf or icons.moon
	local icon_color = colors.overlay1
	local summary_text = "All off"
	local summary_color = colors.subtext0

	if #active == 1 then
		icon_color = active[1].color
		summary_text = active[1].summary
		summary_color = active[1].color
	elseif #active > 1 then
		icon_color = colors.peach
		summary_text = #active .. " active"
		summary_color = colors.peach
	end

	power_modes:set({
		icon = {
			string = icon_string,
			color = icon_color,
		},
	})

	power_modes.summary:set({
		icon = {
			string = icon_string .. "  Power Modes",
			color = #active > 0 and icon_color or colors.text,
		},
		label = {
			string = summary_text,
			color = summary_color,
		},
	})
end

local refresh_in_flight = false
local refresh_pending = false

update_item = function()
	if IS_SYSTEM_SLEEPING then
		return
	end
	if refresh_in_flight then
		refresh_pending = true
		return
	end

	refresh_in_flight = true
	Sbar.exec(power_config.clamshell .. " snapshot", function(output)
		refresh_in_flight = false
		if not IS_EMPTY(output) then
			current_states = parse_snapshot(output)
			logger.debug("keep_awake", "state_updated", current_states)
			apply_states(current_states)
		else
			logger.warn("keep_awake", "snapshot_empty", {})
		end

		if refresh_pending then
			refresh_pending = false
			update_item()
		end
	end)
end

local function toggle_mode(mode)
	logger.debug("keep_awake", "toggle_requested", { mode = mode })
	current_states[mode] = (current_states[mode] or "off") == "off" and "on" or "off"
	apply_states(current_states)
	Sbar.exec(power_config.clamshell .. " " .. mode .. " toggle", function(_)
		update_item()
		DELAY(0.5, update_item)
	end)
end

power_modes:subscribe({
	"routine",
	"forced",
	"power_mode_change",
	"system_woke_debounced",
}, function(_)
	update_item()
end)

for _, mode in ipairs(modes) do
	power_modes[mode.id]:subscribe("mouse.clicked", function()
		toggle_mode(mode.id)
	end)
end

update_item()

return power_modes
