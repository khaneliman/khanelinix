-- Run with Lua 5.4 and a repository root argument. Native commands are mocked.
local utf8 = require("utf8")
local root = assert(arg[1])
local bar = root .. "/modules/home/programs/graphical/bars/sketchybar/"
package.path = bar .. "config/?.lua;" .. bar .. "config/?/init.lua;" .. package.path
local noop = function() end
package.loaded["helpers.logger"] = { debug = noop, warn = noop, info = noop }
package.loaded["helpers.colors"] = {
	surface0 = 0xff292e42,
	surface1 = 0xff3b4261,
	text = 0xffc0caf5,
	subtext0 = 0xffa9b1d6,
	blue = 0xff7aa2f7,
	green = 0xff9ece6a,
	yellow = 0xffe0af68,
	peach = 0xffff9e64,
	red = 0xfff7768e,
	cyan = 0xff7dcfff,
	white = 0xffc0caf5,
	grey = 0xff565f89,
	overlay0 = 0xff565f89,
	overlay1 = 0xff737aa2,
}
IS_SYSTEM_SLEEPING = false
IS_EMPTY = function(x)
	return x == nil or x == ""
end
SHELL_QUOTE = function(x)
	return "'" .. tostring(x or "") .. "'"
end
SETUP_STANDARD_CLICKS = noop
local delay_queue = nil
DELAY = function(seconds, fn)
	if delay_queue ~= nil then
		delay_queue[#delay_queue + 1] = { seconds = seconds, fn = fn }
		return
	end
	fn()
end
local objects, bracket, hover, payload, clears, triggers = {}, nil, nil, nil, 0, 0
local exec_commands, popup_opened, popup_closed, triggered_events = {}, 0, 0, {}

local function merge_options(target, updates)
	for key, value in pairs(updates) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			merge_options(target[key], value)
		else
			target[key] = value
		end
	end
end

local function remove_object(name)
	local existing = objects[name]
	if existing == nil then
		return
	end
	objects[name] = nil
	for index = #objects, 1, -1 do
		if objects[index] == existing then
			table.remove(objects, index)
			break
		end
	end
end

Sbar = {
	add = function(kind, name, options, ...)
		if kind == "event" then
			return {}
		end
		if kind == "bracket" then
			bracket = name
			return {}
		end
		if kind == "slider" then
			local slider_options = select(1, ...)
			if type(options) == "number" and type(slider_options) == "table" then
				options = slider_options
			end
		end
		if type(name) == "table" then
			options = name
			name = "anonymous." .. (#objects + 1)
		end
		remove_object(name)
		local object = { name = name, options = options, events = {} }
		function object:set(value)
			self.last = value
			if type(self.options) == "table" and type(value) == "table" then
				merge_options(self.options, value)
			end
		end
		function object:subscribe(events, fn)
			if type(events) == "string" then
				events = { events }
			end
			for _, event in ipairs(events) do
				self.events[event] = fn
			end
		end
		objects[#objects + 1] = object
		objects[name] = object
		return object
	end,
	remove = function(name)
		remove_object(name)
	end,
	set = function(name, value)
		if objects[name] then
			objects[name]:set(value)
		end
	end,
	animate = function(_, _, callback)
		callback()
	end,
	exec = function(command, callback)
		exec_commands[#exec_commands + 1] = command
		if callback == nil then
			return
		end
		if command == "gh api notifications" then
			callback(payload)
		elseif command == "ipconfig getifaddr en0" then
			callback("")
		else
			callback(payload)
		end
	end,
	trigger = function(name, ...)
		triggers = triggers + 1
		if type(name) == "string" then
			triggered_events[#triggered_events + 1] = name
		end
	end,
}
POPUP_ON = function(_)
	popup_opened = popup_opened + 1
end
POPUP_OFF = function(_)
	popup_closed = popup_closed + 1
end
CLEAR_POPUP_ITEMS = function(item_name)
	clears = clears + 1
	if item_name == nil then
		return
	end
	local prefix = "popup." .. tostring(item_name)
	for index = #objects, 1, -1 do
		local entry = objects[index]
		if entry.options and entry.options.position == prefix then
			objects[entry.name] = nil
			table.remove(objects, index)
		end
	end
end
SETUP_POPUP_HOVER = function(_, fn)
	hover = fn
end

-- Bracket membership remains dense with or without optional control center items.
local settings_for_bracket = require("helpers.settings")
for _, awake_enabled in ipairs({ false, true }) do
	for _, ts_enabled in ipairs({ false, true }) do
		local edge_updates = {}
		local function mk_edge_item(name)
			return {
				name = name,
				set = function(_, val)
					edge_updates[name] = val
				end,
			}
		end
		for _, name in ipairs({ "wifi", "tailscale", "bluetooth", "brew", "github", "codexbar" }) do
			package.loaded["items.control_center." .. name] = { name = name }
		end
		package.loaded["items.control_center.battery"] = mk_edge_item("battery")
		package.loaded["items.control_center.keep_awake"] = mk_edge_item("keep_awake")
		package.loaded["items.control_center.volume"] = { icon = mk_edge_item("volume") }
		package.loaded["helpers.power_config"] = { use_closed_lid_awake = awake_enabled }
		package.loaded["helpers.tailscale_config"] = { enabled = ts_enabled, cli = "/mock/tailscale" }
		for _, usage_enabled in ipairs({ false, true }) do
			package.loaded["helpers.codexbar_config"] = { command = usage_enabled and "/mock/usage" or nil }
			dofile(bar .. "config/items/control_center/init.lua")
			assert(
				table.concat(assert(bracket), ",")
					== (awake_enabled and "keep_awake," or "")
						.. "battery,wifi,"
						.. (ts_enabled and "tailscale," or "")
						.. "bluetooth,brew,github,"
						.. (usage_enabled and "codexbar," or "")
						.. "volume"
			)
		end
		local expected_right_owner = awake_enabled and "keep_awake" or "battery"
		assert(edge_updates[expected_right_owner].background.padding_right == settings_for_bracket.spacing.row_gap)
		assert(
			edge_updates.volume.background.padding_left
				== settings_for_bracket.spacing.row_gap + settings_for_bracket.spacing.default
		)
	end
end

local utils_file = assert(io.open(bar .. "config/helpers/utils.lua"))
local utils = utils_file:read("a")
utils_file:close()
assert(load(assert(utils:match("(STR_SPLIT = function.-)\n\nPRINT_TABLE"))))()

local function assert_split_row_geometry(row)
	assert(row ~= nil)
	assert(type(row.options.icon.width) == "number" and type(row.options.label.width) == "number")
	assert(row.options.icon.width + row.options.label.width == row.options.width)
end

objects = {}
exec_commands = {}
local wifi = dofile(bar .. "config/items/control_center/wifi.lua")
assert_split_row_geometry(objects["wifi.header"])
for _, key in ipairs({ "ssid", "hostname", "ip", "mask", "router" }) do
	assert_split_row_geometry(objects["wifi." .. key])
end
for _, fields in ipairs({
	{ "host", "", "SSID", "", "router" },
	{ "", "IP", "", "mask", "" },
	{ "", "", "", "", "" },
	{ "host", "IP", "SSID", "mask", "router" },
}) do
	payload = table.concat(fields, "\n") .. "\n"
	objects.wifi.events["mouse.entered"]()
	local expected_by_key = {
		hostname = fields[1],
		ip = fields[2],
		ssid = fields[3],
		mask = fields[4],
		router = fields[5],
	}
	for key, expected in pairs(expected_by_key) do
		local rendered = objects["wifi." .. key].options.label.string
		assert(rendered == (expected == "" and "—" or expected), "wifi field " .. key .. ": " .. tostring(rendered))
	end
	objects.wifi.events["mouse.exited"]()
end
delay_queue = {}
objects["wifi.ip"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("pbcopy", 1, true))
assert(objects["wifi.ip"].options.label.string:find("Copied", 1, true))
for _, entry in ipairs(delay_queue) do
	entry.fn()
end
delay_queue = nil
assert(objects["wifi.ip"].options.label.string == "IP")

local icons = require("helpers.icons")
local settings = require("helpers.settings")

local function collect_popup_items(kind_prefix)
	local matched = {}
	for _, entry in ipairs(objects) do
		if entry.name:find(kind_prefix, 1, true) == 1 then
			matched[#matched + 1] = entry
		end
	end
	return matched
end

local function count_page_entries()
	return #collect_popup_items("github.repo_header.")
		+ #collect_popup_items("github.message.")
		+ #collect_popup_items("github.more.")
end

local function count_gh_fetches()
	local total = 0
	for _, command in ipairs(exec_commands) do
		if command == "gh api notifications" then
			total = total + 1
		end
	end
	return total
end

objects = {}
exec_commands = {}
local github = dofile(bar .. "config/items/control_center/github.lua")

-- 1. 17-item cache invalidation and page 2 navigation
payload = {}
for i = 1, 17 do
	payload[i] = {
		id = tostring(i),
		updated_at = "2026-10-10",
		repository = { full_name = string.format("owner/repo%02d", i) },
		subject = { title = "title" .. i, type = "Issue" },
	}
end
github.events.routine()
assert(clears == 1 and triggers == 1)
assert(objects.github.last.label.string == 17)
assert(objects.github.last.icon.string == icons.bell)
assert(count_page_entries() <= settings.github.max_page_rows, "page 1 must stay bounded")

local first_count = #objects
github.events.routine()
assert(clears == 1 and #objects == first_count, "unchanged payload should stay cached")

payload[17].updated_at = "2026-10-11"
payload[17].subject.title = "changed seventeenth"
github.events.routine()
assert(clears == 2 and triggers == 2, "seventeenth update must invalidate cache")
assert(objects["github.footer"] ~= nil, "17 single-item repos require pagination")
objects["github.footer"].events["mouse.clicked"]({ BUTTON = "left" })
assert(objects["github.footer"].options.icon.string == "Page 2 / 2")
local page2_messages = collect_popup_items("github.message.")
assert(page2_messages[#page2_messages].options.label.string == "changed seventeenth")
objects["github.footer"].events["mouse.clicked"]({ BUTTON = "right" })
assert(objects["github.footer"].options.icon.string == "Page 1 / 2")

-- 2. 50 notifications bounded pagination
payload = {}
for i = 1, 50 do
	local repo_index = math.ceil(i / 2)
	payload[i] = {
		id = tostring(100 + i),
		updated_at = "2026-10-10",
		repository = { full_name = string.format("owner/bulk%02d", repo_index) },
		subject = { title = "Bulk notification " .. i, type = "Issue" },
	}
end
github.events.routine()
assert(objects.github.last.label.string == 50)
local bulk_messages = collect_popup_items("github.message.")
assert(#bulk_messages < 50 and count_page_entries() <= settings.github.max_page_rows)
assert(objects["github.header"] ~= nil and objects["github.footer"] ~= nil)
assert(objects["github.header"].options.label.string == "50 unread · 25 repos  ↗")
assert(objects["github.footer"].options.icon.string:find("^Page 1 / "))
local fetches_before_page = count_gh_fetches()
objects["github.footer"].events["mouse.clicked"]({ BUTTON = "left" })
assert(count_gh_fetches() == fetches_before_page, "pagination must use cached notifications")
assert(objects["github.footer"].options.icon.string:find("^Page 2 / "))
local floor_width = objects["github.width_floor"].options.width
assert(floor_width >= settings.widths.github_popup_min and floor_width <= settings.widths.github_popup_max)

-- 3. Per-repo collapsing, expansion without re-fetch, and right-click mark-repo-read
payload = {}
for i = 1, 6 do
	payload[i] = {
		id = tostring(200 + i),
		updated_at = "2026-10-10",
		repository = { full_name = "owner/monorepo" },
		subject = { title = "Repo item " .. i, type = "PullRequest" },
	}
end
github.events.routine()
assert(#collect_popup_items("github.message.") == 4, "repo should collapse at per_repo_limit")
local more_items = collect_popup_items("github.more.")
assert(#more_items == 1 and more_items[1].options.label.string:find("+2 more", 1, true))
local fetches_before_expand = count_gh_fetches()
more_items[1].events["mouse.clicked"]({ BUTTON = "left" })
assert(count_gh_fetches() == fetches_before_expand, "expanding repo must not re-fetch")
assert(#collect_popup_items("github.message.") == 6, "expanding repo must show all 6 messages")
assert(#collect_popup_items("github.more.") == 0)

local repo_headers = collect_popup_items("github.repo_header.")
assert(#repo_headers == 1)
repo_headers[1].events["mouse.clicked"]({ BUTTON = "right" })
assert(objects.github.last.label.string == 0)
assert(objects.github.last.icon.string == icons.bell_dot)
assert(objects["github.header"].options.label.string == "All caught up  ↗")
assert(exec_commands[#exec_commands]:find("gh api --method PUT repos/owner/monorepo/notifications", 1, true))

-- 4. Row click read state, right-click without browser open, metadata, and header actions
local five_minutes_ago = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time() - 300)
payload = {
	{
		id = "301",
		reason = "review_requested",
		updated_at = five_minutes_ago,
		repository = { full_name = "owner/app" },
		subject = {
			title = "Add keyboard shortcuts",
			type = "PullRequest",
			url = "https://api.github.com/repos/owner/app/pulls/12",
		},
	},
	{
		id = "302",
		reason = "mention",
		updated_at = five_minutes_ago,
		repository = { full_name = "owner/app" },
		subject = {
			title = "Check docs",
			type = "Issue",
			url = "https://api.github.com/repos/owner/app/issues/34",
		},
	},
}
github.events.routine()
local app_messages = collect_popup_items("github.message.")
assert(#app_messages == 2)
assert(app_messages[1].options.label.string:find("review", 1, true))
assert(app_messages[1].options.label.string:find("5m", 1, true))
local clears_before_row_click = clears
local closed_before_row_click = popup_closed
app_messages[1].events["mouse.clicked"]({ BUTTON = "left" })
assert(clears == clears_before_row_click, "row click must update in place without re-rendering")
assert(popup_closed == closed_before_row_click, "row click keeps popup open for instant visual feedback")
assert(app_messages[1].options.icon.string == icons.checkmark)
assert(objects.github.last.label.string == 1)
assert(objects["github.header"].options.label.string == "1 unread · 1 repo  ↗")
assert(exec_commands[#exec_commands]:find("notifications/threads/", 1, true))
assert(exec_commands[#exec_commands]:find("open 'https://github.com/owner/app/", 1, true))

app_messages[2].events["mouse.clicked"]({ BUTTON = "right" })
assert(app_messages[2].options.icon.string == icons.checkmark)
assert(objects.github.last.label.string == 0)
assert(objects.github.last.icon.string == icons.bell_dot)
assert(objects["github.header"].options.label.string == "All caught up  ↗")
assert(exec_commands[#exec_commands]:find("notifications/threads/", 1, true))
assert(not exec_commands[#exec_commands]:find("open ", 1, true), "right-click must not open browser")

local triggers_before_header = triggers
objects["github.header"].events["mouse.clicked"]({ BUTTON = "right" })
assert(triggers == triggers_before_header + 1)
objects["github.header"].events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_closed == closed_before_row_click + 1)
assert(exec_commands[#exec_commands]:find("https://github.com/notifications", 1, true))

-- 5. Release/WorkflowRun URL resolution, SF Symbol icons, UTF-8 truncation, and hover cooldown
payload = {
	{
		id = "401",
		updated_at = "2026-10-10",
		repository = { full_name = "owner/releases-repo" },
		subject = {
			title = "Release 🚀 " .. string.rep("日", 60),
			type = "Release",
			url = "https://api.github.com/repos/owner/releases-repo/releases/123",
		},
	},
	{
		id = "402",
		reason = "ci_activity",
		updated_at = "2026-10-10",
		repository = { full_name = "owner/ci-repo" },
		subject = {
			title = "Build failed",
			type = "WorkflowRun",
			url = "https://api.github.com/repos/owner/ci-repo/actions/runs/98765",
		},
	},
}
github.events.routine()
local special_messages = collect_popup_items("github.message.")
assert(#special_messages == 2)
-- Alphabetical repo order places owner/ci-repo before owner/releases-repo.
local ci_row, release_row = special_messages[1], special_messages[2]
assert(ci_row.options.icon.string == icons.git.check)
assert(ci_row.options.label.string:find("ci", 1, true))
ci_row.events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("https://github.com/owner/ci-repo/actions/runs/98765", 1, true))

assert(release_row.options.icon.string == icons.git.release)
local release_label = release_row.options.label.string
local release_len = utf8.len(release_label)
assert(release_len ~= nil and release_len <= settings.github.title_max_chars)
assert(not release_label:find("2026-10-10", 1, true))
release_row.events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("https://github.com/owner/releases-repo/releases", 1, true))

local fetches_before_hover = count_gh_fetches()
github.events["mouse.entered"]()
assert(count_gh_fetches() == fetches_before_hover, "hover within cooldown must not re-fetch")

-- Hover enter/exit toggles row highlight while keeping row height intact.
release_row.events["mouse.entered"]()
assert(release_row.options.background.drawing == true)
assert(release_row.options.background.corner_radius == 6)
assert(release_row.options.background.color == 0xff292e42)
release_row.events["mouse.exited"]()
assert(release_row.options.background.drawing == true)
assert(release_row.options.background.color == 0x00000000)

-- Hovering from github into a popup row cancels scheduled close; leaving the row closes it.
delay_queue = {}
local function drain_delays()
	local queued = delay_queue
	delay_queue = {}
	for _, entry in ipairs(queued) do
		entry.fn()
	end
end
local closed_before_hover_transfer = popup_closed
github.events["mouse.entered"]()
github.events["mouse.exited"]()
release_row.events["mouse.entered"]()
drain_delays()
assert(popup_closed == closed_before_hover_transfer, "moving onto popup row must keep popup open")
release_row.events["mouse.exited"]()
drain_delays()
assert(popup_closed == closed_before_hover_transfer + 1, "leaving popup row must close unpinned popup")

-- Left-clicking github pins the popup open across mouse.exited until toggled off.
local opened_before_pin = popup_opened
github.events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_opened == opened_before_pin + 1)
github.events["mouse.exited"]()
drain_delays()
assert(popup_closed == closed_before_hover_transfer + 1, "pinned popup must survive bar mouse.exited")
github.events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_closed == closed_before_hover_transfer + 2, "second left-click must close pinned popup")
delay_queue = nil

-- Left-clicking repo header opens repo-filtered notifications and closes popup.
local closed_before_repo_left = popup_closed
collect_popup_items("github.repo_header.")[1].events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_closed == closed_before_repo_left + 1)
assert(exec_commands[#exec_commands]:find("notifications%?query=repo%%3Aowner%%2Fci%-repo"))

-- Dismissing 1 notification does not re-trigger github_notification; transient string errors preserve cache.
local triggers_before_dismiss = triggers
payload = { payload[2] }
github.events.routine()
assert(objects.github.last.label.string == 1)
assert(triggers == triggers_before_dismiss, "notification dismissal must not trigger alert")

local clears_before_error = clears
payload = "gh: HTTP 502"
github.events.routine()
assert(clears == clears_before_error and objects.github.last.label.string == 1, "transient error must preserve cache")

-- 6. Expanded single repo across page boundary renders continuation header and <= max_page_rows.
local now = os.time()
local hours_ago = os.date("!%Y-%m-%dT%H:%M:%SZ", now - 3 * 3600)
local days_ago = os.date("!%Y-%m-%dT%H:%M:%SZ", now - 5 * 86400)
local weeks_ago = os.date("!%Y-%m-%dT%H:%M:%SZ", now - 21 * 86400)
local months_ago = os.date("!%Y-%m-%dT%H:%M:%SZ", now - 65 * 86400)
payload = {
	{
		id = "501",
		reason = "team_mention",
		updated_at = hours_ago,
		repository = { full_name = "owner/mega" },
		subject = { title = "Security patch", type = "SecurityAlert" },
	},
	{
		id = "502",
		reason = "assign",
		updated_at = days_ago,
		repository = { full_name = "owner/mega" },
		subject = { title = "RFC discussion", type = "Discussion" },
	},
	{
		id = "503",
		reason = "security_alert",
		updated_at = weeks_ago,
		repository = { full_name = "owner/mega" },
		subject = { title = "Hotfix commit", type = "Commit" },
	},
	{
		id = "504",
		updated_at = months_ago,
		repository = { full_name = "owner/mega" },
		subject = { title = "Other event", type = "UnknownType" },
	},
}
for i = 5, 25 do
	payload[i] = {
		id = tostring(500 + i),
		updated_at = "2025-10-10",
		repository = { full_name = "owner/mega" },
		subject = { title = "Mega notification " .. i, type = "Issue" },
	}
end
github.events.routine()
local function assert_indented_row_geometry(row, repo_header)
	assert(
		row.options.icon.width
			>= row.options.icon.padding_left + settings.widths.popup_icon + row.options.icon.padding_right
	)
	assert(row.options.icon.width + row.options.label.width == row.options.width)
	assert(row.options.icon.padding_left > repo_header.options.icon.padding_left)
end

local mega_more = collect_popup_items("github.more.")[1]
assert(mega_more ~= nil)
local mega_headers_collapsed = collect_popup_items("github.repo_header.")
assert(#mega_headers_collapsed == 1)
assert_indented_row_geometry(mega_more, mega_headers_collapsed[1])
local closed_before_more_right = popup_closed
mega_more.events["mouse.clicked"]({ BUTTON = "right" })
assert(popup_closed == closed_before_more_right + 1)
assert(exec_commands[#exec_commands]:find("notifications%?query=repo%%3Aowner%%2Fmega"))

mega_more.events["mouse.clicked"]({ BUTTON = "left" })
assert(count_page_entries() <= settings.github.max_page_rows)
for _, col_item in ipairs({ objects["github.header"], objects["github.footer"] }) do
	assert(col_item ~= nil)
	assert(col_item.options.icon.width + col_item.options.label.width == col_item.options.width)
end
local expanded_repo_header = collect_popup_items("github.repo_header.")[1]
local mega_messages = collect_popup_items("github.message.")
for _, row in ipairs(mega_messages) do
	assert_indented_row_geometry(row, expanded_repo_header)
end
assert(mega_messages[1].options.icon.string == icons.git.alert)
assert(mega_messages[1].options.label.string:find("@mention · 3h", 1, true))
assert(mega_messages[2].options.icon.string == icons.git.discussion)
assert(mega_messages[2].options.label.string:find("assigned · 5d", 1, true))
assert(mega_messages[3].options.icon.string == icons.git.commit)
assert(mega_messages[3].options.label.string:find("security · 3w", 1, true))
assert(mega_messages[4].options.icon.string == icons.git.issue)
assert(mega_messages[4].options.label.string:find("2mo", 1, true))

objects["github.footer"].events["mouse.clicked"]({ BUTTON = "left" })
assert(objects["github.footer"].options.icon.string == "Page 2 / 2")
local page2_headers = collect_popup_items("github.repo_header.")
assert(#page2_headers == 1 and page2_headers[1].options.label.string:find("(cont.)", 1, true))

-- 7. Empty payload + hover cooldown expiry after >= 15s
local real_os_time = os.time
local simulated_time = now
rawset(os, "time", function()
	return simulated_time
end)
payload = {}
simulated_time = now + 20
local fetches_before_expired_hover = count_gh_fetches()
github.events["mouse.entered"]()
assert(count_gh_fetches() == fetches_before_expired_hover + 1, "hover after cooldown must re-fetch")
rawset(os, "time", real_os_time)
assert(objects.github.last.label.string == 0)
assert(objects.github.last.icon.string == icons.bell_dot)
assert(objects["github.empty"] ~= nil)
assert(objects["github.header"].options.label.string == "All caught up  ↗")
assert(objects["github.width_floor"] ~= nil)

-- 8. Post-wake github retry on wifi_change and no-op when fresh
local fetches_before_healthy_wifi = count_gh_fetches()
github.events.wifi_change({ SENDER = "wifi_change" })
assert(count_gh_fetches() == fetches_before_healthy_wifi, "fresh github cache must ignore routine wifi_change")

payload = "gh: offline on wake"
github.events.system_woke_debounced({ SENDER = "system_woke_debounced" })
payload = {
	{
		id = "601",
		updated_at = "2026-12-03T12:00:00Z",
		repository = { full_name = "owner/wake" },
		subject = { title = "Recovered after wake", type = "Issue" },
	},
}
github.events.wifi_change({ SENDER = "wifi_change" })
assert(count_gh_fetches() == fetches_before_healthy_wifi + 2, "wifi_change must retry after failed wake fetch")
assert(objects.github.last.label.string == 1)

-- 9. Wake debouncing in utils.lua and immediate clock/date updates in calendar.lua
Sbar.delay = function(seconds, fn)
	if delay_queue ~= nil then
		delay_queue[#delay_queue + 1] = { seconds = seconds, fn = fn }
		return
	end
	fn()
end
delay_queue = {}
triggered_events = {}
objects = {}
local saved_popup_on, saved_popup_off, saved_clear_popup, saved_delay = POPUP_ON, POPUP_OFF, CLEAR_POPUP_ITEMS, DELAY
dofile(bar .. "config/helpers/utils.lua")
local system_watcher = assert(objects["anonymous.1"])
system_watcher.events.system_will_sleep()
assert(IS_SYSTEM_SLEEPING == true)
system_watcher.events.system_woke()
assert(IS_SYSTEM_SLEEPING == false)
system_watcher.events.system_woke()
system_watcher.events.system_woke()
local queued_wake_delays = delay_queue
delay_queue = {}
for _, entry in ipairs(queued_wake_delays) do
	entry.fn()
end
assert(#triggered_events == 1 and triggered_events[1] == "system_woke_debounced", "duplicate system_woke must coalesce")

triggered_events = {}
system_watcher.events.system_woke()
system_watcher.events.system_will_sleep()
queued_wake_delays = delay_queue
delay_queue = {}
for _, entry in ipairs(queued_wake_delays) do
	entry.fn()
end
assert(#triggered_events == 0, "sleeping before debounce expires must suppress debounced wake")
delay_queue = nil

objects = {}
local calendar = dofile(bar .. "config/items/today/calendar.lua")
assert(calendar.cal.options.icon.align == "right" and calendar.clock.options.icon.align == "right")
assert(calendar.cal.options.width == settings.widths.date_label)
assert(calendar.clock.options.width == nil)
assert(calendar.clock.options.background.padding_right == -settings.widths.date_label)
system_watcher.events.system_woke()
calendar.cal.events.system_woke()
calendar.clock.events.system_woke()
assert(type(calendar.cal.last.icon) == "string" and calendar.cal.last.icon ~= "")
assert(type(calendar.clock.last.icon) == "string" and calendar.clock.last.icon ~= "")

package.loaded["helpers.utils"] = true
POPUP_ON, POPUP_OFF, CLEAR_POPUP_ITEMS, DELAY = saved_popup_on, saved_popup_off, saved_clear_popup, saved_delay
local function drain_queued_delays()
	local queued = delay_queue or {}
	delay_queue = {}
	for _, entry in ipairs(queued) do
		entry.fn()
	end
end

local custom_exec_responder = nil
local orig_sbar_exec = Sbar.exec
Sbar.exec = function(command, callback)
	if custom_exec_responder ~= nil then
		exec_commands[#exec_commands + 1] = command
		if callback ~= nil then
			callback(custom_exec_responder(command))
		end
		return
	end
	return orig_sbar_exec(command, callback)
end

-- 10. Upgraded Apple, Battery, Bluetooth, Brew, Weather, iCal, and Stats popups
objects = {}
exec_commands = {}
package.loaded["helpers.popup"] = nil
local apple = dofile(bar .. "config/items/apple.lua")
assert(apple.logo.options.popup.align == "left")
assert_split_row_geometry(apple.header)
delay_queue = {}
local apple_closed = popup_closed
apple.logo.events["mouse.entered"]()
apple.logo.events["mouse.exited"]()
apple.prefs.events["mouse.entered"]()
drain_queued_delays()
assert(popup_closed == apple_closed, "moving onto apple popup item must keep popup open")
apple.prefs.events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_closed == apple_closed + 1)
assert(exec_commands[#exec_commands] == "open -a 'System Settings'")
delay_queue = nil

objects = {}
exec_commands = {}
custom_exec_responder = function()
	return "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t42%; discharging; 1:15 remaining present: true\n"
end
local battery = dofile(bar .. "config/items/control_center/battery.lua")
assert_split_row_geometry(objects["battery.header"])
assert_split_row_geometry(objects["battery.status"])
assert_split_row_geometry(objects["battery.remaining"])
assert_split_row_geometry(objects["battery.source"])
battery.events.routine()
assert(
	exec_commands[#exec_commands]:find(
		"dynamic-island-sketchybar --trigger battery_state_changed PERCENT=42 CHARGING=0",
		1,
		true
	),
	"battery refresh should push state transitions to dynamic-island"
)
assert(objects["battery.header"].options.label.string == "42% · Batt  ↗")
assert(objects["battery.status"].options.label.string == "Discharging")
assert(objects["battery.remaining"].options.label.string == "1:15 left")
assert(objects["battery.source"].options.label.string == "Battery")
local batt_opened = popup_opened
battery.events["mouse.entered"]()
assert(popup_opened == batt_opened + 1, "battery popup must open below 50% as well")

objects = {}
exec_commands = {}
custom_exec_responder = function(command)
	if command == "blueutil -p" then
		return "1\n"
	elseif command == "blueutil --paired" then
		return 'address: aa-bb-cc-dd-ee-ff, connected, paired, name: "AirPods Pro"\naddress: 11-22-33-44-55-66, not connected, paired, name: "Kinesis Advantage360"\n'
	elseif command == "blueutil --connected" then
		return 'address: aa-bb-cc-dd-ee-ff, connected, paired, name: "AirPods Pro"\n'
	end
	return ""
end
local bt = dofile(bar .. "config/items/control_center/bluetooth.lua")
bt.events["mouse.entered"]()
assert_split_row_geometry(objects["bluetooth.header"])
assert_split_row_geometry(objects["bluetooth.power"])
assert(objects["bluetooth.header"].options.label.string == "1 connected  ↗")
assert(objects["bluetooth.power"].options.label.string == "On")
local device_rows = collect_popup_items("bluetooth.device.")
assert(#device_rows == 2)
delay_queue = {}
device_rows[1].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("blueutil --disconnect 'aa-bb-cc-dd-ee-ff'", 1, true))
device_rows[2].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("blueutil --connect '11-22-33-44-55-66'", 1, true))
delay_queue = nil

objects = {}
exec_commands = {}
local brew_marker = "__SKETCHYBAR_DONE__\n"
custom_exec_responder = function()
	return brew_marker
end
local brew = dofile(bar .. "config/items/control_center/brew.lua")
assert(brew.options.label.padding_left == settings.spacing.tight)
assert(brew.options.label.padding_right == settings.spacing.default)
brew.events.routine()
assert(objects["brew.header"].options.label.string == "Up to date")
assert(objects["brew.empty"].options.label.string == "All packages up to date")
custom_exec_responder = function()
	return "neovim\nripgrep\n" .. brew_marker
end
brew.events.routine()
assert_split_row_geometry(objects["brew.header"])
assert(objects["brew.header"].options.label.string == "2 outdated")
objects["brew.package.1"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("brew upgrade neovim", 1, true))
objects["brew.package.2"].events["mouse.clicked"]({ BUTTON = "right" })
assert(exec_commands[#exec_commands]:find("/opt/homebrew/bin/brew upgrade 'ripgrep'", 1, true))

do
	local exec = Sbar.exec
	local now, pending = 10000, {}
	rawset(os, "time", function()
		return now
	end)
	rawset(Sbar, "exec", function(command, callback)
		local id = command == "'/mock/usage'" and "list" or assert(command:match("^'/mock/usage' '([%w-]+)'$"))
		assert(not pending[id], "duplicate usage request for " .. id)
		pending[id] = callback
	end)
	local function respond(id, results)
		local callback = assert(pending[id], "expected usage request for " .. id)
		pending[id] = nil
		callback(results)
	end
	local function discover()
		respond("list", { { id = "codex", name = "Codex" }, { id = "claude", name = "Claude" } })
		assert(pending.codex and pending.claude, "start both requests before either completes")
	end
	local usage = dofile(bar .. "config/items/control_center/codexbar.lua")
	usage.events.routine()
	usage.events["mouse.entered"]()
	assert(objects["codexbar.empty"])
	discover()
	usage.events["mouse.clicked"]({ BUTTON = "right" })
	assert(not pending.list, "manual refresh must not overlap a running batch")
	respond("claude", {
		{
			name = "Claude",
			key = "work",
			used = 90,
			credits = "1",
			rows = { { title = "Weekly", value = "90% used", reset = "Fri" } },
		},
		{ name = "Claude", key = "personal", used = 0 },
	})
	assert(usage.options.label.string == "90%" and usage.options.icon.color == require("helpers.colors").red)
	assert(objects["codexbar.header"].options.label.string == "1 of 2 checked")
	assert(objects["codexbar.provider.1"].options.label.string == "Checking…")
	assert_split_row_geometry(objects["codexbar.provider.2.1"])
	assert(objects["codexbar.provider.2.credits"])
	respond("codex", { { name = "Codex", key = "codex", used = 94 } })
	assert(usage.options.label.string == "94%" and objects["codexbar.provider.2.credits"])
	usage.events["mouse.clicked"]({ BUTTON = "right" })
	discover()
	assert(usage.options.label.string == "94%" and objects["codexbar.provider.2.1"], "keep readings during refresh")
	respond("codex", { { name = "Codex", key = "codex", used = 0 } })
	respond("claude", { { name = "Claude", key = "personal", used = 70 }, { name = "Claude", key = "work" } })
	assert(usage.options.label.string == "~90%" and objects["codexbar.provider.3"].options.label.string:find("Cached"))
	assert(not objects["codexbar.provider.2.credits"] and not objects["codexbar.provider.3.credits"])
	now = now + 3600
	usage.events.routine()
	discover()
	respond("codex", { { name = "Codex", key = "codex", used = 20 } })
	assert(usage.options.label.string == "20%", "expired quota must not outweigh a fresh result")
	respond("claude", "")
	assert(objects["codexbar.provider.2"].options.label.string == "Unavailable")
	usage.events.routine()
	respond("list", { { id = "claude", name = "Claude" } })
	IS_SYSTEM_SLEEPING = true
	usage.events.system_will_sleep()
	usage.events.routine()
	assert(not pending.list)
	IS_SYSTEM_SLEEPING = false
	usage.events.system_woke_debounced()
	respond("list", { { id = "codex", name = "Codex" } })
	respond("claude", { { name = "Claude", key = "work", used = 99 } })
	assert(usage.options.label.string == "…", "pre-sleep callbacks must not settle the new refresh")
	respond("codex", { { name = "Codex", key = "codex", used = 0 } })
	assert(usage.options.label.string == "0%" and not objects["codexbar.provider.2"])
	usage.events.routine()
	respond("list", "")
	assert(usage.options.label.string == "~0%", "a failed provider lookup must preserve cached results")
	usage.events.routine()
	respond("list", {})
	assert(objects["codexbar.empty"] and not objects["codexbar.provider.1"], "disabled providers must leave the cache")
	usage.events["mouse.exited"]()
	rawset(Sbar, "exec", exec)
	rawset(os, "time", real_os_time)
end

objects = {}
exec_commands = {}
assert(load(assert(utils:match("(STR_TRIM = function.-)\n\nPRINT_TABLE"))))()
package.loaded["helpers.utils"] = true
POPUP_ON, POPUP_OFF, CLEAR_POPUP_ITEMS, DELAY = saved_popup_on, saved_popup_off, saved_clear_popup, saved_delay
local calendar_for_ical = dofile(bar .. "config/items/today/calendar.lua")
local today_date = os.date("%Y-%m-%d")
custom_exec_responder = function()
	return today_date
		.. "\n"
		.. "Standup|%|"
		.. today_date
		.. " 09:00 AM - 09:30 AM|%|https://meet.google.com/abc-defg-hij|%|alice@example.com, bob@example.com\n"
end
local ical_mod = dofile(bar .. "config/items/today/ical.lua")
assert(ical_mod.item.options.width == nil and ical_mod.item.options.icon.width == nil)
ical_mod.set_popup_anchor(calendar_for_ical.clock)
ical_mod.attach_popup_targets({ calendar_for_ical.cal, calendar_for_ical.clock })
ical_mod.item.events.routine()
assert(objects["clock.header." .. "2"] ~= nil or collect_popup_items("clock.header.")[1] ~= nil)
local ical_header = collect_popup_items("clock.header.")[1]
assert_split_row_geometry(ical_header)
assert(ical_header.options.label.string == "1 today · 1 upcoming  ↗")
local ical_event = collect_popup_items("clock.event.")[1]
assert_split_row_geometry(ical_event)
assert(ical_event.options.label.string:find(icons.calendar.video, 1, true))
assert(ical_event.options.label.string:find(icons.calendar.attendees, 1, true))
ical_event.events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("https://meet.google.com/abc-defg-hij", 1, true))

objects = {}
exec_commands = {}
local real_setup_hover = SETUP_POPUP_HOVER
assert(load(assert(utils:match("(local function _popup_controller.-)\n\nEXEC_IF_AWAKE"))))()
local weather_tooltip = table.concat({
	"<b>Light rain</b> 47°",
	"Feels Like: 42°",
	"Wind: 18 km/h",
	"Humidity: 97%",
	"Location: Neenah, Wisconsin, USA",
	"<b>Today, " .. today_date .. "</b>",
	"⬆️ 50° ⬇️ 41° 🌅 07:13 AM 🌇 04:15 PM",
	"6am 🌧️ 41° Light drizzle, Overcast 98%",
}, "\n")
custom_exec_responder = function()
	return { text = "🌧️ 47", tooltip = weather_tooltip }
end
dofile(bar .. "config/items/today/weather.lua")
assert(objects["weather.icon"].options.width == settings.widths.weather_stack)
assert(objects["weather.temp"].options.width == nil)
assert(objects["weather.temp"].options.background.padding_right == -settings.widths.weather_stack)
objects["weather.temp"].events.routine()
objects["weather.icon"].events["mouse.entered"]()
assert_split_row_geometry(objects["weather.header"])
assert(objects["weather.header"].options.label.string == "Neenah  ↗")
assert_split_row_geometry(objects["weather.meta"])
assert(objects["weather.meta"].options.label.string:find("Feels 42°", 1, true))
local weather_slot = collect_popup_items("weather.temp.slot.")[1]
assert_split_row_geometry(weather_slot)
SETUP_POPUP_HOVER = real_setup_hover

objects = {}
exec_commands = {}
custom_exec_responder = function()
	return "   42  45.0  2.0  BusyApp\n    1  12.0  1.0  WindowServer\n"
end
local cpu = dofile(bar .. "config/items/stats/cpu.lua")
cpu.events.cpu_update({ total_load = "45" })
cpu.events["mouse.entered"]()
assert_split_row_geometry(objects["cpu.details.header"])
assert(objects["cpu.details.header"].options.label.string == "45% · Activity  ↗")
assert(objects["cpu.details.1"].options.label.string:find("BusyApp", 1, true))
objects["cpu.details.1"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("42 BusyApp", 1, true))
delay_queue = {}
objects["cpu.details.1"].events["mouse.clicked"]({ BUTTON = "right" })
assert(exec_commands[#exec_commands]:find("kill -TERM 42", 1, true))
local before_protected = #exec_commands
objects["cpu.details.2"].events["mouse.clicked"]({ BUTTON = "right" })
assert(#exec_commands == before_protected, "protected WindowServer must not be killed")
assert(objects["cpu.details.2"].options.label.string:find("Protected:", 1, true))
delay_queue = nil

objects = {}
dofile(bar .. "config/items/stats/network.lua")
assert(objects["network.down"].options.width == settings.widths.network_stack)
assert(objects["network.up"].options.width == nil)
assert(objects["network.up"].options.background.padding_right == -settings.widths.network_stack)
assert_split_row_geometry(objects["network.header"])

objects = {}
exec_commands = {}
custom_exec_responder = function(command)
	if command:find("get volume settings", 1, true) then
		return "output volume:35, input volume:65, alert volume:0, output muted:false\n"
	elseif command:find("SwitchAudioSource -a", 1, true) then
		return "out\t82\t1\tMacBook Pro Speakers\nout\t99\t0\tAirPods Pro\nin\t71\t1\tMacBook Pro Microphone\n"
	end
	return ""
end
local vol = dofile(bar .. "config/items/control_center/volume.lua")
vol.icon.events["mouse.entered"]()
assert(objects["volume.icon"].options.icon.drawing == true, "unmuted volume must keep background wave glyph")
assert_split_row_geometry(objects["volume.header"])
assert_split_row_geometry(objects["volume.mute"])
assert_split_row_geometry(objects["volume.inline"])
assert(objects["volume.header"].options.label.string == "35% · Sound  ↗")
local clears_before_rehover = clears
vol.icon.events["mouse.entered"]()
assert(clears == clears_before_rehover, "unchanged audio devices must not rebuild popup")
local out_rows = collect_popup_items("volume.icon.out.")
assert(#out_rows == 2)
assert_split_row_geometry(out_rows[2])
out_rows[2].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("SwitchAudioSource -a", 1, true))
local saw_switch, saw_sync = false, false
for _, cmd in ipairs(exec_commands) do
	if cmd:find("SwitchAudioSource -i 99 -t output", 1, true) then
		saw_switch = true
	elseif cmd:find("get volume settings", 1, true) then
		saw_sync = true
	end
end
assert(saw_switch and saw_sync, "clicking inactive output device must switch device and resync volume")
delay_queue = {}
vol.icon.events["mouse.scrolled"]({ SCROLL_DELTA = 2 })
assert(#delay_queue == 1)
delay_queue[1].fn()
delay_queue = nil
assert(exec_commands[#exec_commands] == "osascript -e 'set volume output volume 43 without output muted'")
vol.icon.events["mouse.exited.global"]()
local opened_before_other = popup_opened
vol.icon.events["mouse.clicked"]({ BUTTON = "left" })
assert(objects["volume.slider"].options.slider.width == settings.widths.volume_slider)
assert(objects["volume.inline"].options.label.string == "Shown")
vol.icon.events["mouse.clicked"]({ BUTTON = "other" })
assert(popup_opened > opened_before_other, "middle-click on volume icon must open pinned popup")
assert(objects["volume.slider"].options.slider.width == settings.widths.volume_slider)
custom_exec_responder = function(command)
	if command:find("set mutedNow", 1, true) then
		return "output volume:43, input volume:65, alert volume:0, output muted:true\n"
	elseif command:find("get volume settings", 1, true) then
		return "output volume:43, input volume:65, alert volume:0, output muted:true\n"
	elseif command:find("SwitchAudioSource -a", 1, true) then
		return "out\t82\t1\tMacBook Pro Speakers\nin\t71\t1\tMacBook Pro Microphone\n"
	end
	return ""
end
vol.icon.events["mouse.clicked"]({ BUTTON = "right" })
assert(objects["volume.icon"].options.icon.drawing == false, "muted volume must hide background wave glyph")
assert(objects["volume.icon"].options.label.string == icons.volume._0)
assert(objects["volume.header"].options.label.string == "Muted · Sound  ↗")
assert(objects["volume.mute"].options.label.string == "On")
local volume_colors = package.loaded["helpers.colors"]
vol.slider.events.volume_change({ INFO = "19" })
assert(
	objects["volume.icon"].options.label.color == volume_colors.text,
	"non-zero volume_change must clear muted color"
)
assert(objects["volume.icon"].options.icon.drawing == true)
assert(objects["volume.header"].options.label.string == "19% · Sound  ↗")
assert(objects["volume.mute"].options.label.string == "Off")
custom_exec_responder = function(command)
	if command:find("get volume settings", 1, true) then
		return "output volume:19, input volume:65, alert volume:0, output muted:true\n"
	elseif command:find("SwitchAudioSource -a", 1, true) then
		return "out\t82\t1\tMacBook Pro Speakers\nin\t71\t1\tMacBook Pro Microphone\n"
	end
	return ""
end
vol.slider.events.volume_change({ INFO = "0" })
assert(
	objects["volume.icon"].options.label.color == volume_colors.red,
	"zero volume_change while muted must keep muted color"
)
assert(objects["volume.icon"].options.icon.drawing == false)
assert(objects["volume.slider"].options.slider.percentage == 19)
assert(objects["volume.header"].options.label.string == "Muted · Sound  ↗")
assert(objects["volume.mute"].options.label.string == "On")
vol.slider.events["mouse.clicked"]({ PERCENTAGE = "28" })
assert(
	objects["volume.icon"].options.label.color == volume_colors.text,
	"clicking volume slider must clear muted color"
)
assert(exec_commands[#exec_commands] == "osascript -e 'set volume output volume 28 without output muted'")

objects = {}
exec_commands = {}
local orig_colors_mod = package.loaded["helpers.colors"]
local theme_colors = {}
for k, v in pairs(orig_colors_mod) do
	theme_colors[k] = v
end
local palette = { 0xff7aa2f7, theme_colors.red, 0xff9ece6a, 0xffe0af68 }
theme_colors.getWorkspaceColor = function(index)
	local n = tonumber(index) or 1
	return palette[((math.max(1, math.floor(n)) - 1) % #palette) + 1]
end
theme_colors.getRandomCatColor = function()
	return 0xffff00ff
end
package.loaded["helpers.colors"] = theme_colors
local spaces_utils = dofile(bar .. "config/items/spaces/utils.lua")
local space_cfg = spaces_utils.get_space_item_config(2)
assert(space_cfg.icon.highlight_color == palette[2])
assert(space_cfg.label.highlight_color == palette[2], "space icon and label must share deterministic color")
assert(
	space_cfg.background.color == theme_colors.surface0 and space_cfg.background.border_color == theme_colors.surface1
)
assert(space_cfg.background.border_width == settings_for_bracket.dimensions.bar_border_width)

objects = {}
exec_commands = {}
triggered_events = {}
package.loaded["helpers.wm_config"] = { use_yabai = true, use_aerospace = false }
package.loaded["helpers.icon_map"] = {
	Default = ":default:",
	Kitty = ":kitty:",
	kitty = ":kitty:",
	Element = ":element:",
	["Firefox Developer Edition"] = ":firefox_developer_edition:",
	WezTerm = ":wezterm:",
}
package.loaded["helpers.app_icons"] = nil
package.loaded["items.spaces.utils"] = nil
custom_exec_responder = function(command)
	if command:find("query --spaces --space 2", 1, true) then
		return { index = 2, type = "bsp", windows = { 101 } }
	elseif command:find("query --spaces --space 3", 1, true) then
		return { index = 3, type = "bsp", windows = {} }
	end
	return {}
end
delay_queue = {}
dofile(bar .. "config/items/spaces/yabai.lua")
local saw_initial_space_windows = false
for _, ev in ipairs(triggered_events) do
	if ev == "space_windows_change" then
		saw_initial_space_windows = true
	end
end
assert(saw_initial_space_windows, "yabai spaces must trigger initial space_windows_change")
local spaces_by_id = {}
local space_creator = nil
for _, obj in ipairs(objects) do
	if obj.options and obj.options.associated_space then
		spaces_by_id[obj.options.associated_space] = obj
	elseif obj.events and obj.events.space_windows_change then
		space_creator = obj
	end
end
assert(space_creator ~= nil and space_creator.options.updates == true, "space_creator must set updates = true")
local before_space_triggers = #triggered_events
space_creator.events.windows_on_spaces()
space_creator.events.system_woke_debounced()
assert(#triggered_events == before_space_triggers + 2)
local space2 = assert(spaces_by_id[2])
space2.events.space_change({ SELECTED = "true" })
space_creator.events.space_windows_change({ INFO = { space = 2, apps = { Kitty = 1 } } })
assert(space2.options.label.string == ":kitty:")
assert(space2.options.background.color == theme_colors.surface0)
assert(space2.options.background.border_color == palette[2], "window updates must preserve focus")
local space3 = assert(spaces_by_id[3])
local before_destroy = #exec_commands
local focus_width = space2.options.background.border_width
space2.events["mouse.clicked"]({ BUTTON = "right", SID = "2" })
for _, cmd in ipairs(exec_commands) do
	assert(not cmd:find("space --destroy 2", 1, true), "non-empty space must not be destroyed")
end
assert(#delay_queue == 1)
assert(space2.options.background.border_color == theme_colors.red)
assert(space2.options.background.border_width > focus_width, "red spaces need a non-color warning")
space2.events.space_change({ SELECTED = "false" })
delay_queue[1].fn()
assert(space2.options.background.border_width == focus_width)
assert(space2.options.background.border_color == theme_colors.surface1, "blocked close must restore the idle border")
assert(space2.options.background.color == theme_colors.surface0)
space2.events.space_change({ SELECTED = true })
space_creator.events.space_windows_change({ INFO = { space = 2, apps = {} } })
assert(not space2.options.label.drawing and space2.options.background.color == theme_colors.surface0)
assert(space2.options.background.border_color == palette[2], "empty spaces can still be selected")
delay_queue = nil
space3.events["mouse.clicked"]({ BUTTON = "right", SID = "3" })
assert(exec_commands[#exec_commands] == "yabai -m space --destroy 3")
assert(#exec_commands > before_destroy)

objects = {}
exec_commands = {}
custom_exec_responder = function(command)
	if command:find("query --windows --window", 1, true) then
		return { app = "Kitty", ["is-floating"] = false }
	elseif command:find("query --spaces --space", 1, true) then
		return { type = "bsp" }
	end
	return ""
end
local front_mod = dofile(bar .. "config/items/front_app.lua")
local yabai_index, front_app_index
for index, obj in ipairs(objects) do
	if obj.name == "yabai" then
		yabai_index = index
	elseif obj.name == "front_app" then
		front_app_index = index
	end
end
assert(yabai_index and front_app_index and yabai_index < front_app_index, "yabai indicator must sit left of front_app")
assert(front_mod.front_app.options.icon.string == ":kitty:")
assert(front_mod.front_app.options.label.string == "Kitty")
front_mod.front_app.events.front_app_switched({ INFO = ".kitty-wrapped" })
assert(front_mod.front_app.options.icon.string == ":kitty:")
assert(front_mod.front_app.options.label.string == "kitty")
front_mod.front_app.events.front_app_switched({ INFO = ".Element-wrapped" })
assert(front_mod.front_app.options.icon.string == ":element:")
assert(front_mod.front_app.options.label.string == "Element")
front_mod.front_app.events.front_app_switched({ INFO = ".firefox-devedition-old" })
assert(front_mod.front_app.options.icon.string == ":firefox_developer_edition:")
assert(front_mod.front_app.options.label.string == "Firefox Developer Edition")
front_mod.front_app.events.front_app_switched({ INFO = "vesktop" })
assert(front_mod.front_app.options.label.string == "Vesktop")
assert(front_mod.front_app.options.icon.string ~= ":default:")
front_mod.front_app.events.front_app_switched({ INFO = ("界"):rep(40) })
assert(front_mod.front_app.options.label.string == ("界"):rep(25) .. "…")
assert(front_mod.yabai.options.popup.align == "left")
assert_split_row_geometry(objects["yabai.header"])
assert_split_row_geometry(objects["yabai.bsp"])
delay_queue = {}
front_mod.yabai.events["mouse.clicked"]({ BUTTON = "right" })
delay_queue = nil
local saw_stack_layout = false
for _, cmd in ipairs(exec_commands) do
	if cmd:find("space --layout stack", 1, true) then
		saw_stack_layout = true
	end
end
assert(saw_stack_layout, "right-clicking yabai should cycle space layout to stack")

objects = {}
exec_commands = {}
local skhd_item = dofile(bar .. "config/items/skhd.lua")
assert(skhd_item.options.popup.align == "left")
assert_split_row_geometry(objects["skhd.header"])
assert_split_row_geometry(objects["skhd.esc"])
assert_split_row_geometry(objects["skhd.exit"])
skhd_item.events.skhd_mode_change({ MODE = "window" })
assert(skhd_item.options.icon.string == "W")
assert(objects["skhd.header"].options.label.string == "Window")
objects["skhd.exit"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find('skhd -k "escape"', 1, true))
package.loaded["helpers.colors"] = orig_colors_mod

objects = {}
exec_commands = {}
custom_exec_responder = function(command)
	if command:find("artist of t", 1, true) then
		return "Spotify|||playing|||Boards of Canada|||Roygbiv\n"
	end
	return ""
end
local media_item = dofile(bar .. "config/items/media.lua")
assert(media_item.options.popup.align == "center")
media_item.events.spotify_update({ SENDER = "spotify_update" })
assert(media_item.options.label.string or media_item.last.label == "Boards of Canada: Roygbiv")
assert_split_row_geometry(objects["media.header"])
assert_split_row_geometry(objects["media.track"])
assert_split_row_geometry(objects["media.artist"])
assert_split_row_geometry(objects["media.playpause"])
assert(objects["media.header"].options.label.string == "Spotify  ↗")
assert(objects["media.track"].options.label.string == "Roygbiv")
objects["media.track"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("Boards of Canada - Roygbiv", 1, true))
media_item.events["mouse.clicked"]({ BUTTON = "right" })
local saw_playpause = false
for _, cmd in ipairs(exec_commands) do
	if cmd:find('tell application "Spotify" to playpause', 1, true) then
		saw_playpause = true
	end
end
assert(saw_playpause, "right-clicking media item should toggle active player playpause")

objects = {}
exec_commands = {}
package.loaded["helpers.power_config"] = { use_closed_lid_awake = true, clamshell = "/mock/clamshell" }
local keep_awake_snapshot = "awake=on\nclamshell=off\n"
custom_exec_responder = function(command)
	if command == "/mock/clamshell awake toggle" then
		keep_awake_snapshot = "awake=on\nclamshell=off\n"
		return "enabled\n"
	elseif command == "/mock/clamshell snapshot" then
		return keep_awake_snapshot
	end
	return ""
end
local keep_awake = dofile(bar .. "config/items/control_center/keep_awake.lua")
assert(keep_awake.options.updates == true)
assert(keep_awake.options.icon.string == icons.power_sf)
assert(keep_awake.options.icon.font.family == settings.font)
assert(keep_awake.options.icon.font.size == settings.font_sizes.control_icon)
assert(objects["power_modes.summary"].options.label.string == "Screen on")
assert(objects["power_modes.awake"].options.label.string == "On")
keep_awake_snapshot = "awake=on\nclamshell=on\n"
keep_awake.events.power_mode_change()
assert(objects["power_modes.summary"].options.label.string == "2 active")
assert(objects["power_modes.clamshell"].options.label.string == "On")
keep_awake_snapshot = "awake=off\nclamshell=waiting\n"
keep_awake.events.power_mode_change()
assert(objects["power_modes.summary"].options.label.string == "All off")
assert(objects["power_modes.clamshell"].options.label.string == "Waiting")
keep_awake_snapshot = "awake=off\nclamshell=off\n"
keep_awake.events["mouse.entered"]()
assert(objects["power_modes.summary"].options.label.string == "All off")
keep_awake.events["mouse.exited"]()
delay_queue = {}
objects["power_modes.awake"].events["mouse.clicked"]({ BUTTON = "left" })
assert(objects["power_modes.awake"].options.label.string == "On")
drain_queued_delays()
delay_queue = nil
local saw_awake_toggle = false
for _, cmd in ipairs(exec_commands) do
	if cmd == "/mock/clamshell awake toggle" then
		saw_awake_toggle = true
	end
end
assert(saw_awake_toggle, "clicking Keep Awake row must run clamshell awake toggle")

delay_queue = {}
keep_awake.events["mouse.exited.global"]()
drain_queued_delays()
local excl_closed = popup_closed
battery.events["mouse.entered"]()
battery.events["mouse.exited"]()
bt.events["mouse.entered"]()
assert(popup_closed == excl_closed + 1, "opening bluetooth must immediately close departing battery popup")
drain_queued_delays()
assert(popup_closed == excl_closed + 1, "expired battery grace timer must not close active bluetooth popup")

bt.events["mouse.clicked"]({ BUTTON = "left" })
keep_awake.events["mouse.entered"]()
assert(popup_closed == excl_closed + 2, "opening keep_awake must close pinned bluetooth popup")

custom_exec_responder = function(command)
	if command == "gh api notifications" then
		return {}
	end
	return ""
end
payload = {}
local github_excl = dofile(bar .. "config/items/control_center/github.lua")
github_excl.events["mouse.entered"]()
assert(popup_closed == excl_closed + 3, "opening github must immediately close keep_awake popup")
github_excl.events["mouse.exited"]()
keep_awake.events["mouse.entered"]()
assert(popup_closed == excl_closed + 4, "opening keep_awake must immediately close departing github popup")
drain_queued_delays()
assert(popup_closed == excl_closed + 4, "expired github grace timer must not double-close")
github_excl.events["mouse.clicked"]({ BUTTON = "left" })
assert(popup_closed == excl_closed + 5, "pinning github must close keep_awake popup")
vol.icon.events["mouse.entered"]()
assert(popup_closed == excl_closed + 6, "opening volume must close pinned github popup")
delay_queue = nil

objects = {}
exec_commands = {}
package.loaded["helpers.tailscale_config"] = { enabled = true, cli = "/mock/tailscale" }
---@type table|string
local tailscale_payload = {
	BackendState = "Running",
	Health = {},
	CurrentTailnet = { Name = "khaneliman.github" },
	Self = {
		HostName = "Austins MacBook Pro",
		DNSName = "khanelimac.taild8431e.ts.net.",
		TailscaleIPs = { "100.91.72.100", "fd7a:115c:a1e0::433b:4864" },
		Online = true,
	},
	Peer = {
		node1 = { ID = "peer1", HostName = "khanelinix", DNSName = "khanelinix.taild8431e.ts.net.", Online = true },
		node2 = { ID = "peer2", HostName = "bruddynix", DNSName = "bruddynix.taild8431e.ts.net.", Online = false },
	},
}
custom_exec_responder = function(command)
	if command:find("status --json", 1, true) then
		return tailscale_payload
	end
	return ""
end
local ts_item = dofile(bar .. "config/items/control_center/tailscale.lua")
assert(ts_item.options.icon.string == icons.tailscale.connected)
assert(ts_item.options.icon.color == orig_colors_mod.cyan)
assert_split_row_geometry(objects["tailscale.header"])
assert_split_row_geometry(objects["tailscale.toggle"])
assert_split_row_geometry(objects["tailscale.tailnet"])
assert_split_row_geometry(objects["tailscale.ip"])
assert_split_row_geometry(objects["tailscale.dns"])
assert_split_row_geometry(objects["tailscale.peers"])
assert_split_row_geometry(objects["tailscale.detail"])
assert(objects["tailscale.header"].options.label.string == "Connected  ↗")
assert(objects["tailscale.toggle"].options.label.string == "On")
assert(objects["tailscale.tailnet"].options.label.string == "khaneliman.github")
assert(objects["tailscale.ip"].options.label.string == "100.91.72.100")
local truncated_dns = objects["tailscale.dns"].options.label.string
assert(truncated_dns:sub(-3) == "…")
assert(objects["tailscale.peers"].options.label.string == "1/2 online")
assert(objects["tailscale.detail"].options.drawing == false)

-- Copying MagicDNS copies the full hostname while restoring truncated display text.
delay_queue = {}
objects["tailscale.dns"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands]:find("khanelimac.taild8431e.ts.net", 1, true))
assert(not exec_commands[#exec_commands]:find("…", 1, true))
assert(objects["tailscale.dns"].options.label.string:find("Copied", 1, true))
drain_queued_delays()
delay_queue = nil
assert(objects["tailscale.dns"].options.label.string == truncated_dns)

-- Exit node displays Notice row with peer name.
tailscale_payload.ExitNodeStatus = { ID = "peer1", Online = true }
ts_item.events.tailscale_update()
assert(objects["tailscale.detail"].options.drawing == true)
assert(objects["tailscale.detail"].options.icon.string:find("Exit Node", 1, true))
assert(objects["tailscale.detail"].options.label.string == "khanelinix")

-- Warning states (Running but offline, NeedsLogin) and health notices.
tailscale_payload.ExitNodeStatus = nil
tailscale_payload.Self.Online = false
tailscale_payload.Health = { "relay unreachable" }
ts_item.events.tailscale_update()
assert(ts_item.options.icon.string == icons.tailscale.warning)
assert(ts_item.options.icon.color == orig_colors_mod.yellow)
assert(objects["tailscale.header"].options.label.string == "Offline  ↗")
assert(objects["tailscale.detail"].options.drawing == true)
assert(objects["tailscale.detail"].options.label.string == "relay unreachable")

tailscale_payload.BackendState = "NeedsLogin"
tailscale_payload.Health = {}
ts_item.events.tailscale_update()
assert(ts_item.options.icon.string == icons.tailscale.warning)
assert(objects["tailscale.header"].options.label.string == "Needs Login  ↗")

-- Toggle down when running, up when stopped, and open app when unavailable.
tailscale_payload.BackendState = "Running"
tailscale_payload.Self.Online = true
ts_item.events.tailscale_update()
delay_queue = {}
exec_commands = {}
objects["tailscale.toggle"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[1] == "'/mock/tailscale' down >/dev/null 2>&1")
assert(exec_commands[2] == "'/mock/tailscale' status --json 2>/dev/null")
drain_queued_delays()

tailscale_payload.BackendState = "Stopped"
tailscale_payload.Self.Online = false
tailscale_payload.Health = { "Tailscale is stopped." }
ts_item.events.tailscale_update()
assert(ts_item.options.icon.string == icons.tailscale.disconnected)
assert(ts_item.options.icon.color == orig_colors_mod.red)
assert(objects["tailscale.header"].options.label.string == "Stopped  ↗")
assert(objects["tailscale.toggle"].options.label.string == "Off")
assert(objects["tailscale.detail"].options.drawing == false)

exec_commands = {}
ts_item.events["mouse.clicked"]({ BUTTON = "right" })
assert(exec_commands[1] == "'/mock/tailscale' up >/dev/null 2>&1")
assert(exec_commands[2] == "'/mock/tailscale' status --json 2>/dev/null")
drain_queued_delays()

tailscale_payload = "tailscaled is not running"
ts_item.events.tailscale_update()
assert(ts_item.options.icon.string == icons.tailscale.disconnected)
assert(objects["tailscale.header"].options.label.string == "Unavailable  ↗")
assert(objects["tailscale.toggle"].options.label.string == "Open App")
exec_commands = {}
objects["tailscale.toggle"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[1] == "open -a Tailscale")
drain_queued_delays()
delay_queue = nil

objects["tailscale.header"].events["mouse.clicked"]({ BUTTON = "left" })
assert(exec_commands[#exec_commands] == "open -a Tailscale")

-- Standardized control center icon sizing, vertical alignment, and horizontal spacing.
for _, sf_item in ipairs({ wifi, github, brew, ts_item, keep_awake }) do
	assert(sf_item.options.icon.font.family == settings.font)
	assert(sf_item.options.icon.font.style == "Semibold")
	assert(sf_item.options.icon.font.size == settings.font_sizes.control_icon)
	assert(sf_item.options.icon.padding_left == settings.spacing.default)
	assert(sf_item.options.background.padding_left == settings.spacing.tight)
	assert(sf_item.options.background.padding_right == settings.spacing.tight)
end
for _, icon_only_item in ipairs({ wifi, bt, ts_item, keep_awake }) do
	assert(icon_only_item.options.icon.padding_right == settings.spacing.default)
end
assert(github.options.icon.padding_right == settings.spacing.tight)
assert(github.options.label.padding_left == settings.spacing.tight)
assert(github.options.label.padding_right == settings.spacing.default)
assert(brew.options.icon.padding_right == settings.spacing.tight)
assert(vol.icon.options.icon.font.size == settings.font_sizes.control_icon)
assert(vol.icon.options.label.font.size == settings.font_sizes.control_icon)
assert(vol.icon.options.label.width == settings.widths.volume_label)
assert(vol.icon.options.label.padding_right == settings.spacing.default)
assert(vol.icon.options.background.padding_left == settings.spacing.tight)
assert(vol.icon.options.background.padding_right == settings.spacing.tight)

assert(bt.options.icon.font.family == settings.nerd_font)
assert(bt.options.icon.font.size == settings.font_sizes.control_nerd_icon)
assert(bt.options.icon.y_offset == -1)
assert(bt.options.background.padding_left == settings.spacing.tight)
assert(bt.options.background.padding_right == settings.spacing.tight)

assert(battery.options.icon.font.family == settings.nerd_font)
assert(battery.options.icon.font.size == settings.font_sizes.control_battery_icon)
assert(battery.options.icon.y_offset == -1)
assert(battery.options.icon.padding_right == settings.spacing.tight)
assert(battery.options.label.padding_left == settings.spacing.tight)
assert(battery.options.label.padding_right == settings.spacing.default)
custom_exec_responder = function()
	return "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t85%; charged; 0:00 remaining present: true\n"
end
battery.events.routine()
assert(battery.options.label.drawing == false)
assert(battery.options.icon.padding_right == settings.spacing.default)

custom_exec_responder = nil
Sbar.exec = orig_sbar_exec

print("PASS Lua bracket, Wi-Fi field positions, GitHub popup UI/UX and cache invalidation")
