local colors = require("helpers.colors")
local settings = require("helpers.settings")

local function build_icon_line(apps, app_icons, logger)
	local app_names = {}
	for app, _ in pairs(apps or {}) do
		if app ~= "" and app ~= "None" then
			table.insert(app_names, app)
		end
	end

	table.sort(app_names)

	if #app_names == 0 then
		return ""
	end

	local icon_parts = {}
	for _, app in ipairs(app_names) do
		local lookup = app_icons[app]
		if lookup == nil and logger then
			logger.debug("spaces", "missing_app_icon", { app = app })
		end
		table.insert(icon_parts, (lookup == nil) and app_icons["Default"] or lookup)
	end

	return table.concat(icon_parts, " ")
end

local function chevron_config()
	return {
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
	}
end

return {
	build_icon_line = build_icon_line,
	chevron_config = chevron_config,
	set_selected = function(space, index, selected)
		local focused = selected == true or selected == "true"
		space:set({
			icon = { highlight = focused },
			label = { highlight = focused },
			background = {
				border_color = focused and colors.getWorkspaceColor(index) or colors.surface1,
				border_width = settings.dimensions.bar_border_width,
			},
		})
	end,
	apply_space_windows = function(space, apps, app_icons, logger, precomputed_line)
		if space == nil then
			return ""
		end

		local icon_line = precomputed_line
		if icon_line == nil then
			icon_line = build_icon_line(apps, app_icons, logger)
		end

		local has_apps = icon_line ~= ""
		space:set({
			icon = {
				padding_right = has_apps and settings.spacing.default or settings.spacing.medium,
			},
			label = {
				string = icon_line,
				drawing = has_apps,
			},
		})

		return icon_line
	end,
	get_space_item_config = function(index, glyph)
		local accent = colors.getWorkspaceColor(index)
		return {
			icon = {
				string = glyph or tostring(index),
				padding_left = settings.spacing.medium,
				padding_right = settings.spacing.medium,
				color = colors.subtext0,
				highlight_color = accent,
				font = {
					family = glyph and settings.nerd_font or settings.font,
					style = "Semibold",
					size = settings.font_sizes.default_label,
					features = glyph and settings.nerd_font_features or settings.numeric_font_features,
				},
			},
			padding_left = settings.spacing.tight,
			padding_right = settings.spacing.tight,
			label = {
				drawing = false,
				padding_left = settings.spacing.tight,
				padding_right = settings.spacing.medium,
				color = colors.subtext0,
				highlight_color = accent,
				font = "sketchybar-app-font:Regular:15.0",
				y_offset = settings.offsets.space_label_y,
				background = {
					drawing = false,
				},
			},
			background = {
				drawing = true,
				color = colors.surface0,
				border_color = colors.surface1,
				border_width = settings.dimensions.bar_border_width,
			},
			popup = {
				background = { border_width = settings.spacing.compact },
			},
		}
	end,
	add_creator = function()
		local config = chevron_config()
		config.updates = true
		return Sbar.add("item", "spaces.creator", config)
	end,
}
