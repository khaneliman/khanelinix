#!/usr/bin/env lua

local icons = require("helpers.icons")
local spaces_utils = require("items.spaces.utils")
local logger = require("helpers.logger")

for i = 1, 10, 1 do
	local config = spaces_utils.get_space_item_config(i, icons.spaces["_" .. i] or icons.spaces.default)
	config.associated_space = i

	local space = Sbar.add("space", "space." .. i, config)

	space:subscribe("space_change", function(env)
		logger.debug("spaces", "space_change", { name = env.NAME, selected = tostring(env.SELECTED) })
		spaces_utils.set_selected(space, i, env.SELECTED)
	end)
	space:subscribe("mouse.clicked", function(env)
		logger.debug("spaces", "space_clicked", { button = env.BUTTON, sid = env.SID })
		if env.BUTTON == "right" then
			Sbar.exec("yabai -m space --destroy " .. env.SID .. " && sketchybar --trigger space_change")
		else
			Sbar.exec("yabai -m space --focus " .. env.SID)
		end
	end)
end

local creator = spaces_utils.add_creator()

creator:subscribe("mouse.clicked", function(_)
	logger.debug("spaces", "space_creator_clicked", {})
	Sbar.exec("yabai -m space --create && sketchybar --trigger space_change")
end)
