#!/usr/bin/env lua
local utf8 = require("utf8")
local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local click_refresh_debounce_seconds = 2
local hover_refresh_cooldown_seconds = 15
local popup_close_grace_seconds = 0.2
local estimated_char_width = 7.0

local repo_header_icon_left = settings.spacing.wide + settings.spacing.tight
local repo_header_icon_gap = settings.spacing.row_gap
local row_icon_indent = settings.spacing.bar_left
local row_icon_slot = settings.widths.popup_icon
local row_icon_gap = settings.spacing.tight
-- SketchyBar treats icon.width as total box width (including padding_left/right).
local row_icon_box_width = row_icon_indent + row_icon_slot + row_icon_gap
local row_chrome_width = row_icon_box_width + settings.spacing.tight + settings.spacing.wide
local row_width_allowance = row_chrome_width + settings.spacing.row_gap
local header_chrome_width = (settings.spacing.wide * 2) + (settings.spacing.compact * 2)
local max_row_chars = math.floor((settings.widths.github_popup_max - row_width_allowance) / estimated_char_width)

local github
local cached_notifications = {}
local expanded_repos = {}
local read_threads = {}
local known_thread_keys = {}
local current_page = 1
local last_fetch_time = 0
local last_fetch_failed = false
local last_rendered_signature = nil
local refresh_in_flight = false
local refresh_pending = false
local popup_index = 0
local click_refresh_generation = 0
local popup_hovered = false
local popup_pinned = false
local popup_hover_generation = 0

local subject_styles = {
	PullRequest = { icon = icons.git.pull_request, color = colors.mauve or colors.blue },
	Issue = { icon = icons.git.issue, color = colors.green },
	Release = { icon = icons.git.release, color = colors.cyan or colors.blue },
	Discussion = { icon = icons.git.discussion, color = colors.yellow },
	Commit = { icon = icons.git.commit, color = colors.peach },
	SecurityAlert = { icon = icons.git.alert, color = colors.red },
	RepositoryVulnerabilityAlert = { icon = icons.git.alert, color = colors.red },
	CheckSuite = { icon = icons.git.check, color = colors.peach },
	WorkflowRun = { icon = icons.git.check, color = colors.peach },
}

local reason_labels = {
	review_requested = "review",
	mention = "@mention",
	team_mention = "@mention",
	assign = "assigned",
	security_alert = "security",
	ci_activity = "ci",
}

local url_matchers = {
	{
		pattern = "/issues/(%d+)$",
		build = function(repo_url, issue_number)
			return repo_url .. "/issues/" .. issue_number
		end,
	},
	{
		pattern = "/pulls/(%d+)$",
		build = function(repo_url, pull_number)
			return repo_url .. "/pull/" .. pull_number
		end,
	},
	{
		pattern = "/discussions/(%d+)$",
		build = function(repo_url, discussion_number)
			return repo_url .. "/discussions/" .. discussion_number
		end,
	},
	{
		pattern = "/commits/([%w]+)$",
		build = function(repo_url, commit_sha)
			return repo_url .. "/commit/" .. commit_sha
		end,
	},
	{
		pattern = "/releases/(%d+)$",
		build = function(repo_url)
			return repo_url .. "/releases"
		end,
	},
	{
		pattern = "/releases/tags/(.+)$",
		build = function(repo_url, tag_name)
			return repo_url .. "/releases/tag/" .. tag_name
		end,
	},
	{
		pattern = "/actions/runs/(%d+)$",
		build = function(repo_url, run_id)
			return repo_url .. "/actions/runs/" .. run_id
		end,
	},
}

local function utf8_length(value)
	local text = tostring(value or "")
	local count = utf8.len(text)
	if count ~= nil then
		return count
	end
	local _, fallback = text:gsub("[^\128-\191]", "")
	return fallback
end

