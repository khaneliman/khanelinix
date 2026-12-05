#!/usr/bin/env lua
local settings = require("helpers.settings")
local icons = require("helpers.icons")
local colors = require("helpers.colors")
local wm_config = require("helpers.wm_config")
local app_icons = require("helpers.app_icons")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 252
local yabai_item = nil

local function resolve_app_icon(window_name)
	local glyph = app_icons[window_name] or app_icons["Default"] or ":default:"
	local is_app_font = tostring(glyph):match("^:.*:$") ~= nil
	return glyph, is_app_font
end

local front_app

local function apply_front_app_name(window_name)
	if type(window_name) ~= "string" or window_name == "" then
		return
	end

	window_name = window_name:gsub("^%.(.*)%-wrapped$", "%1")
	window_name = window_name:gsub("^%.(.*)%-old$", "%1")

	local window_rewrite_map = {
		["firefox-devedition"] = "Firefox Developer Edition",
		["vesktop"] = "Vesktop",
		["wezterm-gui"] = "WezTerm",
	}

	if window_rewrite_map[window_name] then
		window_name = window_rewrite_map[window_name]
	end

	local glyph, is_app_font = resolve_app_icon(window_name)
	front_app:set({
		icon = {
			drawing = true,
			string = glyph,
			font = is_app_font and "sketchybar-app-font:Regular:15.0" or {
				family = settings.nerd_font,
				style = "Regular",
				size = settings.font_sizes.control_icon,
			},
		},
		label = {
			string = window_name,
		},
	})
end

local schedule_yabai_update

