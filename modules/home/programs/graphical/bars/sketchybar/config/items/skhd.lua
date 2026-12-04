#!/usr/bin/env lua

local colors = require("helpers.colors")
local icons = require("helpers.icons")
local settings = require("helpers.settings")
local popup = require("helpers.popup")

local popup_width = 296
local current_mode = "default"

local mode_styles = {
	default = { icon = "N", title = "Normal", color = colors.blue, drawing = false },
	window = { icon = "W", title = "Window", color = colors.green, drawing = true },
	scripts = { icon = "S", title = "Scripts", color = colors.red, drawing = true },
}

Sbar.add("event", "skhd_mode_change")

local skhd = Sbar.add("item", "skhd", {
	icon = {
		string = "N",
		color = colors.blue,
		padding_left = settings.spacing.large,
		padding_right = settings.spacing.compact,
	},
	background = {
		color = colors.surface0,
		border_color = colors.surface1,
		border_width = settings.dimensions.popup_border_width,
	},
	popup = {
		align = "left",
		height = settings.spacing.none,
	},
	drawing = false,
	position = "left",
})

local controller = popup.new(skhd, {
	align = "left",
})

local header = controller:add_header("skhd.header", popup_width, {
	icon = icons.keyboard,
	icon_color = colors.blue,
	title = "Modal Keymap",
	summary = "Normal",
	icon_ratio = 0.62,
	on_click = function()
		controller:close()
	end,
})

controller:add_separator("skhd.rule", popup_width)

local keybinds = {
	{ name = "skhd.esc", key = "Esc", action = "Normal Mode" },
	{ name = "skhd.cycle", key = "Ctrl+Esc", action = "Switch Layer" },
	{ name = "skhd.focus", key = "Alt+HJKL", action = "Focus Window" },
	{ name = "skhd.warp", key = "Shift+Alt+HJKL", action = "Warp Window" },
	{ name = "skhd.resize", key = "Ctrl+Alt+HJKL", action = "Resize Split" },
	{ name = "skhd.layout", key = "Shift+Alt+Z/C/F", action = "Space Layout" },
}

for _, binding in ipairs(keybinds) do
	controller:add_kv_row(binding.name, popup_width, {
		key = binding.key,
		key_color = colors.blue,
		value = binding.action,
		value_color = colors.text,
		left_width = 136,
		interactive = false,
	})
end

controller:add_separator("skhd.divider", popup_width)

local exit_row = controller:add_item_row("skhd.exit", popup_width, {
	icon = icons.power_sf,
	icon_color = colors.red,
	label = "Exit Modal Layer",
})
exit_row:subscribe("mouse.clicked", function()
	Sbar.exec('skhd -k "escape" >/dev/null 2>&1 || true')
	controller:close()
end)

controller:add_width_floor("skhd.width_floor", popup_width)

skhd:subscribe("skhd_mode_change", function(env)
	local mode = env and env.MODE or "default"
	local style = mode_styles[mode] or mode_styles.default
	current_mode = mode

	skhd:set({
		icon = {
			string = style.icon,
			color = style.color,
		},
		drawing = style.drawing,
	})
	header:set({
		icon = { color = style.color },
		label = { string = style.title, color = style.color },
	})

	if current_mode == "default" and controller.is_open then
		controller:close()
	end
end)

return skhd
