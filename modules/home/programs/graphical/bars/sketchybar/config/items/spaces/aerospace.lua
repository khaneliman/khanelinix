#!/usr/bin/env lua
local colors = require("helpers.colors")
local app_icons = require("helpers.app_icons")
local settings = require("helpers.settings")
local spaces_utils = require("items.spaces.utils")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local spaces = {}
local open_preview_space = nil

local function focus_workspace(workspace)
	logger.debug("spaces", "focus_request", { workspace = tostring(workspace) })
	Sbar.exec("aerospace workspace --fail-if-noop " .. workspace .. " >/dev/null 2>&1 || true")
end

for i = 1, 8, 1 do
	local config = spaces_utils.get_space_item_config(tostring(i), false)
	config.position = "left"

	local space = Sbar.add("item", config)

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

	-- Subscribe to aerospace workspace change for focus updates
	space:subscribe("aerospace_workspace_change", function(env)
		local focused_num = tonumber(env.FOCUSED)
		if focused_num == nil then
			logger.warn("spaces", "invalid_workspace_event", { payload = tostring(env.FOCUSED) })
			return
		end
		local is_focused = focused_num == i
		local color = is_focused and colors.white or colors.surface1
		logger.debug("spaces", "workspace_focus_changed", { workspace = i, focused = tostring(is_focused) })

		space:set({
			icon = { highlight = is_focused },
			label = { highlight = is_focused },
			background = { border_color = color },
		})
	end)

	space:subscribe("mouse.clicked", function(env)
		logger.debug("spaces", "space_clicked", { workspace = tostring(i), button = env.BUTTON })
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
						image = "space." .. i,
					},
				})
				open_preview_space = i
				space:set({ popup = { drawing = true } })
			end
		elseif env.BUTTON == "left" then
			focus_workspace(i)
		elseif env.BUTTON == "right" then
			-- TODO: destroy / create?
			-- For right-click, just focus the workspace
			focus_workspace(i)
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

local window_tracker = Sbar.add("item", {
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

local pending_update = false
local update_timer_active = false
local last_workspace_labels = {}

local function do_update()
	Sbar.exec([[aerospace list-windows --all --format '%{workspace}|%{app-name}']], function(result)
		if IS_EMPTY(result) then
			logger.debug("spaces", "no_windows_result", {})
			result = ""
		end
		local workspace_apps = {}
		for i = 1, 8 do
			workspace_apps[tostring(i)] = {}
		end

		if result and result ~= "" then
			for line in result:gmatch("[^\n]+") do
				local workspace, app = line:match("^(.-)|(.*)$")
				if workspace and app and workspace_apps[workspace] and app ~= "" and app ~= "None" then
					workspace_apps[workspace][app] = true
				end
			end
		end

		for workspace_num = 1, 8 do
			local icon_line = spaces_utils.build_icon_line(workspace_apps[tostring(workspace_num)], app_icons, logger)
			if last_workspace_labels[workspace_num] ~= icon_line and spaces[workspace_num] ~= nil then
				last_workspace_labels[workspace_num] = icon_line
				spaces_utils.apply_space_windows(spaces[workspace_num], nil, app_icons, logger, icon_line)
			end
		end

		if pending_update then
			pending_update = false
			Sbar.exec("sleep 0.2", do_update)
		else
			update_timer_active = false
		end
	end)
end

local function update_windows()
	if update_timer_active then
		pending_update = true
		logger.debug("spaces", "window_update_deferred", {})
		return
	end
	update_timer_active = true
	pending_update = false
	logger.debug("spaces", "window_update_start", {})
	do_update()
end

window_tracker:subscribe("aerospace_windows_change", function()
	if IS_SYSTEM_SLEEPING then
		logger.debug("spaces", "window_change_skipped_sleeping", {})
		return
	end
	update_windows()
end)

-- Initial window update
update_windows()

-- Initial focus update
Sbar.exec("aerospace list-workspaces --focused", function(focused_workspace)
	local focused_num = tonumber(focused_workspace)
	if focused_num then
		for i, space in pairs(spaces) do
			local is_focused = focused_num == i
			local color = is_focused and colors.white or colors.surface1
			space:set({
				icon = { highlight = is_focused },
				label = { highlight = is_focused },
				background = { border_color = color },
			})
		end
	else
		logger.warn("spaces", "focused_parse_failed", { payload = tostring(focused_workspace) })
	end
end)
