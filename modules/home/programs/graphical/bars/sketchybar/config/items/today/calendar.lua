#!/usr/bin/env lua
local colors = require("helpers.colors")
local settings = require("helpers.settings")
local logger = require("helpers.logger")

local today = {}

today.cal = Sbar.add("item", "date", {
	icon = {
		align = "right",
		color = colors.subtext0,
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
		font = {
			family = settings.font,
			style = "Medium",
			size = settings.font_sizes.today_date,
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		width = settings.widths.date_label,
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
	},
	position = "right",
	update_freq = 60,
	width = settings.widths.date_label,
	y_offset = settings.offsets.stack_top_y,
})

today.clock = Sbar.add("item", "clock", {
	icon = {
		align = "right",
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.today_time,
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		width = settings.widths.time_label,
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.compact,
		padding_right = settings.offsets.clock_background_overlap,
	},
	popup = {
		align = "right",
		height = settings.dimensions.popup_height,
	},
	position = "right",
	update_freq = 1,
	y_offset = settings.offsets.stack_bottom_y,
})

local function date_update()
	if IS_SYSTEM_SLEEPING then
		logger.debug("today", "date_update_skipped_sleeping", {})
		return
	end
	local date = os.date("%a %d %b")
	today.cal:set({ icon = date })
end

local function clock_update()
	if IS_SYSTEM_SLEEPING then
		logger.debug("today", "clock_update_skipped_sleeping", {})
		return
	end
	local time = os.date("%I:%M:%S %p")
	today.clock:set({ icon = time })
end

today.cal:subscribe({ "forced", "routine", "system_woke" }, date_update)
today.clock:subscribe({ "forced", "routine", "system_woke" }, clock_update)

return today
