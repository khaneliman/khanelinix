local settings = require("helpers.settings")

return function(name, glyph, accent, update_freq)
	return Sbar.add("item", name, {
		position = "right",
		update_freq = update_freq,
		background = {
			padding_left = settings.spacing.row_gap,
			padding_right = settings.spacing.none,
		},
		icon = {
			string = glyph,
			color = accent,
			font = {
				family = settings.font,
				style = "Semibold",
				size = settings.font_sizes.stats_icon,
			},
		},
		label = {
			align = "right",
			width = settings.widths.percent_label,
			padding_left = settings.spacing.tight,
			padding_right = settings.spacing.none,
			font = {
				size = settings.font_sizes.stats_label,
				features = settings.numeric_font_features,
				typographical_width = true,
			},
		},
	})
end
