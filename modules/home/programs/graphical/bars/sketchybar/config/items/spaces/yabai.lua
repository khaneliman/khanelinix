#!/usr/bin/env lua

local colors = require("helpers.colors")
local app_icons = require("helpers.app_icons")
local settings = require("helpers.settings")
local spaces_utils = require("items.spaces.utils")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local spaces = {}
local selected_spaces = {}
local open_preview_space = nil

for i = 1, 10, 1 do
	local config = spaces_utils.get_space_item_config(tostring(i), false)
	config.associated_space = i

	local space = Sbar.add("space", config)

	spaces[i] = space

	local space_popup = Sbar.add("item", {
		position = "popup." .. space.name,
		padding_left = settings.spacing.compact,
		padding_right = settings.spacing.none,
		background = {
			drawing = true,
			image = {
				corner_radius = settings.dimensions.item_corner_radius,
				scale = settings.dimensions.space_popup_image_scale,
			},
		},
	})

	-- Event handlers
	space:subscribe("space_change", function(env)
		local is_selected = env.SELECTED == "true" or env.SELECTED == true
		selected_spaces[i] = is_selected
		local color = is_selected and colors.white or colors.surface1
		space:set({
			icon = { highlight = env.SELECTED },
			label = { highlight = env.SELECTED },
			background = { border_color = color },
		})
	end)

	space:subscribe("mouse.clicked", function(env)
		local sid = env.SID or tostring(i)
		if env.BUTTON == "other" then
			if open_preview_space == i then
				open_preview_space = nil
				popup.deactivate(space)
				space:set({ popup = { drawing = false } })
			else
				popup.activate(space, function()
					if open_preview_space == i then
						open_preview_space = nil
					end
					space:set({ popup = { drawing = false } })
				end)
				space_popup:set({
					background = {
						image = "space." .. tostring(sid),
					},
				})
				open_preview_space = i
				space:set({ popup = { drawing = true } })
			end
		elseif env.BUTTON == "right" then
			Sbar.exec("yabai -m query --spaces --space " .. tostring(sid), function(info)
				if type(info) == "table" and type(info.windows) == "table" and #info.windows == 0 then
					Sbar.exec("yabai -m space --destroy " .. tostring(sid))
					return
				end
				logger.info("spaces", "space_destroy_blocked_non_empty", { space = tostring(sid) })
				space:set({ background = { border_color = colors.red } })
				DELAY(0.6, function()
					local border = selected_spaces[i] and colors.white or colors.surface1
					space:set({ background = { border_color = border } })
				end)
			end)
		else
			Sbar.exec("yabai -m space --focus " .. tostring(sid))
		end
	end)

	space:subscribe("mouse.exited", function(_)
		if open_preview_space == i then
			open_preview_space = nil
		end
		popup.deactivate(space)
		space:set({ popup = { drawing = false } })
	end)
end

local space_creator = Sbar.add("item", {
	updates = true,
	padding_left = settings.spacing.medium,
	padding_right = settings.spacing.row_gap,
	icon = {
		string = "",
		color = colors.overlay1,
		font = {
			family = settings.nerd_font,
			style = "Regular",
			size = settings.font_sizes.chevron_icon,
		},
	},
	label = { drawing = false },
	associated_display = "active",
})

Sbar.add("event", "windows_on_spaces")

space_creator:subscribe("mouse.clicked", function(_)
	Sbar.exec("yabai -m space --create")
end)

space_creator:subscribe("space_windows_change", function(env)
	-- TODO: figure out animation after https://github.com/FelixKratz/SketchyBar/commit/1a192019c171e9cc7d87069dbd1822b5f25cdc89
	-- Sbar.animate("tanh", 10, function()
	if env and env.INFO then
		spaces_utils.apply_space_windows(spaces[env.INFO.space], env.INFO.apps, app_icons, logger)
	end
	-- end)
end)

space_creator:subscribe({ "windows_on_spaces", "system_woke_debounced" }, function()
	Sbar.trigger("space_windows_change")
end)

Sbar.trigger("space_windows_change")
