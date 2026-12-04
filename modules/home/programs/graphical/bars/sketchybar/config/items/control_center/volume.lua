#!/usr/bin/env lua

local colors = require("helpers.colors")
local icons = require("helpers.icons")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 300
local current_volume = 0
local is_muted = false
local slider_visible = false
local refresh_in_flight = false
local last_device_raw = nil
local scroll_generation = 0
local pending_volume = nil

local volume = {}

volume.slider = Sbar.add("slider", "volume.slider", 100, {
	position = "right",
	updates = true,
	label = { drawing = false },
	icon = { drawing = false },
	slider = {
		highlight_color = colors.blue,
		width = settings.spacing.none,
		background = {
			height = settings.dimensions.slider_height,
			corner_radius = settings.dimensions.slider_corner_radius,
			color = colors.bg2,
		},
		knob = {
			string = "􀀁",
			drawing = false,
		},
	},
})

volume.icon = Sbar.add("item", "volume.icon", {
	position = "right",
	background = {
		padding_left = settings.spacing.row_gap,
		padding_right = settings.spacing.tight,
	},
	icon = {
		drawing = false,
		string = icons.volume._100,
		width = settings.spacing.none,
		align = "left",
		color = colors.overlay0,
		padding_left = settings.spacing.compact,
		padding_right = settings.spacing.none,
		font = {
			family = settings.font,
			style = "Regular",
			size = settings.font_sizes.control_icon,
		},
	},
	label = {
		width = settings.widths.volume_label,
		align = "left",
		color = colors.text,
		padding_left = settings.spacing.none,
		padding_right = settings.spacing.tight,
		font = {
			family = settings.font,
			style = "Regular",
			size = settings.font_sizes.control_icon,
		},
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local function trim(value)
	return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function truncate_text(value, limit)
	if type(TRUNCATE_TEXT) == "function" then
		return TRUNCATE_TEXT(value, limit)
	end
	local text = tostring(value or "")
	if #text <= limit then
		return text
	end
	return text:sub(1, math.max(1, limit - 1)) .. "…"
end

local function volume_icon_for(vol, muted)
	if muted or vol <= 0 then
		return icons.volume._0
	end
	if vol > 60 then
		return icons.volume._100
	end
	if vol > 30 then
		return icons.volume._66
	end
	if vol > 10 then
		return icons.volume._33
	end
	return icons.volume._10
end

local function apply_bar_icon()
	local glyph = volume_icon_for(current_volume, is_muted)
	volume.icon:set({
		icon = {
			drawing = glyph ~= icons.volume._0,
		},
		label = {
			string = glyph,
			color = is_muted and colors.red or colors.text,
		},
	})
end

local function sync_popup_summary()
	local vol_icon = volume_icon_for(current_volume, is_muted)
	local summary = (is_muted and "Muted" or (tostring(current_volume) .. "%")) .. " · Sound  ↗"
	Sbar.set("volume.header", {
		icon = {
			string = vol_icon .. "  Audio",
			color = is_muted and colors.red or colors.blue,
		},
		label = {
			string = summary,
		},
	})
	Sbar.set("volume.mute", {
		label = {
			string = is_muted and "On" or "Off",
			color = is_muted and colors.red or colors.subtext0,
		},
	})
end

local function sync_popup_inline()
	Sbar.set("volume.inline", {
		label = {
			string = slider_visible and "Shown" or "Hidden",
			color = slider_visible and colors.blue or colors.subtext0,
		},
	})
end

local function device_glyph(kind, name)
	if kind == "in" then
		return icons.audio.mic
	end
	local lower = string.lower(tostring(name or ""))
	if
		lower:find("airpod", 1, true)
		or lower:find("headphone", 1, true)
		or lower:find("buds", 1, true)
		or lower:find("beats", 1, true)
	then
		return icons.audio.headphones
	end
	return icons.audio.speaker
end

local function parse_volume_settings(raw)
	local vol = tonumber(tostring(raw or ""):match("output volume:(%d+)"))
	local muted_token = tostring(raw or ""):match("output muted:(%a+)")
	if vol ~= nil then
		current_volume = vol
		volume.slider:set({ slider = { percentage = current_volume } })
	end
	if muted_token ~= nil then
		is_muted = (muted_token == "true")
	end
	apply_bar_icon()
	sync_popup_summary()
end

local function animate_slider_width(width)
	slider_visible = width > settings.spacing.none
	Sbar.animate("tanh", settings.animation.default_duration, function()
		volume.slider:set({ slider = { width = width } })
	end)
end

local function toggle_inline_slider()
	if slider_visible then
		logger.debug("volume", "slider_hidden", {})
		animate_slider_width(settings.spacing.none)
	else
		logger.debug("volume", "slider_shown", {})
		animate_slider_width(settings.widths.volume_slider)
	end
	sync_popup_inline()
end

local refresh_volume_popup
local controller

local function toggle_mute()
	Sbar.exec(
		"osascript -e 'set mutedNow to output muted of (get volume settings)' -e 'set volume output muted (not mutedNow)' -e 'get volume settings' 2>/dev/null",
		function(output)
			parse_volume_settings(output)
			if controller and controller.is_open and refresh_volume_popup then
				refresh_volume_popup()
			end
		end
	)
end

local function sync_volume_settings(refresh_if_open)
	Sbar.exec("osascript -e 'get volume settings' 2>/dev/null", function(output)
		parse_volume_settings(output)
		if refresh_if_open and controller and controller.is_open and refresh_volume_popup then
			refresh_volume_popup()
		end
	end)
end

controller = popup.new(volume.icon, {
	on_open = function()
		sync_volume_settings(false)
		if refresh_volume_popup then
			refresh_volume_popup()
		end
	end,
	on_left_click = function(env)
		if env and env.BUTTON == "other" then
			if controller.is_pinned then
				controller:close()
			else
				controller.is_pinned = true
				controller:open()
			end
			return
		end
		toggle_inline_slider()
	end,
	on_right_click = function()
		toggle_mute()
	end,
})

local function parse_devices(raw)
	local outputs, inputs = {}, {}
	for line in tostring(raw or ""):gmatch("[^\r\n]+") do
		local kind, id_str, active_flag, name = line:match("^(%a+)\t([^\t]+)\t([01])\t(.+)$")
		local id_num = tonumber(id_str)
		local clean_name = trim(name)
		if id_num ~= nil and clean_name ~= "" then
			local entry = {
				id = id_num,
				active = active_flag == "1",
				name = clean_name,
			}
			if kind == "out" then
				table.insert(outputs, entry)
			elseif kind == "in" then
				table.insert(inputs, entry)
			end
		end
	end
	return outputs, inputs
end

local function render_volume_popup(outputs, inputs)
	local vol_icon = volume_icon_for(current_volume, is_muted)
	local summary = (is_muted and "Muted" or (tostring(current_volume) .. "%")) .. " · Sound  ↗"

	controller:clear()
	controller:add_header("volume.header", popup_width, {
		icon = vol_icon,
		icon_color = is_muted and colors.red or colors.blue,
		title = "Audio",
		summary = summary,
		icon_ratio = 0.44,
		on_click = function()
			Sbar.exec("open 'x-apple.systempreferences:com.apple.Sound-Settings.extension'", function() end)
			controller:close()
		end,
		on_right_click = function()
			toggle_mute()
		end,
	})

	controller:add_separator("volume.rule", popup_width)

	local mute_row = controller:add_kv_row("volume.mute", popup_width, {
		key = "Mute Output",
		value = is_muted and "On" or "Off",
		value_color = is_muted and colors.red or colors.subtext0,
		left_width = 164,
	})
	mute_row:subscribe("mouse.clicked", function()
		toggle_mute()
	end)

	local slider_row = controller:add_kv_row("volume.inline", popup_width, {
		key = "Inline Slider",
		value = slider_visible and "Shown" or "Hidden",
		value_color = slider_visible and colors.blue or colors.subtext0,
		left_width = 164,
	})
	slider_row:subscribe("mouse.clicked", function()
		toggle_inline_slider()
	end)

	local function append_device_group(kind, title, devices)
		controller:add_spacer(controller:next_name("spacer"), popup_width, settings.spacing.tight)
		controller:add_section_header(controller:next_name(kind .. "_title"), popup_width, {
			title = title,
			color = colors.blue,
		})
		if #devices == 0 then
			controller:add_item_row(controller:next_name(kind .. "_empty"), popup_width, {
				icon = icons.loading,
				icon_color = colors.overlay1,
				label = "No devices reported",
				label_color = colors.subtext0,
				interactive = false,
			})
			return
		end

		local switch_type = (kind == "in") and "input" or "output"
		for _, dev in ipairs(devices) do
			local row = controller:add_item_row(controller:next_name(kind), popup_width, {
				icon = dev.active and icons.checkmark or device_glyph(kind, dev.name),
				icon_color = dev.active and colors.green or colors.blue,
				label = truncate_text(dev.name, 28),
				label_color = dev.active and colors.green or colors.text,
				label_style = dev.active and "Bold" or "Medium",
			})
			row:subscribe("mouse.clicked", function()
				Sbar.exec(
					string.format("SwitchAudioSource -i %d -t %s >/dev/null 2>&1", dev.id, switch_type),
					function()
						DELAY(settings.animation.reveal_delay, function()
							if kind == "out" then
								sync_volume_settings(true)
							else
								refresh_volume_popup()
							end
						end)
					end
				)
			end)
		end
	end

	append_device_group("out", "Output Devices", outputs)
	append_device_group("in", "Input Devices", inputs)
	controller:add_width_floor("volume.width_floor", popup_width)
end

render_volume_popup({}, {})

refresh_volume_popup = function()
	if IS_SYSTEM_SLEEPING or refresh_in_flight then
		return
	end
	refresh_in_flight = true
	Sbar.exec(
		[[cur_out=$(SwitchAudioSource -c -t output -f json 2>/dev/null | jq -r '.id // ""' || true)
cur_in=$(SwitchAudioSource -c -t input -f json 2>/dev/null | jq -r '.id // ""' || true)
SwitchAudioSource -a -t output -f json 2>/dev/null | jq -r --arg cur "$cur_out" '"out\t" + (.id|tostring) + "\t" + (if (.id|tostring)==$cur then "1" else "0" end) + "\t" + .name' || true
SwitchAudioSource -a -t input -f json 2>/dev/null | jq -r --arg cur "$cur_in" '"in\t" + (.id|tostring) + "\t" + (if (.id|tostring)==$cur then "1" else "0" end) + "\t" + .name' || true]],
		function(raw)
			refresh_in_flight = false
			if raw == last_device_raw then
				sync_popup_summary()
				sync_popup_inline()
				return
			end
			last_device_raw = raw
			local outputs, inputs = parse_devices(raw)
			render_volume_popup(outputs, inputs)
		end
	)
end

local function step_volume(env)
	local delta = tonumber(env and env.SCROLL_DELTA)
	if delta == nil or delta == 0 then
		return
	end
	local step = (delta > 0 and 1 or -1) * math.max(1, math.floor(math.abs(delta) + 0.5)) * 4
	local base = pending_volume or current_volume
	pending_volume = math.max(0, math.min(100, base + step))
	current_volume = pending_volume
	is_muted = false
	volume.slider:set({ slider = { percentage = current_volume } })
	apply_bar_icon()
	sync_popup_summary()

	scroll_generation = scroll_generation + 1
	local generation = scroll_generation
	DELAY(0.08, function()
		if generation ~= scroll_generation or pending_volume == nil then
			return
		end
		local target = pending_volume
		pending_volume = nil
		Sbar.exec("osascript -e 'set volume output volume " .. tostring(target) .. " without output muted'")
	end)
end

volume.slider:subscribe("mouse.clicked", function(env)
	local pct = tonumber(env and env.PERCENTAGE)
	if pct == nil then
		return
	end
	current_volume = math.max(0, math.min(100, math.floor(pct + 0.5)))
	is_muted = false
	apply_bar_icon()
	sync_popup_summary()
	logger.debug("volume", "slider_set", { percentage = tostring(current_volume) })
	Sbar.exec("osascript -e 'set volume output volume " .. tostring(current_volume) .. " without output muted'")
end)

volume.slider:subscribe("volume_change", function(env)
	local new_volume = tonumber(env.INFO)
	if new_volume == nil then
		logger.warn("volume", "invalid_volume", { payload = tostring(env.INFO) })
		return
	end

	pending_volume = nil
	if new_volume == 0 then
		sync_volume_settings(false)
		return
	end

	current_volume = new_volume
	is_muted = false
	volume.slider:set({ slider = { percentage = new_volume } })
	apply_bar_icon()
	sync_popup_summary()
	logger.debug("volume", "volume_changed", { volume = new_volume, icon = volume_icon_for(new_volume, is_muted) })
end)

volume.icon:subscribe("mouse.scrolled", step_volume)
volume.slider:subscribe("mouse.scrolled", step_volume)
volume.icon:subscribe("system_woke_debounced", function()
	sync_volume_settings(false)
end)

sync_volume_settings(false)

return volume