local function truncate_text(value, max_length)
	if type(TRUNCATE_TEXT) == "function" then
		return TRUNCATE_TEXT(value, max_length)
	end
	if value == nil then
		return ""
	end

	local text = tostring(value)
	local limit = tonumber(max_length)
	local characters = utf8.len(text)
	if limit == nil or limit <= 0 or (characters or #text) <= limit then
		return text
	end

	if limit == 1 then
		return "…"
	end

	local boundary = characters and utf8.offset(text, limit) or limit
	return text:sub(1, (boundary or limit) - 1) .. "…"
end

local function url_encode(value)
	return (
		tostring(value or ""):gsub("([^%w%-_%.~])", function(char)
			return string.format("%%%02X", string.byte(char))
		end)
	)
end

local function next_popup_name(kind)
	popup_index = popup_index + 1
	return "github." .. kind .. "." .. tostring(popup_index)
end

local function notification_repo_name(notification)
	local repository = notification and notification.repository or nil
	if repository == nil then
		return "Unknown"
	end

	if IS_EMPTY(repository.full_name) == false then
		return tostring(repository.full_name)
	end

	local owner = repository.owner and repository.owner.login or nil
	local name = repository.name
	if IS_EMPTY(owner) == false and IS_EMPTY(name) == false then
		return tostring(owner) .. "/" .. tostring(name)
	end

	if IS_EMPTY(name) == false then
		return tostring(name)
	end

	return "Unknown"
end

local function short_repo_name(repo_label)
	local text = tostring(repo_label or "Unknown")
	return text:match("/([^/]+)$") or text
end

local function collect_sorted_notifications(raw_notifications)
	local sorted_notifications = {}
	if type(raw_notifications) ~= "table" then
		return sorted_notifications
	end
	for _, notification in pairs(raw_notifications or {}) do
		if type(notification) == "table" then
			table.insert(sorted_notifications, notification)
		end
	end

	table.sort(sorted_notifications, function(left, right)
		local left_repo = string.lower(notification_repo_name(left))
		local right_repo = string.lower(notification_repo_name(right))
		if left_repo ~= right_repo then
			return left_repo < right_repo
		end

		local left_updated_at = tostring(left.updated_at or "")
		local right_updated_at = tostring(right.updated_at or "")
		if left_updated_at ~= right_updated_at then
			return left_updated_at > right_updated_at
		end

		local left_title = tostring((left.subject and left.subject.title) or "")
		local right_title = tostring((right.subject and right.subject.title) or "")
		return left_title < right_title
	end)

	return sorted_notifications
end

local function notification_thread_id(notification)
	local candidate_ids = {
		notification and notification.id or nil,
		notification and notification.thread_id or nil,
	}
	for _, candidate in ipairs(candidate_ids) do
		if IS_EMPTY(candidate) == false then
			return tostring(candidate)
		end
	end

	return nil
end

local function notification_read_key(notification)
	return notification_thread_id(notification) or notification
end

local function notification_signature(sorted_notifications)
	local parts = { tostring(#sorted_notifications) }
	for _, notification in ipairs(sorted_notifications) do
		table.insert(parts, notification_thread_id(notification) or "")
		table.insert(parts, tostring(notification.updated_at or ""))
	end
	return table.concat(parts, "|")
end

local function notification_mark_read_command(notification)
	local thread_id = notification_thread_id(notification)
	if thread_id == nil or thread_id == "" or thread_id:match("^[%w_%-]+$") == nil then
		logger.warn("github", "missing_thread_id", {
			subject_type = tostring((notification and notification.subject and notification.subject.type) or "unknown"),
		})
		return nil
	end

	return "gh api --method PATCH notifications/threads/" .. thread_id .. " >/dev/null 2>&1"
end

local function schedule_debounced_refresh()
	click_refresh_generation = click_refresh_generation + 1
	local generation = click_refresh_generation
	DELAY(click_refresh_debounce_seconds, function()
		if generation == click_refresh_generation then
			Sbar.trigger("github_update")
		end
	end)
end

local function notification_click_script(notification, url)
	local open_script = "open " .. SHELL_QUOTE(url)
	local mark_script = notification_mark_read_command(notification)
	if mark_script == nil then
		return open_script
	end

	return mark_script .. "; " .. open_script
end

local function mark_repo_read_command(repo_label)
	-- Validate owner/repo format before interpolating into the shell API path.
	if IS_EMPTY(repo_label) or repo_label == "Unknown" or repo_label:match("^[%w%._%-]+/[%w%._%-]+$") == nil then
		return nil
	end

	return "gh api --method PUT repos/" .. repo_label .. "/notifications >/dev/null 2>&1"
end

local function repo_notifications_url(repo_label)
	return "https://github.com/notifications?query=" .. url_encode("repo:" .. repo_label)
end

local function notification_click_url(notification)
	local subject = notification and notification.subject or {}
	local repository = notification and notification.repository or {}
	local repo_url = repository.html_url
	if IS_EMPTY(repo_url) then
		local repo_name = notification_repo_name(notification)
		if repo_name ~= "Unknown" then
			repo_url = "https://github.com/" .. repo_name
		end
	end

	local subject_url = tostring(subject.url or ""):gsub("^'", ""):gsub("'$", "")
	if IS_EMPTY(subject_url) == false and IS_EMPTY(repo_url) == false then
		for _, matcher in ipairs(url_matchers) do
			local captured = subject_url:match(matcher.pattern)
			if captured ~= nil then
				return matcher.build(repo_url, captured)
			end
		end
	end

	if IS_EMPTY(repo_url) == false then
		return repo_url
	end

	return "https://github.com/notifications"
end

local function parse_iso8601_utc(timestamp)
	local year, month, day, hour, minute, second =
		tostring(timestamp or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)Z$")
	if year == nil then
		return nil
	end

	local y = tonumber(year)
	local m = tonumber(month)
	local d = tonumber(day)
	local hh = tonumber(hour)
	local mm = tonumber(minute)
	local ss = tonumber(second)
	if y == nil or m == nil or d == nil or hh == nil or mm == nil or ss == nil then
		return nil
	end

	-- Civil date to Unix epoch days so Z timestamps avoid local timezone/DST drift.
	if m <= 2 then
		y = y - 1
	end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	local days = era * 146097 + doe - 719468
	return ((days * 24 + hh) * 60 + mm) * 60 + ss
end

local function format_relative_age(timestamp)
	local parsed = parse_iso8601_utc(timestamp)
	if parsed == nil then
		return nil
	end

	local diff = math.max(0, os.time() - parsed)
	local minutes = math.floor(diff / 60)
	if minutes < 60 then
		return tostring(math.max(1, minutes)) .. "m"
	end

	local hours = math.floor(minutes / 60)
	if hours < 24 then
		return tostring(hours) .. "h"
	end

	local days = math.floor(hours / 24)
	if days < 14 then
		return tostring(days) .. "d"
	end

	if days < 30 then
		return tostring(math.floor(days / 7)) .. "w"
	end

	return tostring(math.max(1, math.floor(days / 30))) .. "mo"
end

local function format_notification_label(notification)
	local subject = notification and notification.subject or {}
	local raw_title = IS_EMPTY(subject.title) and "Notification" or tostring(subject.title)

	local meta_parts = {}
	local reason = reason_labels[notification and notification.reason]
	if reason ~= nil then
		table.insert(meta_parts, reason)
	end

	local age = format_relative_age(notification and notification.updated_at)
	if age ~= nil then
		table.insert(meta_parts, age)
	end

	local meta = table.concat(meta_parts, " · ")
	if meta == "" then
		return truncate_text(raw_title, settings.github.title_max_chars)
	end

	local suffix = "  ·  " .. meta
	local max_title_chars = math.min(settings.github.title_max_chars, math.max(16, max_row_chars - utf8_length(suffix)))
	return truncate_text(raw_title, max_title_chars) .. suffix
end

local function count_unread_summary()
	local unread = 0
	local repos = 0
	local seen_repos = {}

	for _, notification in ipairs(cached_notifications) do
		if not read_threads[notification_read_key(notification)] then
			unread = unread + 1
			local repo_key = string.lower(notification_repo_name(notification))
			if not seen_repos[repo_key] then
				seen_repos[repo_key] = true
				repos = repos + 1
			end
		end
	end

	return unread, repos
end

local function summary_label_text(unread, repos)
	if unread <= 0 then
		return "All caught up  ↗"
	end
	local repo_word = repos == 1 and "repo" or "repos"
	return string.format("%d unread · %d %s  ↗", unread, repos, repo_word)
end

local function update_bar_badge(unread)
	local has_unread = unread > 0
	github:set({
		icon = {
			string = has_unread and icons.bell or icons.bell_dot,
			color = has_unread and colors.blue or colors.overlay1,
		},
		label = {
			string = unread,
			color = has_unread and colors.text or colors.subtext0,
		},
	})
end

local function group_notifications(notifications)
	local groups = {}
	local by_key = {}

	for _, notification in ipairs(notifications) do
		local repo_label = notification_repo_name(notification)
		local repo_key = string.lower(repo_label)
		local group = by_key[repo_key]
		if group == nil then
			group = {
				key = repo_key,
				label = repo_label,
				items = {},
			}
			by_key[repo_key] = group
			table.insert(groups, group)
		end
		table.insert(group.items, notification)
	end

	return groups
end

local function build_display_entries(groups)
	local entries = {}
	local per_repo_limit = settings.github.per_repo_limit

	for _, group in ipairs(groups) do
		table.insert(entries, {
			kind = "header",
			group = group,
			continuation = false,
		})

		local is_expanded = expanded_repos[group.key] == true
		local visible_count = is_expanded and #group.items or math.min(#group.items, per_repo_limit)
		for index = 1, visible_count do
			table.insert(entries, {
				kind = "message",
				group = group,
				notification = group.items[index],
			})
		end

		local hidden_count = #group.items - visible_count
		if hidden_count > 0 then
			table.insert(entries, {
				kind = "more",
				group = group,
				hidden_count = hidden_count,
			})
		end
	end

	return entries
end

local function paginate_entries(entries, max_page_rows)
	if #entries == 0 then
		return { {} }
	end

	local limit = math.max(2, max_page_rows or 20)
	local pages = {}
	local index = 1

	while index <= #entries do
		local page = {}
		local first = entries[index]
		if first.kind ~= "header" then
			table.insert(page, {
				kind = "header",
				group = first.group,
				continuation = true,
			})
		end

		while index <= #entries and #page < limit do
			local entry = entries[index]
			-- Avoid leaving an orphaned repo header alone as the final row of a page.
			if entry.kind == "header" and #page == limit - 1 and index < #entries then
				break
			end
			table.insert(page, entry)
			index = index + 1
		end

		table.insert(pages, page)
	end

	return pages
end

local function repo_header_label(group, is_continuation)
	local count_suffix = "  (" .. tostring(#group.items) .. ")"
	local cont_suffix = is_continuation and " (cont.)" or ""
	local max_repo_chars = math.max(16, max_row_chars - utf8_length(cont_suffix) - utf8_length(count_suffix))
	return truncate_text(group.label, max_repo_chars) .. cont_suffix .. count_suffix
end

local function more_row_label(group, hidden_count)
	local prefix = "↳ +" .. tostring(hidden_count) .. " more in "
	local max_repo_chars = math.max(12, max_row_chars - utf8_length(prefix))
	return prefix .. truncate_text(short_repo_name(group.label), max_repo_chars)
end

local function close_popup()
	popup.deactivate(github)
	popup_hover_generation = popup_hover_generation + 1
	popup_hovered = false
	popup_pinned = false
	POPUP_OFF(github.name)
end

local function schedule_popup_close()
	popup_hover_generation = popup_hover_generation + 1
	local generation = popup_hover_generation
	DELAY(popup_close_grace_seconds, function()
		if generation == popup_hover_generation and not popup_hovered and not popup_pinned then
			close_popup()
		end
	end)
end

local function attach_popup_hover(item, is_interactive)
	item:subscribe("mouse.entered", function()
		popup_hover_generation = popup_hover_generation + 1
		popup_hovered = true
		if is_interactive then
			item:set({
				background = {
					drawing = true,
					color = colors.surface0,
					corner_radius = 6,
				},
			})
		end
	end)
	item:subscribe("mouse.exited", function()
		popup_hovered = false
		if is_interactive then
			item:set({
				background = {
					drawing = true,
					color = 0x00000000,
				},
			})
		end
		if not popup_pinned then
			schedule_popup_close()
		end
	end)
end

local function add_popup_row(name, popup_position, popup_width, options, is_interactive)
	options.position = popup_position
	options.width = options.width or popup_width
	options.drawing = options.drawing ~= false
	if options.background == nil then
		options.background = {
			drawing = true,
			color = 0x00000000,
			corner_radius = 6,
			height = settings.dimensions.github_popup_row_height,
			padding_left = settings.spacing.compact,
			padding_right = settings.spacing.compact,
		}
	else
		if options.background.drawing == nil then
			options.background.drawing = true
		end
		if options.background.color == nil then
			options.background.color = 0x00000000
		end
		if options.background.corner_radius == nil then
			options.background.corner_radius = 6
		end
		if options.background.height == nil then
			options.background.height = settings.dimensions.github_popup_row_height
		end
		if options.background.padding_left == nil then
			options.background.padding_left = settings.spacing.compact
		end
		if options.background.padding_right == nil then
			options.background.padding_right = settings.spacing.compact
		end
	end
	local item = Sbar.add("item", name, options)
	attach_popup_hover(item, is_interactive == true)
	return item
end

local function indented_row_icon(icon_string, icon_color, font_size)
	return {
		string = icon_string,
		color = icon_color,
		align = "center",
		width = row_icon_box_width,
		padding_left = row_icon_indent,
		padding_right = row_icon_gap,
		font = {
			family = settings.font,
			style = "Semibold",
			size = font_size or settings.font_sizes.popup_row,
		},
	}
end

local function indented_row_label(text, text_color, popup_width, font_size)
	return {
		string = text,
		color = text_color,
		align = "left",
		width = popup_width - row_icon_box_width,
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.wide,
		font = {
			family = settings.font,
			style = "Medium",
			size = font_size or settings.font_sizes.popup_row,
		},
	}
end

local function add_two_column_row(name, popup_position, popup_width, spec)
	local content_width = popup_width
	local icon_width = math.floor(content_width * spec.icon_ratio)
	local label_width = content_width - icon_width

	local item = add_popup_row(name, popup_position, popup_width, {
		icon = {
			string = spec.icon_string,
			color = spec.icon_color,
			align = "left",
			width = icon_width,
			padding_left = settings.spacing.wide,
			padding_right = settings.spacing.compact,
			font = spec.icon_font,
		},
		label = {
			string = spec.label_string,
			color = spec.label_color,
			align = "right",
			width = label_width,
			padding_left = settings.spacing.compact,
			padding_right = settings.spacing.wide,
			font = spec.label_font,
		},
		background = {
			drawing = true,
			color = 0x00000000,
			corner_radius = 6,
			height = spec.height,
			padding_left = settings.spacing.compact,
			padding_right = settings.spacing.compact,
		},
	}, true)

	return item
end

local function add_separator_rule(name, popup_position, popup_width)
	local rule_padding = settings.spacing.wide + settings.spacing.compact
	return add_popup_row(name, popup_position, popup_width - (settings.spacing.wide * 2), {
		icon = { drawing = false },
		label = { drawing = false },
		background = {
			drawing = true,
			color = colors.surface1,
			height = settings.dimensions.separator_height,
			padding_left = rule_padding,
			padding_right = rule_padding,
		},
		drawing = true,
	})
end

local function add_blank_band(name, popup_position, popup_width, height)
	return add_popup_row(name, popup_position, popup_width, {
		icon = { drawing = false },
		label = { drawing = false },
		background = {
			drawing = true,
			color = 0x00000000,
			height = height,
		},
	})
end

local render_popup

local function add_summary_header(popup_position, popup_width, summary_text)
	local header_item = add_two_column_row("github.header", popup_position, popup_width, {
		icon_ratio = 0.45,
		icon_string = icons.bell .. "  Notifications",
		icon_color = colors.text,
		icon_font = {
			family = settings.font,
			style = "Bold",
			size = settings.font_sizes.popup_header,
		},
		label_string = summary_text,
		label_color = colors.subtext0,
		label_font = {
			family = settings.font,
			style = "Medium",
			size = settings.font_sizes.popup_message,
			features = settings.numeric_font_features,
		},
		height = settings.dimensions.github_popup_header_height,
	})

	header_item:subscribe("mouse.clicked", function(env)
		if env and env.BUTTON == "right" then
			Sbar.trigger("github_update")
			return
		end
		Sbar.exec("open " .. SHELL_QUOTE("https://github.com/notifications"), function() end)
		close_popup()
	end)

	return header_item
end

local function add_repo_header(popup_position, popup_width, entry)
	local group = entry.group
	local repo_label = group.label
	local item = add_popup_row(next_popup_name("repo_header"), popup_position, popup_width, {
		icon = {
			string = icons.git.indicator,
			color = colors.blue,
			align = "left",
			padding_left = repo_header_icon_left,
			padding_right = repo_header_icon_gap,
			font = {
				family = settings.nerd_font,
				style = "Bold",
				size = settings.font_sizes.popup_row,
			},
		},
		label = {
			string = repo_header_label(group, entry.continuation),
			color = colors.blue,
			align = "left",
			padding_left = settings.spacing.none,
			padding_right = settings.spacing.wide,
			font = {
				family = settings.font,
				style = "Bold",
				size = settings.font_sizes.popup_row,
			},
		},
	}, true)

	item:subscribe("mouse.clicked", function(env)
		if env and env.BUTTON == "right" then
			local command = mark_repo_read_command(repo_label)
			if command ~= nil then
				Sbar.exec(command, function() end)
			end
			schedule_debounced_refresh()
			for _, notification in ipairs(group.items) do
				read_threads[notification_read_key(notification)] = true
			end
			update_bar_badge(count_unread_summary())
			render_popup()
			return
		end

		Sbar.exec("open " .. SHELL_QUOTE(repo_notifications_url(repo_label)), function() end)
		close_popup()
	end)

	return item
end

local function add_message_row(popup_position, popup_width, entry, header_item)
	local notification = entry.notification
	local subject = notification and notification.subject or {}
	local subject_type = subject.type
	local style = subject_styles[subject_type] or { icon = icons.git.issue, color = colors.text }
	local url = notification_click_url(notification)
	local read_key = notification_read_key(notification)
	local is_read = read_threads[read_key] == true
	local row_text = entry.label_text or format_notification_label(notification)

	logger.debug(
		"github",
		"add_notification",
		{ repo = entry.group.label, type = subject_type, has_url = (IS_EMPTY(url) == false) }
	)

	local item = add_popup_row(next_popup_name("message"), popup_position, popup_width, {
		icon = indented_row_icon(is_read and icons.checkmark or style.icon, is_read and colors.overlay0 or style.color),
		label = indented_row_label(row_text, is_read and colors.overlay0 or colors.text, popup_width),
	}, true)

	item:subscribe("mouse.clicked", function(env)
		read_threads[read_key] = true
		item:set({
			icon = {
				string = icons.checkmark,
				color = colors.overlay0,
			},
			label = {
				color = colors.overlay0,
			},
		})

		local unread, repos = count_unread_summary()
		update_bar_badge(unread)
		header_item:set({
			label = {
				string = summary_label_text(unread, repos),
			},
		})

		local is_right = env and env.BUTTON == "right"
		local command = is_right and notification_mark_read_command(notification)
			or notification_click_script(notification, url)
		if command ~= nil then
			Sbar.exec(command, function() end)
		end
		schedule_debounced_refresh()
	end)

	return item
end

local function add_more_row(popup_position, popup_width, entry)
	local group = entry.group
	local label_text = entry.label_text or more_row_label(group, entry.hidden_count)

	local item = add_popup_row(next_popup_name("more"), popup_position, popup_width, {
		icon = indented_row_icon("", colors.subtext0, settings.font_sizes.popup_message),
		label = indented_row_label(label_text, colors.blue, popup_width, settings.font_sizes.popup_message),
	}, true)

	item:subscribe("mouse.clicked", function(env)
		if env and env.BUTTON == "right" then
			Sbar.exec("open " .. SHELL_QUOTE(repo_notifications_url(group.label)), function() end)
			close_popup()
			return
		end

		expanded_repos[group.key] = true
		render_popup()
	end)

	return item
end

local function add_pagination_footer(popup_position, popup_width, page_number, total_pages)
	local footer_item = add_two_column_row("github.footer", popup_position, popup_width, {
		icon_ratio = 0.5,
		icon_string = "Page " .. tostring(page_number) .. " / " .. tostring(total_pages),
		icon_color = colors.subtext0,
		icon_font = {
			family = settings.font,
			style = "Medium",
			size = settings.font_sizes.popup_message,
			features = settings.numeric_font_features,
		},
		label_string = "‹ Prev   Next ›",
		label_color = colors.blue,
		label_font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.popup_message,
		},
		height = settings.dimensions.github_popup_row_height,
	})

	footer_item:subscribe("mouse.clicked", function(env)
		if env and env.BUTTON == "right" then
			current_page = ((current_page - 2) % total_pages) + 1
		else
			current_page = (current_page % total_pages) + 1
		end
		render_popup()
	end)

	return footer_item
end

local function calculate_popup_width(summary_text, page_entries, page_number, total_pages)
	local desired_width = math.ceil(
		(utf8_length(icons.bell .. "  Notifications") + utf8_length(summary_text) + 4) * estimated_char_width
	) + header_chrome_width

	if #cached_notifications == 0 then
		desired_width = math.max(
			desired_width,
			math.ceil(utf8_length("No unread notifications") * estimated_char_width) + row_width_allowance
		)
	else
		for _, entry in ipairs(page_entries) do
			if entry.kind == "header" then
				local header_text = repo_header_label(entry.group, entry.continuation)
				desired_width = math.max(desired_width, math.ceil(utf8_length(header_text) * estimated_char_width) + 56)
			elseif entry.kind == "message" then
				entry.label_text = format_notification_label(entry.notification)
				desired_width = math.max(
					desired_width,
					math.ceil(utf8_length(entry.label_text) * estimated_char_width) + row_width_allowance
				)
			elseif entry.kind == "more" then
				entry.label_text = more_row_label(entry.group, entry.hidden_count)
				desired_width = math.max(
					desired_width,
					math.ceil(utf8_length(entry.label_text) * estimated_char_width) + row_width_allowance
				)
			end
		end

		if total_pages > 1 then
			local footer_icon_text = "Page " .. tostring(page_number) .. " / " .. tostring(total_pages)
			desired_width = math.max(
				desired_width,
				math.ceil(
					(utf8_length(footer_icon_text) + utf8_length("‹ Prev   Next ›") + 4) * estimated_char_width
				) + header_chrome_width
			)
		end
	end

	return math.min(settings.widths.github_popup_max, math.max(settings.widths.github_popup_min, desired_width))
end

render_popup = function()
	popup_hover_generation = popup_hover_generation + 1
	CLEAR_POPUP_ITEMS(github.name)
	popup_index = 0

	local popup_position = "popup." .. github.name
	local unread, repos = count_unread_summary()
	local summary_text = summary_label_text(unread, repos)

	local groups = group_notifications(cached_notifications)
	local pages = paginate_entries(build_display_entries(groups), settings.github.max_page_rows)
	local total_pages = #pages
	current_page = math.max(1, math.min(current_page, total_pages))
	local page_entries = pages[current_page]
	local popup_width = calculate_popup_width(summary_text, page_entries, current_page, total_pages)

	local header_item = add_summary_header(popup_position, popup_width, summary_text)
	add_separator_rule("github.header_rule", popup_position, popup_width)

	if #cached_notifications == 0 then
		local empty_item = add_popup_row("github.empty", popup_position, popup_width, {
			icon = indented_row_icon(icons.checkmark, colors.green),
			label = indented_row_label("No unread notifications", colors.subtext0, popup_width),
		}, true)
		empty_item:subscribe("mouse.clicked", function()
			close_popup()
		end)
		add_blank_band("github.width_floor", popup_position, popup_width, settings.spacing.hairline)
		return
	end

	local seen_header_on_page = false
	for _, entry in ipairs(page_entries) do
		if entry.kind == "header" then
			if seen_header_on_page then
				add_blank_band(next_popup_name("spacer"), popup_position, popup_width, settings.spacing.row_gap)
			end
			add_repo_header(popup_position, popup_width, entry)
			seen_header_on_page = true
		elseif entry.kind == "message" then
			add_message_row(popup_position, popup_width, entry, header_item)
		elseif entry.kind == "more" then
			add_more_row(popup_position, popup_width, entry)
		end
	end

	if total_pages > 1 then
		add_separator_rule("github.footer_rule", popup_position, popup_width)
		add_pagination_footer(popup_position, popup_width, current_page, total_pages)
	end

	add_blank_band("github.width_floor", popup_position, popup_width, settings.spacing.hairline)
end

github = Sbar.add("item", "github", {
	position = "right",
	icon = {
		string = icons.bell,
		color = colors.blue,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.control_icon,
		},
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.tight,
	},
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	label = {
		string = icons.loading,
		align = "left",
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.default,
		highlight_color = colors.blue,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.default_label,
			features = settings.numeric_font_features,
			typographical_width = true,
		},
	},
	update_freq = 180,
	popup = {
		align = "right",
		height = settings.spacing.none,
		y_offset = settings.spacing.none,
	},
})

local function refresh_github()
	if refresh_in_flight then
		refresh_pending = true
		return
	end

	logger.debug("github", "refresh_start", {})
	if IS_SYSTEM_SLEEPING then
		logger.debug("github", "refresh_skipped_sleeping", {})
		return
	end

	refresh_in_flight = true
	Sbar.exec("gh api notifications", function(notifications)
		refresh_in_flight = false

		local function finish_refresh()
			if refresh_pending then
				refresh_pending = false
				DELAY(0, refresh_github)
			end
		end

		if type(notifications) ~= "table" then
			last_fetch_failed = true
			logger.warn("github", "invalid_payload", { type = type(notifications) })
			if last_rendered_signature ~= nil then
				finish_refresh()
				return
			end
			notifications = {}
		else
			last_fetch_failed = false
			last_fetch_time = os.time()
		end

		local sorted_notifications = collect_sorted_notifications(notifications)
		local count = #sorted_notifications
		local current_signature = notification_signature(sorted_notifications)

		local next_thread_keys = {}
		local has_new_notification = false
		for index, notification in ipairs(sorted_notifications) do
			local key = (notification_thread_id(notification) or tostring(index))
				.. "|"
				.. tostring(notification.updated_at or "")
			next_thread_keys[key] = true
			if not known_thread_keys[key] then
				has_new_notification = true
			end
		end
		known_thread_keys = next_thread_keys

		if count > 0 and has_new_notification then
			local first = sorted_notifications[1]
			local repo = notification_repo_name(first)
			local title = first.subject and first.subject.title or "New Notification"
			logger.info("github", "notifications_changed", { count = count, repo = repo, title = title })
			Sbar.trigger("github_notification", { COUNT = count, TITLE = title, REPO = repo })
			Sbar.exec(
				"dynamic-island-sketchybar --trigger github_notification COUNT="
					.. SHELL_QUOTE(tostring(count))
					.. " TITLE="
					.. SHELL_QUOTE(title)
					.. " REPO="
					.. SHELL_QUOTE(repo)
					.. " >/dev/null 2>&1 || true"
			)
		end

		if current_signature == last_rendered_signature then
			update_bar_badge(count_unread_summary())
			finish_refresh()
			return
		end

		last_rendered_signature = current_signature
		read_threads = {}
		expanded_repos = {}
		cached_notifications = sorted_notifications
		update_bar_badge(count)
		render_popup()

		finish_refresh()
	end)
end

local function open_popup()
	popup.activate(github, close_popup)
	if (os.time() - last_fetch_time) >= hover_refresh_cooldown_seconds then
		refresh_github()
	end
	if type(POPUP_ON) == "function" then
		POPUP_ON(github.name)
	else
		github:set({ popup = { drawing = true } })
	end
end

github:subscribe("mouse.entered", function()
	popup_hover_generation = popup_hover_generation + 1
	popup_hovered = true
	open_popup()
end)

github:subscribe("mouse.exited", function()
	popup_hovered = false
	if not popup_pinned then
		schedule_popup_close()
	end
end)

github:subscribe("mouse.exited.global", function()
	popup_hovered = false
	popup_pinned = false
	schedule_popup_close()
end)

github:subscribe("mouse.clicked", function(env)
	if env and env.BUTTON == "right" then
		Sbar.trigger("github_update")
		return
	end

	if popup_pinned then
		close_popup()
	else
		popup_pinned = true
		open_popup()
	end
end)

github:subscribe({
	"routine",
	"forced",
	"github_update",
	"system_woke_debounced",
	"wifi_change",
}, function(env)
	if
		env
		and env.SENDER == "wifi_change"
		and last_rendered_signature ~= nil
		and not last_fetch_failed
		and (os.time() - last_fetch_time) < 60
	then
		return
	end
	refresh_github()
end)

return github
