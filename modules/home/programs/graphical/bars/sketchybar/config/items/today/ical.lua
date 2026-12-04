#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local icons = require("helpers.icons")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local last_events = nil
local refresh_in_flight = false
local event_limit = settings.calendar.event_limit
local title_width = settings.calendar.title_width
local char_width = settings.calendar.char_width
local min_popup_width = 320
local max_popup_width = 520
local time_column_width = 96
local separator = "|%|"
local separator_arg = "/" .. separator .. "/"

local ical = Sbar.add("item", "ical", {
	icon = {
		align = "center",
		color = colors.blue,
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.none,
		string = icons.ical,
		font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.today_time,
		},
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.large,
		padding_right = settings.spacing.none,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
	position = "right",
	y_offset = settings.offsets.stack_bottom_y,
	update_freq = 900,
})

local calendar_popup = {
	item = ical,
}

local render_loading
local controller = popup.new(ical, {
	targets = { ical },
	on_open = function()
		if last_events == nil and render_loading then
			render_loading()
		end
	end,
	on_right_click = function()
		Sbar.trigger("ical_update")
	end,
})

local function split_lines(value)
	local lines = {}
	for line in (tostring(value or "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
		if line ~= "" then
			table.insert(lines, line)
		end
	end
	return lines
end

local function split_plain(value, sep)
	local parts = {}
	local start = 1

	while true do
		local next_start, next_end = tostring(value or ""):find(sep, start, true)
		if next_start == nil then
			table.insert(parts, tostring(value or ""):sub(start))
			break
		end

		table.insert(parts, tostring(value or ""):sub(start, next_start - 1))
		start = next_end + 1
	end

	return parts
end

local function compact_time_part(value)
	local text = STR_TRIM(value):gsub("^%d%d%d%d%-%d%d%-%d%d%s+", "")
	local hour, minute, suffix = text:match("^(%d?%d):(%d%d)%s*([AP]M)$")

	if hour == nil then
		return text
	end

	local hour_number = tonumber(hour) or 0
	local compact_minute = minute == "00" and "" or ":" .. minute
	return tostring(hour_number) .. compact_minute .. suffix:sub(1, 1):lower()
end

local function compact_datetime(value)
	local text = STR_TRIM(value)
	if text == "" or text:match("^%d%d%d%d%-%d%d%-%d%d$") then
		return "All day"
	end

	local left, right = text:match("^(.-)%s+%-%s+(.*)$")
	if left and right then
		local start_time = compact_time_part(left)
		local end_time = compact_time_part(right)
		local start_suffix = start_time:sub(-1)
		local end_suffix = end_time:sub(-1)

		if (start_suffix == "a" or start_suffix == "p") and start_suffix == end_suffix then
			start_time = start_time:sub(1, -2)
		end

		return start_time .. "-" .. end_time
	end

	if text:match("%d?%d:%d%d%s*[AP]M") then
		return compact_time_part(text)
	end

	return "All day"
end

local function minutes_from_datetime(value)
	local text = STR_TRIM(value):gsub("^%d%d%d%d%-%d%d%-%d%d%s+", "")
	local hour, minute, suffix = text:match("^(%d?%d):(%d%d)%s*([AP]M)")

	if hour == nil then
		return -1
	end

	local hour_number = tonumber(hour) or 0
	if suffix == "PM" and hour_number < 12 then
		hour_number = hour_number + 12
	elseif suffix == "AM" and hour_number == 12 then
		hour_number = 0
	end

	return hour_number * 60 + (tonumber(minute) or 0)
end

local function weekday_label(year, month, day)
	local weekday_names = {
		[0] = "Sat",
		[1] = "Sun",
		[2] = "Mon",
		[3] = "Tue",
		[4] = "Wed",
		[5] = "Thu",
		[6] = "Fri",
	}
	local month_names = {
		"Jan",
		"Feb",
		"Mar",
		"Apr",
		"May",
		"Jun",
		"Jul",
		"Aug",
		"Sep",
		"Oct",
		"Nov",
		"Dec",
	}

	local normalized_year = year
	local normalized_month = month
	if normalized_month < 3 then
		normalized_month = normalized_month + 12
		normalized_year = normalized_year - 1
	end

	local year_of_century = normalized_year % 100
	local zero_based_century = math.floor(normalized_year / 100)
	local weekday = (
		day
		+ math.floor((13 * (normalized_month + 1)) / 5)
		+ year_of_century
		+ math.floor(year_of_century / 4)
		+ math.floor(zero_based_century / 4)
		+ (5 * zero_based_century)
	) % 7

	return weekday_names[weekday] .. " " .. month_names[month] .. " " .. tostring(day)
end

local function date_label(value)
	local year, month, day = tostring(value or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	if year == nil then
		return value
	end

	local parsed_year = tonumber(year)
	local parsed_month = tonumber(month)
	local parsed_day = tonumber(day)
	if parsed_year == nil or parsed_month == nil or parsed_day == nil then
		return value
	end

	local today = os.date("%Y-%m-%d")
	local tomorrow = os.date("%Y-%m-%d", os.time() + 86400)

	if value == today then
		return "Today"
	elseif value == tomorrow then
		return "Tomorrow"
	end

	return weekday_label(parsed_year, parsed_month, parsed_day)
end

local function has_attendees(value)
	local text = tostring(value or "")
	return text:match("@") ~= nil or text:match(",") ~= nil
end

local function is_video_detail(value)
	local lower = tostring(value or ""):lower()
	return lower:find("microsoft teams", 1, true) ~= nil
		or lower:find("teams.microsoft", 1, true) ~= nil
		or lower:find("zoom.us", 1, true) ~= nil
		or lower:find("meet.google", 1, true) ~= nil
		or lower:find("webex", 1, true) ~= nil
end

local function extract_event_metadata(event)
	local badges = {}
	local url = nil

	for _, detail in ipairs(event.details) do
		local text = STR_TRIM(detail)
		local found_url = text:match("(https?://%S+)")
		if found_url ~= nil and url == nil then
			url = found_url
		end

		if is_video_detail(text) then
			table.insert(badges, icons.calendar.video)
		elseif found_url ~= nil then
			table.insert(badges, icons.calendar.link)
		elseif has_attendees(text) then
			table.insert(badges, icons.calendar.attendees)
		elseif text ~= "" then
			table.insert(badges, icons.calendar.location)
		end
	end

	return table.concat(badges, " "), url
end

local function event_label(event)
	local badge, url = extract_event_metadata(event)
	local text = badge == "" and event.title or badge .. "  " .. event.title
	return text, url
end

local function text_length(value)
	local text = tostring(value or "")
	local _, count = text:gsub("[^\128-\191]", "")
	return count
end

local function truncate_to_width(value, label_width)
	local limit = math.floor((label_width - settings.spacing.popup_wide) / char_width)
	return TRUNCATE_TEXT(value, math.min(title_width, math.max(12, limit)))
end

local function rendered_layout(groups)
	local max_label_length = #"No events in next 7 days"
	local rendered = 0

	for _, group in ipairs(groups) do
		if #group.events > 0 and rendered < event_limit then
			max_label_length = math.max(max_label_length, text_length(date_label(group.date)) + 6)

			for _, event in ipairs(group.events) do
				if rendered < event_limit then
					local label_text, url = event_label(event)
					local suffix_len = url and 3 or 0
					max_label_length =
						math.max(max_label_length, math.min(text_length(label_text) + suffix_len, title_width))
					rendered = rendered + 1
				end
			end
		end
	end

	local desired_label_width = math.ceil(max_label_length * char_width) + settings.spacing.popup_wide
	local popup_width = math.min(max_popup_width, math.max(min_popup_width, time_column_width + desired_label_width))

	return {
		popup_width = popup_width,
		label_width = popup_width - time_column_width,
		time_width = time_column_width,
	}
end

local function parse_events(output)
	local groups = {}
	local current_group = nil

	for _, raw_line in ipairs(split_lines(output)) do
		local line = STR_TRIM(raw_line)

		if line ~= "" and line:match("^%-+$") == nil then
			if line:find(separator, 1, true) == nil then
				local section_date = line:match("(%d%d%d%d%-%d%d%-%d%d)")
				if section_date ~= nil then
					current_group = {
						date = section_date,
						events = {},
					}
					table.insert(groups, current_group)
				elseif current_group ~= nil then
					table.insert(current_group.events, {
						title = line,
						datetime = "",
						details = {},
					})
				end
			elseif current_group ~= nil then
				local parts = split_plain(line, separator)
				local title = STR_TRIM(parts[1])
				local datetime = STR_TRIM(parts[2])
				local details = {}

				for index = 3, #parts do
					local detail = STR_TRIM(parts[index])
					if detail ~= "" then
						table.insert(details, detail)
					end
				end

				if title ~= "" then
					table.insert(current_group.events, {
						title = title,
						datetime = datetime,
						details = details,
					})
				end
			end
		end
	end

	for _, group in ipairs(groups) do
		table.sort(group.events, function(left, right)
			local left_minutes = minutes_from_datetime(left.datetime)
			local right_minutes = minutes_from_datetime(right.datetime)

			if left_minutes ~= right_minutes then
				return left_minutes < right_minutes
			end

			return left.title < right.title
		end)
	end

	return groups
end

local function add_calendar_header(popup_width, summary_text)
	controller:add_header(controller:next_name("header"), popup_width, {
		icon = icons.ical,
		icon_color = colors.blue,
		title = "Calendar",
		summary = summary_text,
		icon_ratio = 0.45,
		on_click = function()
			Sbar.exec("open -a Calendar", function() end)
			controller:close()
		end,
		on_right_click = function()
			Sbar.trigger("ical_update")
		end,
	})
	controller:add_separator(controller:next_name("header_rule"), popup_width)
end

render_loading = function()
	local popup_width = min_popup_width
	controller:clear()
	add_calendar_header(popup_width, "Loading…  ↗")
	controller:add_item_row(controller:next_name("loading"), popup_width, {
		icon = icons.loading,
		icon_color = colors.subtext0,
		label = "Checking schedule…",
		label_color = colors.subtext0,
		interactive = false,
	})
	controller:add_width_floor(controller:next_name("width_floor"), popup_width)
end

local function render_message(message, color, summary_text)
	local popup_width = math.max(min_popup_width, settings.widths.today_popup)
	controller:clear()
	add_calendar_header(popup_width, summary_text or "0 upcoming  ↗")
	controller:add_item_row(controller:next_name("message"), popup_width, {
		icon = icons.checkmark,
		icon_color = color or colors.green,
		label = truncate_to_width(message, popup_width - 44),
		label_color = colors.subtext0,
		interactive = false,
	})
	controller:add_width_floor(controller:next_name("width_floor"), popup_width)
end

local function count_summary(groups)
	local today = os.date("%Y-%m-%d")
	local today_count = 0
	local total_count = 0

	for _, group in ipairs(groups) do
		local n = #group.events
		total_count = total_count + n
		if group.date == today then
			today_count = today_count + n
		end
	end

	return today_count, total_count
end

local function render_groups(groups)
	local today_count, total_count = count_summary(groups)
	if total_count == 0 then
		render_message("No events in next 7 days", colors.green, "All clear  ↗")
		return 0, 0
	end

	local layout = rendered_layout(groups)
	local summary = string.format("%d today · %d upcoming  ↗", today_count, total_count)
	local rendered = 0
	local omitted = 0
	local has_rendered_group = false

	controller:clear()
	add_calendar_header(layout.popup_width, summary)

	for _, group in ipairs(groups) do
		if #group.events > 0 then
			if rendered >= event_limit then
				omitted = omitted + #group.events
			else
				if has_rendered_group then
					controller:add_spacer(
						controller:next_name("day_spacer"),
						layout.popup_width,
						settings.spacing.row_gap
					)
				end

				controller:add_section_header(controller:next_name("day"), layout.popup_width, {
					icon = icons.ical,
					title = date_label(group.date),
					right_text = tostring(#group.events),
					color = colors.blue,
				})
				has_rendered_group = true

				for _, event in ipairs(group.events) do
					if rendered >= event_limit then
						omitted = omitted + 1
					else
						local raw_label, event_url = event_label(event)
						local time_str = compact_datetime(event.datetime)
						local suffix = event_url and "  ↗" or ""
						local display_label = truncate_to_width(raw_label, layout.label_width - (#suffix * 7)) .. suffix

						local row = controller:add_kv_row(controller:next_name("event"), layout.popup_width, {
							key = time_str,
							key_color = colors.yellow,
							key_style = "Bold",
							key_size = settings.font_sizes.popup_message,
							value = display_label,
							value_color = colors.text,
							value_align = "left",
							value_style = "Medium",
							value_size = settings.font_sizes.popup_row,
							left_width = layout.time_width,
							padding_left = settings.spacing.bar_left,
						})

						row:subscribe("mouse.clicked", function(env)
							if env and env.BUTTON == "right" then
								local copy_text = event_url or (time_str .. " - " .. event.title)
								popup.copy_with_feedback(row, copy_text, function()
									row:set({
										label = {
											string = display_label,
											color = colors.text,
										},
									})
								end)
								return
							end

							if event_url ~= nil then
								Sbar.exec("open " .. SHELL_QUOTE(event_url), function() end)
							else
								Sbar.exec("open -a Calendar", function() end)
							end
							controller:close()
						end)

						rendered = rendered + 1
					end
				end
			end
		end
	end

	if omitted > 0 then
		controller:add_kv_row(controller:next_name("omitted"), layout.popup_width, {
			key = "",
			value = "+" .. tostring(omitted) .. " more upcoming",
			value_color = colors.subtext0,
			value_align = "left",
			value_size = settings.font_sizes.popup_message,
			left_width = layout.time_width,
			padding_left = settings.spacing.bar_left,
			interactive = false,
		})
	end

	controller:add_width_floor(controller:next_name("width_floor"), layout.popup_width)
	return rendered, omitted
end

function calendar_popup.attach_popup_targets(targets)
	controller:attach_targets(targets)
end

function calendar_popup.set_popup_anchor(anchor)
	if anchor == nil or anchor.name == nil then
		return
	end

	if controller.anchor.name ~= anchor.name then
		last_events = nil
	end
	controller:set_anchor(anchor)
end

local function update_events()
	if IS_SYSTEM_SLEEPING then
		logger.debug("ical", "update_skipped_sleeping", {})
		return
	end

	if refresh_in_flight then
		return
	end

	refresh_in_flight = true

	local command = "icalBuddy -sd -nrd -npn -df '%Y-%m-%d' -tf '%I:%M %p' -b '' -ps "
		.. SHELL_QUOTE(separator_arg)
		.. " -po title,datetime,location,url,notes,attendees"
		.. " -iep title,datetime,location,url,notes,attendees"
		.. " -nnr ' ' -nnc 180 -na 8 eventsToday+7"

	Sbar.exec(command, function(events)
		refresh_in_flight = false
		if events == last_events then
			return
		end

		last_events = events

		if IS_EMPTY(events) then
			render_message("No events in next 7 days", colors.green, "All clear  ↗")
			logger.warn("ical", "empty_events", {})
			return
		end

		if events:match("^%s*error:") then
			render_message(TRUNCATE_TEXT(STR_TRIM(events), title_width), colors.red, "Error  ↗")
			logger.warn("ical", "command_error", { message = STR_TRIM(events) })
			return
		end

		local groups = parse_events(events)
		local rendered, omitted = render_groups(groups)
		logger.info("ical", "events_rendered", { count = rendered, omitted = omitted, groups = #groups })
	end)
end

ical:subscribe({ "routine", "forced", "ical_update", "system_woke_debounced" }, update_events)

return calendar_popup
