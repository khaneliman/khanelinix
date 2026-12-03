#!/usr/bin/env lua

local colors = require("helpers.colors")
local settings = require("helpers.settings")
local logger = require("helpers.logger")

local separator_right = Sbar.add("item", "separator_right", {
	background = {
		padding_left = settings.spacing.medium,
		padding_right = settings.spacing.medium,
	},
	label = {
		drawing = false,
	},
	icon = {
		string = "",
		color = colors.overlay1,
		font = {
			family = settings.nerd_font,
			style = "Regular",
			size = settings.font_sizes.chevron_icon,
		},
	},
	position = "right",
})

separator_right:subscribe("mouse.clicked", function()
	logger.debug("stats", "toggle_stats_requested", {})
	Sbar.trigger("toggle_stats")
end)

return separator_right
