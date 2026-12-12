#!/usr/bin/env lua

local colors = require("helpers.colors")
local settings = require("helpers.settings")
local codexbar_config = require("helpers.codexbar_config")
local power_config = require("helpers.power_config")
local tailscale_config = require("helpers.tailscale_config")

-- require order determines ui order on bar
local keep_awake = nil
if power_config.use_closed_lid_awake then
	keep_awake = require("items.control_center.keep_awake")
end
local battery = require("items.control_center.battery")
local wifi = require("items.control_center.wifi")
local tailscale = nil
if tailscale_config.enabled then
	tailscale = require("items.control_center.tailscale")
end
local bluetooth = require("items.control_center.bluetooth")
local brew = require("items.control_center.brew")
local github = require("items.control_center.github")
local codexbar = codexbar_config.command and require("items.control_center.codexbar")
local volume = require("items.control_center.volume")

local items = {
	battery.name,
	wifi.name,
}

if tailscale then
	table.insert(items, tailscale.name)
end

table.insert(items, bluetooth.name)
table.insert(items, brew.name)
table.insert(items, github.name)
if codexbar then
	table.insert(items, codexbar.name)
end
table.insert(items, volume.icon.name)

if keep_awake then
	table.insert(items, 1, keep_awake.name)
end

local rightmost = keep_awake or battery
if rightmost.set then
	rightmost:set({
		background = {
			padding_right = settings.spacing.row_gap,
		},
	})
end

if volume.icon.set then
	volume.icon:set({
		background = {
			padding_left = settings.spacing.row_gap + settings.spacing.default,
		},
	})
end

Sbar.add("bracket", items, {
	background = {
		color = colors.surface0,
		border_color = colors.surface1,
		border_width = settings.dimensions.bar_border_width,
		padding_left = settings.spacing.compact,
		padding_right = settings.spacing.large,
	},
})
