#!/usr/bin/env lua

local colors = require("helpers.colors")
local icons = require("helpers.icons")
local power_config = require("helpers.power_config")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

Sbar.add("event", "power_mode_change")

local popup_width = 304
local current_states = {
	awake = false,
	clamshell = false,
}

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

power_modes.awake = controller:add_kv_row("power_modes.awake", popup_width, {
	icon = icons.moon,
	key = "Keep Awake",
	key_color = colors.text,
	value = "Off",
	value_color = colors.subtext0,
	left_width = 180,
})

power_modes.clamshell = controller:add_kv_row("power_modes.clamshell", popup_width, {
	icon = icons.power_sf,
	key = "Clamshell",
	key_color = colors.text,
	value = "Off",
	value_color = colors.subtext0,
	left_width = 180,
})

controller:add_width_floor("power_modes.width_floor", popup_width)

local function parse_snapshot(output)
	local states = {
		awake = false,
		clamshell = false,
	}

	for line in string.gmatch(output or "", "[^\n]+") do
		local key, value = string.match(line, "^(%w+)=([%w_-]+)$")
		if key ~= nil and value ~= nil then
			states[key] = value == "on"
		end
	end

	return states
end

local function apply_states(states)
	local active_count = 0
	if states.awake then
		active_count = active_count + 1
	end
	if states.clamshell then
		active_count = active_count + 1
	end

	local icon_string = active_count > 0 and icons.power_sf or icons.moon
	local icon_color = colors.overlay1
	local summary_text = "All off"
	local summary_color = colors.subtext0

	if states.awake and states.clamshell then
		icon_color = colors.peach
		summary_text = "2 active"
		summary_color = colors.peach
	elseif states.clamshell then
		icon_color = colors.green
		summary_text = "Clamshell on"
		summary_color = colors.green
	elseif states.awake then
		icon_color = colors.blue
		summary_text = "Awake on"
		summary_color = colors.blue
	end

	power_modes:set({
		icon = {
			string = icon_string,
			color = icon_color,
		},
	})

	power_modes.summary:set({
		icon = {
			string = (active_count > 0 and icons.power_sf or icons.moon) .. "  Power Modes",
			color = active_count > 0 and icon_color or colors.text,
		},
		label = {
			string = summary_text,
			color = summary_color,
		},
	})

	power_modes.awake:set({
		icon = {
			color = states.awake and colors.blue or colors.text,
		},
		label = {
			string = states.awake and "On" or "Off",
			color = states.awake and colors.blue or colors.subtext0,
		},
	})

	power_modes.clamshell:set({
		icon = {
			color = states.clamshell and colors.green or colors.text,
		},
		label = {
			string = states.clamshell and "On" or "Off",
			color = states.clamshell and colors.green or colors.subtext0,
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
			logger.debug("keep_awake", "state_updated", {
				awake = current_states.awake,
				clamshell = current_states.clamshell,
			})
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
	current_states[mode] = not current_states[mode]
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

power_modes.awake:subscribe("mouse.clicked", function()
	toggle_mode("awake")
end)

power_modes.clamshell:subscribe("mouse.clicked", function()
	toggle_mode("clamshell")
end)

update_item()

return power_modes
