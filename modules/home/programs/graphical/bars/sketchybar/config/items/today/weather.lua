#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")

local weather = {}

weather.icon = Sbar.add("item", "weather.icon", {
	icon = {
		align = "center",
		font = {
			family = settings.font,
			size = settings.font_sizes.weather_icon,
		},
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
		string = "",
		width = settings.widths.weather_stack,
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
	},
	position = "right",
	width = settings.widths.weather_stack,
	y_offset = settings.offsets.stack_top_y,
})

weather.temp = Sbar.add("item", "weather.temp", {
	icon = {
		drawing = false,
	},
	label = {
		align = "center",
		font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.today_time,
			features = settings.numeric_font_features,
			typographical_width = true,
		},
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
		string = "",
		width = settings.widths.weather_stack,
	},
	background = {
		padding_left = settings.spacing.row_gap,
		padding_right = settings.offsets.weather_stack_overlap,
	},
	popup = {
		align = "right",
		height = settings.dimensions.popup_height,
	},
	update_freq = 900,
	position = "right",
	width = settings.widths.weather_stack,
	y_offset = settings.offsets.stack_bottom_y,
})

weather.details = Sbar.add("item", "weather.details", {
	icon = {
		background = {
			height = settings.dimensions.rule_height,
			y_offset = settings.offsets.weather_rule_y,
		},
		font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.popup_header,
		},
	},
	background = {
		corner_radius = settings.dimensions.popup_corner_radius,
	},
	drawing = false,
	padding_left = settings.spacing.regular,
	padding_right = settings.spacing.regular,
	click_script = "sketchybar --set $NAME popup.drawing=off",
})

local popupVisible = false
local latestForecast = nil
local lastRenderedSignature = nil
local last_fetch_time = 0
local last_fetch_failed = false
local forecast_in_flight = false

local function forecast_signature(forecast)
	return tostring(forecast.text or "") .. "|" .. tostring(forecast.tooltip or "")
end

local function apply_forecast_summary(forecast)
	logger.debug("weather", "forecast_updated", { text = forecast.text })
	for i, value in ipairs(STR_SPLIT(forecast.text)) do
		if i == 1 then
			weather.icon:set({ icon = { string = value } })
		end
		if i == 2 then
			weather.temp:set({ icon = "", label = { string = value .. "°" } })
		end
	end
end

local function render_forecast_tooltip()
	if latestForecast == nil or IS_EMPTY(latestForecast.tooltip) then
		return
	end

	local signature = forecast_signature(latestForecast)
	if signature == lastRenderedSignature then
		return
	end
	lastRenderedSignature = signature

	CLEAR_POPUP_ITEMS(weather.temp.name)

	local line_count = 0
	weather.event = {}
	for i, line in ipairs(STR_SPLIT(latestForecast.tooltip, "\n")) do
		line_count = line_count + 1
		if string.find(line, "<b>") then
			local replacedString = string.gsub(line, "<b>", "")
			replacedString = string.gsub(replacedString, "</b>", "")

			if i > 1 then
				weather.event.separator = Sbar.add("item", "weather.event.separator_" .. i, {
					icon = {
						string = "─────────────────",
						color = colors.grey,
						align = "center",
						font = {
							size = settings.font_sizes.stats_network_label,
						},
					},
					label = {
						drawing = false,
					},
					background = {
						height = settings.dimensions.separator_height,
					},
					padding_left = settings.spacing.none,
					padding_right = settings.spacing.none,
					position = "popup." .. weather.temp.name,
					click_script = "sketchybar --set $NAME popup.drawing=off",
				})
			end

			weather.event.title = Sbar.add("item", "weather.event.title_" .. i, {
				icon = {
					drawing = true,
					string = replacedString,
					font = {
						style = "Bold",
						size = settings.font_sizes.popup_title,
					},
					color = colors.yellow,
				},
				label = {
					drawing = false,
				},
				position = "popup." .. weather.temp.name,
				click_script = "sketchybar --set $NAME popup.drawing=off",
			})
		elseif string.find(line, "⬆") or string.find(line, "⬇") then
			weather.event[i] = Sbar.add("item", "weather.event." .. i, {
				icon = {
					drawing = false,
				},
				label = {
					string = line,
					drawing = true,
					font = {
						size = settings.font_sizes.popup_row,
						style = "Bold",
					},
				},
				position = "popup." .. weather.temp.name,
				click_script = "sketchybar --set $NAME popup.drawing=off",
			})

			Sbar.add("item", "weather.event.padding_highlow_" .. i, {
				icon = { drawing = false },
				label = { drawing = false },
				background = { height = settings.spacing.medium },
				position = "popup." .. weather.temp.name,
				width = "100%",
			})
		else
			local time, icon, temp, desc = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(.*)$")
			if time then
				local padded_time = string.format("%-5s", time)
				local short_desc = desc:match("^([^,]+)") or desc

				line = padded_time .. " " .. icon .. " " .. temp .. " " .. short_desc
			end

			weather.event[i] = Sbar.add("item", "weather.event." .. i, {
				icon = {
					drawing = false,
				},
				label = {
					string = line,
					drawing = true,
					font = {
						size = settings.font_sizes.popup_message,
					},
				},
				position = "popup." .. weather.temp.name,
				click_script = "sketchybar --set $NAME popup.drawing=off",
			})
		end
	end

	logger.debug("weather", "forecast_tooltip_rendered", { lines = line_count })
end

weather.temp:subscribe({ "routine", "forced", "system_woke_debounced", "wifi_change", "weather_update" }, function(env)
	if IS_SYSTEM_SLEEPING or forecast_in_flight then
		logger.debug("weather", "update_skipped", { sleeping = IS_SYSTEM_SLEEPING, in_flight = forecast_in_flight })
		return
	end

	if
		env
		and env.SENDER == "wifi_change"
		and latestForecast ~= nil
		and not last_fetch_failed
		and (os.time() - last_fetch_time) < 60
	then
		return
	end

	forecast_in_flight = true
	Sbar.exec(
		[[LOCATION=$(jq -ers '
      if length == 1 then .[0].wttr.location else null end
      | if type == "string" then
          if length > 0 and (test("[\u0000-\u001f\u007f]") | not) then .
          else error("weather location must be nonempty and contain no control characters") end
        else error("weather location must be a string") end
    ' "$HOME/weather_config.json") || exit $?
    exec wttrbar --fahrenheit --ampm --location="$LOCATION"]],
		function(forecast)
			forecast_in_flight = false
			if IS_EMPTY(forecast) or IS_EMPTY(forecast.text) then
				last_fetch_failed = true
				logger.warn("weather", "empty_forecast", {})
				return
			end

			last_fetch_failed = false
			last_fetch_time = os.time()
			local signature = forecast_signature(forecast)
			latestForecast = forecast
			apply_forecast_summary(forecast)
			if popupVisible and signature ~= lastRenderedSignature then
				render_forecast_tooltip()
			end
		end
	)
end)

SETUP_STANDARD_CLICKS(weather.temp, "weather_update")
SETUP_POPUP_HOVER(weather.temp, function()
	popupVisible = true
	if latestForecast == nil then
		Sbar.trigger("weather_update")
		return
	end

	render_forecast_tooltip()
end, function()
	popupVisible = false
end)

SETUP_STANDARD_CLICKS(weather.icon, "weather_update")
