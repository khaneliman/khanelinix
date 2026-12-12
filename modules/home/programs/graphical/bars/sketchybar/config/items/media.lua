#!/usr/bin/env lua

local utf8 = require("utf8")
local colors = require("helpers.colors")
local icons = require("helpers.icons")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 296
local bar_label_limit = 36
local whitelist = {
	["Spotify"] = true,
	["Music"] = true,
}

local current_app = "Music"
local current_artist = ""
local current_title = ""
local is_playing = false
local request_generation = 0

Sbar.add("event", "apple_music_update", "com.apple.Music.playerInfo")
Sbar.add("event", "spotify_update", "com.spotify.client.PlaybackStateChanged")

local media = Sbar.add("item", "media", {
	drawing = false,
	icon = {
		string = icons.media.music,
		color = colors.blue,
		font = {
			family = settings.font,
			style = "Medium",
			size = settings.font_sizes.control_icon,
			features = settings.font_features,
		},
	},
	label = {
		font = { style = "Medium" },
	},
	position = "center",
	popup = {
		align = "center",
		height = settings.spacing.none,
	},
	updates = true,
})

local function trim(value)
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function shell_quote(value)
	if type(SHELL_QUOTE) == "function" then
		return SHELL_QUOTE(value)
	end
	return "'" .. tostring(value or ""):gsub("'", "'\\''") .. "'"
end

local controller
local refresh_from_player

local function run_transport(verb)
	local target_app = whitelist[current_app] and current_app or "Music"
	local script = string.format('tell application "%s" to %s', target_app, verb)
	Sbar.exec("osascript -e " .. shell_quote(script) .. " >/dev/null 2>&1", function()
		if refresh_from_player then
			DELAY(0.15, function()
				refresh_from_player(target_app)
			end)
		end
	end)
end

controller = popup.new(media, {
	align = "center",
	on_open = function()
		if refresh_from_player then
			refresh_from_player(whitelist[current_app] and current_app or nil)
		end
	end,
	on_left_click = function(env)
		if env and env.BUTTON == "other" then
			run_transport("next track")
			return
		end
		if controller.is_pinned then
			controller:close()
		else
			controller.is_pinned = true
			controller:open()
		end
	end,
	on_right_click = function()
		run_transport("playpause")
	end,
})

local header_item = controller:add_header("media.header", popup_width, {
	icon = icons.media.music,
	icon_color = colors.blue,
	title = "Now Playing",
	summary = "Music  ↗",
	icon_ratio = 0.54,
	on_click = function()
		local target_app = whitelist[current_app] and current_app or "Music"
		Sbar.exec("open -a " .. shell_quote(target_app), function() end)
		controller:close()
	end,
	on_right_click = function()
		run_transport("playpause")
	end,
})

controller:add_separator("media.rule", popup_width)

local track_row = controller:add_kv_row("media.track", popup_width, {
	key = "Track",
	value = "—",
	left_width = 96,
})

local artist_row = controller:add_kv_row("media.artist", popup_width, {
	key = "Artist",
	value = "—",
	left_width = 96,
})

controller:add_separator("media.controls_rule", popup_width)

local playpause_row = controller:add_item_row("media.playpause", popup_width, {
	icon = icons.media.play,
	icon_color = colors.blue,
	label = "Play / Pause",
})
playpause_row:subscribe("mouse.clicked", function()
	run_transport("playpause")
end)

local next_row = controller:add_item_row("media.next", popup_width, {
	icon = icons.media.next,
	icon_color = colors.blue,
	label = "Next Track",
})
next_row:subscribe("mouse.clicked", function()
	run_transport("next track")
end)

local prev_row = controller:add_item_row("media.prev", popup_width, {
	icon = icons.media.prev,
	icon_color = colors.blue,
	label = "Previous Track",
})
prev_row:subscribe("mouse.clicked", function()
	run_transport("previous track")
end)

controller:add_width_floor("media.width_floor", popup_width)

local function display_track()
	return current_title ~= "" and TRUNCATE_TEXT(current_title, 24) or "—"
end

local function display_artist()
	return current_artist ~= "" and TRUNCATE_TEXT(current_artist, 24) or "—"
end

