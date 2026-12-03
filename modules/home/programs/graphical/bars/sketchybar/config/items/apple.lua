#!/usr/bin/env lua

local icons = require("helpers.icons")
local colors = require("helpers.colors")
local settings = require("helpers.settings")
local logger = require("helpers.logger")

local popup_toggle = "sketchybar --set $NAME popup.drawing=toggle"

local apple = {}

apple.logo = Sbar.add("item", "apple.logo", {
	padding_left = settings.offsets.apple_logo_left,
	padding_right = settings.spacing.large,
	click_script = popup_toggle,
	icon = {
		string = icons.apple,
		font = {
			family = settings.font,
			style = "Black",
			size = 18.0,
		},
		color = colors.green,
	},
	label = {
		drawing = false,
	},
	popup = {
		height = settings.spacing.none,
	},
})

local function add_apple_item(name, icon_string, label_string, click_cmd, is_sf_symbol)
	local item = Sbar.add("item", "apple." .. name, {
		position = "popup." .. apple.logo.name,
		icon = {
			string = icon_string,
			align = "center",
			width = settings.widths.popup_icon,
			padding_left = settings.spacing.medium,
			font = {
				family = is_sf_symbol and settings.font or settings.nerd_font,
				style = "Bold",
				size = settings.font_sizes.control_icon,
			},
		},
		label = {
			string = label_string,
			padding_right = settings.spacing.wide,
		},
		background = {
			color = 0x00000000,
			corner_radius = 6,
			height = settings.dimensions.item_height,
			drawing = true,
		},
	})

	item:subscribe("mouse.entered", function()
		item:set({ background = { color = colors.surface0 } })
	end)

	item:subscribe("mouse.exited", function()
		item:set({ background = { color = 0x00000000 } })
	end)

	item:subscribe("mouse.clicked", function(_)
		logger.debug("apple", "menu_item_clicked", { item = "apple." .. name })
		Sbar.exec(click_cmd)
		apple.logo:set({ popup = { drawing = false } })
	end)

	return item
end

apple.prefs = add_apple_item("prefs", icons.preferences, "Preferences", "open -a 'System Preferences'", true)
apple.activity = add_apple_item("activity", icons.activity, "Activity", "open -a 'Activity Monitor'", true)

apple.divider = Sbar.add("item", "apple.divider", {
	position = "popup." .. apple.logo.name,
	icon = {
		drawing = false,
	},
	label = {
		drawing = false,
	},
	background = {
		color = colors.blue,
		height = settings.dimensions.separator_height,
		drawing = true,
	},
	padding_left = settings.spacing.regular,
	padding_right = settings.spacing.regular,
	width = settings.widths.apple_divider,
})

apple.lock = add_apple_item(
	"lock",
	icons.lock,
	"Lock Screen",
	'osascript -e \'tell application "System Events" to keystroke "q" using {command down,control down}\'',
	true
)
apple.logout = add_apple_item(
	"logout",
	icons.logout,
	"Logout",
	'osascript -e \'tell application "System Events" to keystroke "q" using {command down,shift down}\'',
	false
)
apple.sleep = add_apple_item("sleep", icons.sleep, "Sleep", "osascript -e 'tell app \"System Events\" to sleep'", false)
apple.reboot = add_apple_item(
	"reboot",
	icons.reboot,
	"Reboot",
	"osascript -e 'tell app \"loginwindow\" to «event aevtrrst»'",
	false
)
apple.shutdown = add_apple_item(
	"shutdown",
	icons.power,
	"Shutdown",
	"osascript -e 'tell app \"loginwindow\" to «event aevtrsdn»'",
	false
)