if wm_config.use_yabai then
	local yabai = Sbar.add("item", "yabai", {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
		icon = {
			color = colors.peach,
			font = {
				family = settings.font,
				size = settings.font_sizes.stats_large_icon,
				style = "Bold",
			},
			width = settings.widths.yabai_icon,
			string = icons.yabai.grid,
		},
		label = { drawing = false },
		popup = {
			align = "left",
			height = settings.spacing.none,
		},
	})
	yabai_item = yabai

	local is_sleeping = false
	local update_yabai_icon = false
	local last_border_color = nil

	local function set_active_border_color(color)
		if last_border_color == color then
			return
		end

		last_border_color = color
		Sbar.exec("borders active_color=" .. COLOR_TO_HEX(color))
	end

	local function finish_yabai_update(icon_string, icon_color, label_string, label_drawing, border_color)
		yabai:set({
			icon = {
				string = icon_string,
				color = icon_color,
			},
			label = {
				string = label_string or "",
				drawing = label_drawing == true,
			},
		})

		set_active_border_color(border_color)
		update_yabai_icon = false
	end

	local function do_yabai_update()
		if is_sleeping then
			update_yabai_icon = false
			return
		end

		Sbar.exec("yabai -m query --windows --window", function(window)
			if type(window) ~= "table" then
				logger.warn("front_app", "query_failed", { payload = tostring(window) })
				update_yabai_icon = false
				return
			end

			if type(window.app) == "string" and window.app ~= "" then
				apply_front_app_name(window.app)
			end

			local stackIndex = tonumber(window["stack-index"])
			local isFloating = window["is-floating"]

			if stackIndex and stackIndex > 0 then
				Sbar.exec("yabai -m query --windows --window stack.last", function(lastWindow)
					if type(lastWindow) ~= "table" then
						logger.warn("front_app", "stack_query_failed", { payload = tostring(lastWindow) })
						update_yabai_icon = false
						return
					end
					local lastStackIndex = tonumber(lastWindow["stack-index"]) or stackIndex

					finish_yabai_update(
						icons.yabai.stack,
						colors.red,
						string.format("[%s/%s]", stackIndex, lastStackIndex),
						true,
						colors.red
					)
				end)
			else
				local icon_string = icons.yabai.grid
				local icon_color = colors.peach

				if isFloating == true then
					icon_string = icons.yabai.float
					icon_color = colors.maroon
				elseif window["has-fullscreen-zoom"] == true then
					icon_string = icons.yabai.fullscreen_zoom
					icon_color = colors.green
				elseif window["has-parent-zoom"] == true then
					icon_string = icons.yabai.parent_zoom
					icon_color = colors.blue
				end

				finish_yabai_update(icon_string, icon_color, "", false, colors.blue)
			end
		end)
	end

	schedule_yabai_update = function(delay_seconds)
		if is_sleeping or update_yabai_icon then
			return
		end

		update_yabai_icon = true
		DELAY(delay_seconds, do_yabai_update)
	end

	local function cycle_space_layout()
		Sbar.exec("yabai -m query --spaces --space", function(space)
			local current_type = type(space) == "table" and space.type or "bsp"
			local next_layout = "bsp"
			if current_type == "bsp" then
				next_layout = "stack"
			elseif current_type == "stack" then
				next_layout = "float"
			end
			Sbar.exec("yabai -m space --layout " .. next_layout, function()
				schedule_yabai_update(0.1)
			end)
		end)
	end

	local controller
	controller = popup.new(yabai, {
		align = "left",
		on_right_click = function()
			cycle_space_layout()
		end,
	})

	controller:add_header("yabai.header", popup_width, {
		icon = icons.yabai.grid,
		icon_color = colors.peach,
		title = "Window Layout",
		summary = "Cycle  ↻",
		icon_ratio = 0.62,
		on_click = function()
			cycle_space_layout()
		end,
		on_right_click = function()
			cycle_space_layout()
		end,
	})

	controller:add_separator("yabai.rule", popup_width)

	local layout_actions = {
		{
			name = "yabai.bsp",
			icon = icons.yabai.grid,
			color = colors.peach,
			label = "BSP Tiling",
			command = "yabai -m space --layout bsp",
		},
		{
			name = "yabai.stack",
			icon = icons.yabai.stack,
			color = colors.red,
			label = "Stack Layout",
			command = "yabai -m space --layout stack",
		},
		{
			name = "yabai.float",
			icon = icons.yabai.float,
			color = colors.maroon,
			label = "Float Space",
			command = "yabai -m space --layout float",
		},
		{
			name = "yabai.balance",
			icon = icons.yabai.parent_zoom,
			color = colors.blue,
			label = "Balance Splits",
			command = "yabai -m space --balance",
		},
	}

	for _, action in ipairs(layout_actions) do
		local row = controller:add_item_row(action.name, popup_width, {
			icon = action.icon,
			icon_color = action.color,
			label = action.label,
		})
		row:subscribe("mouse.clicked", function()
			Sbar.exec(action.command, function()
				schedule_yabai_update(0.1)
			end)
			controller:close()
		end)
	end

	controller:add_width_floor("yabai.width_floor", popup_width)

	yabai:subscribe({ "window_focus", "space_change" }, function(env)
		logger.debug("front_app", tostring(env and env.SENDER or "window_focus"), {})
		schedule_yabai_update(0.1)
	end)

	yabai:subscribe("system_will_sleep", function()
		logger.debug("front_app", "system_will_sleep", {})
		is_sleeping = true
	end)

	yabai:subscribe("system_woke", function()
		is_sleeping = false
		logger.debug("front_app", "system_woke", {})
	end)

	yabai:subscribe("system_woke_debounced", function()
		logger.debug("front_app", "system_woke_debounced", {})
		schedule_yabai_update(0)
	end)
end

front_app = Sbar.add("item", "front_app", {
	icon = {
		drawing = false,
		color = colors.blue,
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.compact,
		font = "sketchybar-app-font:Regular:15.0",
	},
	background = {
		padding_left = settings.spacing.none,
	},
	display = "active",
	label = {
		color = colors.text,
		font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.front_app,
		},
	},
})

if schedule_yabai_update then
	schedule_yabai_update(0)
end

front_app:subscribe("front_app_switched", function(env)
	if IS_SYSTEM_SLEEPING then
		return
	end
	local window_name = env.INFO
	logger.debug("front_app", "front_app_switched", { window = tostring(window_name) })
	apply_front_app_name(window_name)
end)

return {
	yabai = yabai_item,
	front_app = front_app,
}