local function sync_popup_rows()
	header_item:set({
		icon = {
			color = is_playing and colors.green or colors.blue,
		},
		label = {
			string = (whitelist[current_app] and current_app or "Music") .. "  ↗",
		},
	})
	track_row:set({
		label = {
			string = display_track(),
			color = colors.text,
		},
	})
	artist_row:set({
		label = {
			string = display_artist(),
			color = colors.subtext0,
		},
	})
	playpause_row:set({
		icon = {
			string = is_playing and icons.media.pause or icons.media.play,
		},
		label = {
			string = is_playing and "Pause" or "Play",
		},
	})
end

track_row:subscribe("mouse.clicked", function()
	local full_text = current_artist ~= "" and (current_artist .. " - " .. current_title) or current_title
	popup.copy_with_feedback(track_row, full_text, function()
		track_row:set({
			label = {
				string = display_track(),
				color = colors.text,
			},
		})
	end)
end)

artist_row:subscribe("mouse.clicked", function()
	popup.copy_with_feedback(artist_row, current_artist, function()
		artist_row:set({
			label = {
				string = display_artist(),
				color = colors.subtext0,
			},
		})
	end)
end)

local function apply_media_state(app, playing, artist, title)
	current_app = whitelist[app] and app or "Music"
	is_playing = playing == true
	current_artist = trim(artist)
	current_title = trim(title)

	local label = current_app
	if current_artist ~= "" and current_title ~= "" then
		local title_length = utf8.len(current_title) or #current_title
		local artist_limit = math.max(16, bar_label_limit - 2 - title_length)
		label = TRUNCATE_TEXT(current_artist, artist_limit) .. ": " .. current_title
	elseif current_title ~= "" then
		label = current_title
	elseif current_artist ~= "" then
		label = current_artist
	end
	media:set({
		drawing = is_playing,
		label = TRUNCATE_TEXT(label, bar_label_limit),
	})
	sync_popup_rows()
end

local function player_query_script(preferred_app)
	local candidates = preferred_app and { preferred_app } or { "Spotify", "Music" }
	local blocks = {}
	for _, app in ipairs(candidates) do
		table.insert(
			blocks,
			string.format(
				[[
if application "%s" is running then
	tell application "%s"
		set st to player state as string
		if st is "playing" then
			set t to current track
			return "%s|||" & st & "|||" & (artist of t) & "|||" & (name of t)
		end if
	end tell
end if]],
				app,
				app,
				app
			)
		)
	end
	return "try\n" .. table.concat(blocks, "\n") .. '\nreturn "stopped|||"\non error\nreturn "stopped|||"\nend try'
end

refresh_from_player = function(preferred_app)
	if IS_SYSTEM_SLEEPING then
		return
	end
	local script = player_query_script(preferred_app)
	Sbar.exec("osascript -e " .. shell_quote(script) .. " 2>/dev/null", function(raw)
		local trimmed = trim(raw)
		local app, state, artist, title = trimmed:match("^([^|]*)|||([^|]*)|||([^|]*)|||(.*)$")
		if app and state == "playing" and whitelist[app] then
			apply_media_state(app, true, artist, title)
			return
		end
		if preferred_app == nil or current_app == preferred_app then
			is_playing = false
			media:set({ drawing = false })
			sync_popup_rows()
		end
	end)
end

media:subscribe("media_change", function(env)
	if env.INFO == nil or type(env.INFO) ~= "table" then
		logger.warn("media", "invalid_payload", { payload = tostring(env.INFO) })
		return
	end

	local app = env.INFO.app
	if type(app) == "string" and whitelist[app] then
		apply_media_state(app, env.INFO.state == "playing", env.INFO.artist, env.INFO.title)
	else
		is_playing = false
		media:set({ drawing = false })
		sync_popup_rows()
		logger.debug("media", "ignored_app", { app = tostring(app) })
	end
end)

media:subscribe({ "apple_music_update", "spotify_update", "system_woke_debounced" }, function(env)
	if IS_SYSTEM_SLEEPING then
		return
	end
	local sender = env and env.SENDER or ""
	local preferred = nil
	if sender == "spotify_update" then
		preferred = "Spotify"
	elseif sender == "apple_music_update" then
		preferred = "Music"
	end

	request_generation = request_generation + 1
	local generation = request_generation
	DELAY(0.15, function()
		if generation ~= request_generation or IS_SYSTEM_SLEEPING then
			return
		end
		refresh_from_player(preferred)
	end)
end)

refresh_from_player(nil)

return media
