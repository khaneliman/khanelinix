#!/usr/bin/env lua

local icons = require("helpers.icons")
local colors = require("helpers.colors")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 224
local apple = {}

apple.logo = Sbar.add("item", "apple.logo", {
	padding_left = settings.offsets.apple_logo_left,
	padding_right = settings.spacing.large,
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
		align = "left",
		height = settings.spacing.none,
	},
})

local controller = popup.new(apple.logo, {
	align = "left",
	configure_anchor = false,
})

apple.header = controller:add_header("apple.header", popup_width, {
	icon = icons.apple,
	icon_color = colors.green,
	title = "System",
	summary = "macOS",
	icon_ratio = 0.62,
	interactive = false,
})

controller:add_separator("apple.header_rule", popup_width)

local function add_apple_item(name, icon_string, label_string, click_cmd, is_sf_symbol, icon_color)
	local item = controller:add_item_row("apple." .. name, popup_width, {
		icon = icon_string,
		icon_color = icon_color or colors.blue,
		icon_font_family = is_sf_symbol and settings.font or settings.nerd_font,
		icon_size = is_sf_symbol and settings.font_sizes.popup_row or settings.font_sizes.control_icon,
		label = label_string,
	})

	item:subscribe("mouse.clicked", function(_)
		logger.debug("apple", "menu_item_clicked", { item = "apple." .. name })
		Sbar.exec(click_cmd)
		controller:close()
	end)

	return item
end

apple.prefs = add_apple_item("prefs", icons.preferences, "System Settings", "open -a 'System Settings'", true)
apple.activity = add_apple_item("activity", icons.activity, "Activity Monitor", "open -a 'Activity Monitor'", true)

apple.divider = controller:add_separator("apple.divider", popup_width)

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
apple.sleep = add_apple_item("sleep", icons.moon, "Sleep", "osascript -e 'tell app \"System Events\" to sleep'", true)
apple.reboot = add_apple_item(
	"reboot",
	icons.restart_sf,
	"Restart",
	"osascript -e 'tell app \"loginwindow\" to «event aevtrrst»'",
	true,
	colors.yellow
)
apple.shutdown = add_apple_item(
	"shutdown",
	icons.power_sf,
	"Shut Down",
	"osascript -e 'tell app \"loginwindow\" to «event aevtrsdn»'",
	true,
	colors.red
)

controller:add_width_floor("apple.width_floor", popup_width)

return apple
