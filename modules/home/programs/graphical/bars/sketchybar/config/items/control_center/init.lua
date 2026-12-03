#!/usr/bin/env lua

local colors = require("helpers.colors")
local settings = require("helpers.settings")
local power_config = require("helpers.power_config")

-- require order determines ui order on bar
local keep_awake = nil
if power_config.use_closed_lid_awake then
	keep_awake = require("items.control_center.keep_awake")
end
local battery = require("items.control_center.battery")
local wifi = require("items.control_center.wifi")
local bluetooth = require("items.control_center.bluetooth")
local brew = require("items.control_center.brew")
local github = require("items.control_center.github")
local volume = require("items.control_center.volume")

local items = {
	battery.name,
	wifi.name,
	bluetooth.name,
	brew.name,
	github.name,
	volume.icon.name,
}

if keep_awake then
	table.insert(items, 1, keep_awake.name)
elseif battery.set then
	battery:set({
		background = {
			padding_right = settings.spacing.row_gap,
		},
	})
end

Sbar.add("bracket", items, {
	background = {
		color = colors.surface0,
		border_color = colors.surface1,
		border_width = settings.dimensions.popup_border_width,
		padding_left = settings.spacing.compact,
		padding_right = settings.spacing.large,
	},
})
