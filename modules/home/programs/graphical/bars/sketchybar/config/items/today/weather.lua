#!/usr/bin/env lua

local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 340
local max_forecast_days = 2
local max_slots_per_day = 6
local popupVisible = false
local latestForecast = nil
local lastRenderedSignature = nil
local last_fetch_time = 0
local last_fetch_failed = false
local forecast_in_flight = false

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
		padding_left = settings.spacing.large,
		padding_right = settings.offsets.weather_stack_overlap,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
	update_freq = 900,
	position = "right",
	y_offset = settings.offsets.stack_bottom_y,
})

-- Use manage_hover=false and delegate via SETUP_POPUP_HOVER so standalone command tests keep matching enter/leave hooks.
local controller = popup.new(weather.temp, {
	targets = { weather.icon, weather.temp },
	manage_hover = false,
	configure_anchor = false,
	on_right_click = function()
		Sbar.trigger("weather_update")
	end,
})

local function trim(value)
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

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

local function strip_html_bold(line)
	return trim(tostring(line or ""):gsub("</?b>", ""))
end

local function parse_tooltip(forecast)
	local parsed = {
		condition = nil,
		feels_like = nil,
		wind = nil,
		humidity = nil,
		location = nil,
		days = {},
	}
	local current_day = nil
	local seen_day = false

	for _, raw_line in ipairs(STR_SPLIT(forecast.tooltip, "\n")) do
		local line = trim(raw_line)
		if line ~= "" then
			if line:find("<b>", 1, true) then
				local clean = strip_html_bold(line)
				if
					not seen_day
					and not parsed.condition
					and not clean:match("^Today")
					and not clean:match("^Tomorrow")
				then
					parsed.condition = clean
				else
					seen_day = true
					local day_title = clean:match("^([^,]+)") or clean
					current_day = {
						title = day_title,
						high_low = nil,
						slots = {},
					}
					table.insert(parsed.days, current_day)
				end
			elseif line:match("^Feels Like:%s*") then
				parsed.feels_like = trim(line:gsub("^Feels Like:%s*", ""))
			elseif line:match("^Wind:%s*") then
				parsed.wind = trim(line:gsub("^Wind:%s*", ""))
			elseif line:match("^Humidity:%s*") then
				parsed.humidity = trim(line:gsub("^Humidity:%s*", ""))
			elseif line:match("^Location:%s*") then
				local full_loc = trim(line:gsub("^Location:%s*", ""))
				parsed.location = trim(full_loc:match("^([^,]+)") or full_loc)
			elseif current_day ~= nil and (line:find("⬆", 1, true) or line:find("⬇", 1, true)) then
				local high = line:match("⬆%S*%s*(%S+)")
				local low = line:match("⬇%S*%s*(%S+)")
				if high and low then
					current_day.high_low = "↑ " .. high .. "  ↓ " .. low
				elseif high or low then
					current_day.high_low = line
				end
			elseif current_day ~= nil then
				local time, icon, temp, desc = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(.*)$")
				if time then
					local short_desc = trim(desc:match("^([^,]+)") or desc)
					table.insert(current_day.slots, {
						time = time,
						icon = icon,
						temp = temp,
						desc = short_desc,
					})
				end
			end
		end
	end

	return parsed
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

	local info = parse_tooltip(latestForecast)
	local summary_parts = STR_SPLIT(latestForecast.text)
	local glyph = summary_parts[1] or icons.weather
	local current_temp = summary_parts[2] and (summary_parts[2] .. "°") or ""
	local header_title = info.condition or (current_temp ~= "" and ("Weather " .. current_temp) or "Weather")
	local header_summary = (info.location and (info.location .. "  ↗")) or "Open  ↗"

	controller:clear()
	controller:add_header("weather.header", popup_width, {
		icon = glyph,
		icon_color = colors.blue,
		title = header_title,
		summary = header_summary,
		icon_ratio = 0.62,
		on_click = function()
			Sbar.exec("open -a Weather", function() end)
			controller:close()
		end,
		on_right_click = function()
			Sbar.trigger("weather_update")
		end,
	})

	local meta_parts = {}
	if info.feels_like then
		table.insert(meta_parts, "Feels " .. info.feels_like)
	end
	if info.humidity then
		table.insert(meta_parts, "Humidity " .. info.humidity)
	end
	if info.wind then
		table.insert(meta_parts, "Wind " .. info.wind)
	end
	if #meta_parts > 0 then
		local meta_text = table.concat(meta_parts, "  ·  ")
		local meta_row = controller:add_item_row("weather.meta", popup_width, {
			icon = icons.weather,
			icon_color = colors.cyan,
			label = meta_text,
			label_color = colors.subtext0,
			label_size = settings.font_sizes.popup_message,
		})
		meta_row:subscribe("mouse.clicked", function()
			popup.copy_with_feedback(meta_row, header_title .. " (" .. meta_text .. ")", function()
				meta_row:set({
					label = {
						string = meta_text,
						color = colors.subtext0,
					},
				})
			end)
		end)
	end

	controller:add_separator("weather.rule", popup_width)

	local rendered_days = math.min(#info.days, max_forecast_days)
	for day_index = 1, rendered_days do
		local day = info.days[day_index]
		if day_index > 1 then
			controller:add_spacer(controller:next_name("day_spacer"), popup_width, settings.spacing.row_gap)
		end

		controller:add_section_header(controller:next_name("day"), popup_width, {
			title = day.title,
			right_text = day.high_low or "",
			right_color = colors.yellow,
			color = colors.blue,
		})

		local visible_slots = math.min(#day.slots, max_slots_per_day)
		for slot_index = 1, visible_slots do
			local slot = day.slots[slot_index]
			controller:add_kv_row(controller:next_name("slot"), popup_width, {
				key = string.format("%-5s %s", slot.time, slot.icon),
				key_color = colors.subtext0,
				key_size = settings.font_sizes.popup_message,
				value = slot.temp .. "   " .. slot.desc,
				value_color = colors.text,
				value_align = "left",
				value_style = "Medium",
				value_size = settings.font_sizes.popup_message,
				left_width = 86,
				padding_left = settings.spacing.bar_left,
			})
		end
	end

	controller:add_width_floor("weather.width_floor", popup_width)
	logger.debug("weather", "forecast_tooltip_rendered", { days = rendered_days })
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

local function on_hover_enter()
	popupVisible = true
	if latestForecast == nil then
		Sbar.trigger("weather_update")
		return
	end

	render_forecast_tooltip()
end

local function on_hover_exit()
	popupVisible = false
end

SETUP_STANDARD_CLICKS(weather.temp, "weather_update")
SETUP_POPUP_HOVER(weather.temp, on_hover_enter, on_hover_exit)

SETUP_STANDARD_CLICKS(weather.icon, "weather_update")
SETUP_POPUP_HOVER(weather.icon, on_hover_enter, on_hover_exit)
