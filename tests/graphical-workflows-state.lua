-- Native Sbar/item/clock boundaries are inert; load the real owners and dependencies.
local utf8 = require("utf8")
local root, scenario, scratch = assert(arg[1]), assert(arg[2]), assert(arg[3])
local bar = root .. "/modules/home/programs/graphical/bars/sketchybar/"
package.path = scratch .. "/?.lua;" .. bar .. "config/?.lua;" .. bar .. "config/?/init.lua;" .. package.path
local items, timers, commands = {}, {}, {}
local payload
local barSettings = {}
local function noop(...) end
Sbar = {
	add = function(kind, name, options)
		if kind == "event" or kind == "bracket" then
			return {}
		end
		if type(name) == "table" then
			options, name = name, "anonymous"
		end
		options = options or {}
		local item = { name = name, drawing = options.drawing ~= false, callbacks = {}, label = options.label }
		function item:set(values)
			for key, value in pairs(values) do
				if type(value) == "table" then
					if type(self[key]) ~= "table" then
						self[key] = {}
					end
					for field, setting in pairs(value) do
						self[key][field] = setting
					end
				else
					self[key] = value
				end
			end
		end
		function item:subscribe(events, callback)
			if type(events) == "string" then
				events = { events }
			end
			for _, event in ipairs(events) do
				self.callbacks[event] = callback
			end
		end
		function item:query()
			return { icon = { value = self.icon.string or self.icon } }
		end
		items[name] = item
		return item
	end,
	animate = function(_, _, callback)
		callback()
	end,
	delay = function(seconds, callback)
		timers[#timers + 1] = { seconds, callback }
	end,
	exec = function(command, callback)
		commands[#commands + 1] = command
		if callback then
			if command:find("osascript", 1, true) and TEST_MUSIC_ENABLED then
				callback("playing|||Artist - Track", 0)
			elseif command:find("pbpaste", 1, true) then
				callback(payload)
			else
				callback(command:find("ps -ww", 1, true) and payload or "", 0)
			end
		end
	end,
	trigger = function(event)
		for _, item in pairs(items) do
			if item.callbacks[event] then
				item.callbacks[event]()
			end
		end
	end,
	query = function(_)
		return { frame = { w = 1728 } }
	end,
	bar = function(values)
		for key, value in pairs(values) do
			barSettings[key] = value
		end
	end,
	default = noop,
	set_bar_name = noop,
	remove = function(name)
		items[name] = nil
	end,
	set = function(name, values)
		if items[name] then
			items[name]:set(values)
		end
	end,
}
require("helpers.logger").set_level("off")
require("helpers.utils")

if scenario == "media" then
	require("items.media")
	local media = items.media
	local notify = media.callbacks.media_change
	for _, case in ipairs({
		{ " ", "Track", "Track" },
		{ "Artist", nil, "Artist" },
		{ nil, nil, "Spotify" },
		{ "The Smashing Pumpkins", "Today", "The Smashing Pumpkins: Today" },
		{ ("音"):rep(20), ("曲"):rep(30), ("音"):rep(15) .. "…: " .. ("曲"):rep(17) .. "…" },
	}) do
		notify({ INFO = { app = "Spotify", state = "playing", artist = case[1], title = case[2] } })
		assert(media.drawing and media.label == case[3], media.label)
	end
	notify({ INFO = { app = "Music", state = "playing", artist = "Artist", title = "Track" } })
	assert(media.drawing and media.label == "Artist: Track")
	notify({ INFO = { app = "Browser", state = "playing", title = "Other track" } })
	assert(not media.drawing, "ignored app leaves a stale track visible")
	notify({ INFO = { app = "Spotify", state = "playing", artist = "New", title = "Song" } })
	assert(media.drawing and media.label == "New: Song")
	for _, invalid in ipairs({ false, "invalid" }) do
		notify({ INFO = invalid })
		assert(media.drawing and media.label == "New: Song")
	end
	notify({})
	assert(media.drawing and media.label == "New: Song")
	notify({ INFO = { app = "Spotify", state = "paused" } })
	assert(not media.drawing)
elseif scenario == "stats" then
	require("items.stats")
	local names = { "cpu", "memory", "disk", "network.up", "network.down" }
	local function drawing(expected)
		for _, name in ipairs(names) do
			assert(items[name].drawing == expected, "unexpected stats visibility: " .. name)
		end
	end
	local function drain()
		local queued = timers
		timers = {}
		assert(#queued > 0)
		for _, timer in ipairs(queued) do
			assert(timer[1] == require("helpers.settings").animation.reveal_delay)
			timer[2]()
		end
	end
	Sbar.trigger("hide_stats")
	Sbar.trigger("show_stats")
	drain()
	drawing(true)
	assert(items.separator_right.icon == "")
	assert(commands[#commands]:find("sketchy_network_load en0", 1, true))
	-- An older close must also be rejected while a newer close awaits its own timer.
	Sbar.trigger("hide_stats")
	local old = table.remove(timers, 1)
	Sbar.trigger("show_stats")
	Sbar.trigger("hide_stats")
	old[2]()
	drawing(true)
	assert(commands[#commands] == "killall sketchy_network_load >/dev/null 2>&1")
	drain()
	drawing(false)
	assert(items.separator_right.icon == "")
	Sbar.trigger("show_stats")
	drawing(true)
elseif scenario == "helper" then
	for _, unit in ipairs({ "a", "é", "日", "😀" }) do
		assert(TRUNCATE_TEXT(unit:rep(4), 3) == unit:rep(2) .. "…")
		assert(TRUNCATE_TEXT(unit:rep(3), 3) == unit:rep(3))
		assert(TRUNCATE_TEXT(unit, 3) == unit)
		assert(TRUNCATE_TEXT(unit, 1) == unit)
		assert(TRUNCATE_TEXT(unit:rep(2), 1) == "…")
		assert(TRUNCATE_TEXT(unit:rep(121), 120) == unit:rep(119) .. "…")
		for _, limit in ipairs({ 0, -1 }) do
			assert(TRUNCATE_TEXT(unit:rep(4), limit) == unit:rep(4))
		end
		assert(TRUNCATE_TEXT(unit:rep(4), nil) == unit:rep(4))
	end
	assert(TRUNCATE_TEXT(nil, 3) == "")
	assert(TRUNCATE_TEXT("", 3) == "")
	assert(TRUNCATE_TEXT("a\255bc", 3) == "a\255…")
	assert(TRUNCATE_TEXT("a\255b", 3) == "a\255b")
	assert(TRUNCATE_TEXT("a\255bc", 0) == "a\255bc")
	assert(TRUNCATE_TEXT("a\255bc", -1) == "a\255bc")
elseif scenario == "cpu" or scenario == "cpu_music" then
	TEST_CPU_ENABLED = true
	TEST_MUSIC_ENABLED = scenario == "cpu_music"
	local now = 0
	rawset(os, "time", function()
		return now
	end)
	dofile(bar .. "dynamic-island-sketchybar/init.lua")
	local function drain()
		for _ = 1, 10 do
			if #timers == 0 then
				return
			end
			local queued = timers
			timers = {}
			for _, timer in ipairs(queued) do
				timer[2]()
			end
		end
		error("island timers did not settle")
	end
	local music = items["island.music_title"]
	local musicHeight
	if music then
		items.musicListener.callbacks.spotify_update({ SENDER = "spotify_update" })
		drain()
		assert(music.drawing)
		musicHeight = barSettings.height
	end
	payload = "42 99.5 Sun Oct 11 09:00:00 2026 /Applications/Busy App"
	for at = 0, 120, 30 do
		now = at
		items.cpuPanicListener.callbacks.routine()
	end
	local title, detail = items["island.cpu_panic_text"], items["island.cpu_panic_detail"]
	assert(title.drawing and detail.drawing)
	if music then
		assert(not music.drawing)
	end
	assert(title.label.string:find("CPU busy", 1, true))
	assert(detail.label.string:find("Activity Monitor", 1, true))
	-- An unrelated island interrupts both lines; its older timers cannot replay the CPU notice.
	items.githubIslandListener.callbacks.github_notification({ COUNT = "1", TITLE = "Review", REPO = "khanelinix" })
	assert(not title.drawing and not detail.drawing)
	if music then
		assert(not music.drawing, "do not restore beneath the successor")
	end
	local oldTimers = timers
	timers = {}
	for _, timer in ipairs(oldTimers) do
		timer[2]()
	end
	assert(not title.drawing and not detail.drawing)
	drain()
	if music then
		assert(music.drawing, "successor must restore persistent music")
		assert(barSettings.height == musicHeight, "collapse must not overwrite restored geometry")
		assert(not items["island.github_text"].drawing)
	end
	now = 150
	items.cpuPanicListener.callbacks.routine()
	assert(not title.drawing and not detail.drawing)
elseif scenario == "meter" then
	TEST_METER_ENABLED = true
	TEST_MUSIC_ENABLED = true
	local island = bar .. "dynamic-island-sketchybar/"
	local cfg = dofile(island .. "config.lua")
	dofile(island .. "init.lua")
	local function drain()
		for _ = 1, 10 do
			if #timers == 0 then
				return
			end
			local queued = timers
			timers = {}
			for _, timer in ipairs(queued) do
				timer[2]()
			end
		end
		error("island timers did not settle")
	end
	local music = assert(items["island.music_title"])
	items.musicListener.callbacks.spotify_update({ SENDER = "spotify_update" })
	drain()
	assert(music.drawing)
	local musicHeight = barSettings.height

	local volIcon = assert(items["island.volume_icon"])
	local volBar = assert(items["island.volume_bar"])
	items.volumeChangeListener.callbacks.volume_change({ INFO = "50" })
	assert(volIcon.drawing and volBar.drawing)
	assert(volBar.width > 0)
	assert(not music.drawing, "volume meter must hide persistent music")

	items.volumeChangeListener.callbacks.volume_change({ INFO = "0" })
	assert(volIcon.drawing and volBar.drawing)
	assert(volBar.width == 0)
	assert(volIcon.icon.string == cfg.icons.volume.muted)

	local brightIcon = assert(items["island.brightness_icon"])
	local brightBar = assert(items["island.brightness_bar"])
	items.brightnessChangeListener.callbacks.brightness_change({ INFO = "75" })
	assert(not volIcon.drawing and not volBar.drawing, "brightness meter must clear volume meter")
	assert(brightIcon.drawing and brightBar.drawing)
	assert(brightBar.width > 0)
	assert(not music.drawing, "brightness meter must keep persistent music hidden")

	drain()
	assert(not brightIcon.drawing and not brightBar.drawing)
	assert(music.drawing, "persistent music must restore after meter sequence")
	assert(barSettings.height == musicHeight, "collapse must not overwrite restored music geometry")
elseif scenario == "clipboard" then
	local island = bar .. "dynamic-island-sketchybar/"
	local cfg = dofile(island .. "config.lua")
	local prefix = cfg.icons.clipboard.copied .. " Copied: "
	local function preview(text, limit, expected)
		TEST_PREVIEW_LIMIT = limit
		items, timers = {}, {}
		dofile(island .. "init.lua")
		local listener, display = items.clipboardListener, items["island.clipboard_text"]
		local function poll(value)
			payload = value
			listener.callbacks.routine()
		end
		poll(nil)
		poll("")
		assert(display.label.string == nil)
		-- First nonempty clipboard value seeds the cache without an alert.
		poll(limit > 0 and "!" or "baseline")
		assert(display.label.string == nil)
		poll(text)
		assert(display.label.string == prefix .. expected, "clipboard limit " .. limit)
		if limit > 0 and utf8.len(text) then
			assert(utf8.len(expected) <= limit)
		end
	end
	for _, unit in ipairs({ "a", "é", "日", "😀" }) do
		for _, limit in ipairs({ 1, 3, 120 }) do
			preview(unit:rep(limit + 1), limit, unit:rep(limit - 1) .. "…")
			preview(unit:rep(limit), limit, unit:rep(limit))
			preview(unit, limit, unit)
		end
		-- Nonpositive limits keep the existing byte-slicing contract, even for UTF-8.
		preview(unit:rep(4), 0, unit:rep(4) .. "…")
		local bytes = unit:rep(4)
		preview(bytes, -1, bytes:sub(1, -2) .. "…")
	end
	preview("a\255bc", 1, "…")
	preview("a\255bc", 3, "a\255…")
	preview("a\255b", 3, "a\255b")
	preview("a\255bc", 120, "a\255bc")
	preview("a\255bc", 0, "a\255bc…")
	preview("a\255bc", -1, "a\255b…")
else
	error("unknown scenario: " .. scenario)
end
print("PASS " .. scenario)
