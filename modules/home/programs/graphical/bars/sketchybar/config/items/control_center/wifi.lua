#!/usr/bin/env lua

local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 296
local status_refresh_in_flight = false
local details_refresh_in_flight = false

local row_values = {
	ssid = "",
	hostname = "",
	ip = "",
	mask = "",
	router = "",
}

local wifi = Sbar.add("item", "wifi", {
	position = "right",
	align = "right",
	icon = {
		string = icons.wifi,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.default,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.control_icon,
		},
	},
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	label = { drawing = false },
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local refresh_status
local refresh_popup_details

local controller = popup.new(wifi, {
	on_open = function()
		if refresh_popup_details then
			refresh_popup_details()
		end
	end,
	on_right_click = function()
		if refresh_status then
			refresh_status()
		end
		if refresh_popup_details then
			refresh_popup_details()
		end
	end,
})

local header_item = controller:add_header("wifi.header", popup_width, {
	icon = icons.wifi,
	icon_color = colors.blue,
	title = "Wi-Fi",
	summary = "Loading…  ↗",
	icon_ratio = 0.42,
	on_click = function()
		Sbar.exec("open 'x-apple.systempreferences:com.apple.wifi-settings-extension'", function() end)
		controller:close()
	end,
	on_right_click = function()
		if refresh_status then
			refresh_status()
		end
		if refresh_popup_details then
			refresh_popup_details()
		end
	end,
})

controller:add_separator("wifi.rule", popup_width)

local function display_value(value)
	if IS_EMPTY(value) then
		return "—", colors.subtext0
	end
	return value, colors.text
end

local function make_field_row(field_key, icon_string, label_title)
	local row = controller:add_kv_row("wifi." .. field_key, popup_width, {
		icon = icon_string,
		key = label_title,
		key_color = colors.subtext0,
		value = "—",
		value_color = colors.subtext0,
		left_width = 114,
	})
	row:subscribe("mouse.clicked", function()
		local value = row_values[field_key]
		if IS_EMPTY(value) then
			logger.warn("wifi", "copy_label_empty", { field = field_key })
			return
		end
		logger.debug("wifi", "copy_label", { field = field_key })
		popup.copy_with_feedback(row, value, function()
			local current_display, current_color = display_value(row_values[field_key])
			row:set({
				label = {
					string = current_display,
					color = current_color,
				},
			})
		end)
	end)
	return row
end

local rows = {
	ssid = make_field_row("ssid", icons.wifi, "Network"),
	hostname = make_field_row("hostname", icons.wifi_host, "Host"),
	ip = make_field_row("ip", icons.wifi_ip, "IP Address"),
	mask = make_field_row("mask", icons.lock, "Subnet"),
	router = make_field_row("router", icons.wifi_router, "Router"),
}

controller:add_width_floor("wifi.width_floor", popup_width)

local function truncate_summary(value)
	local text = tostring(value or "")
	if type(TRUNCATE_TEXT) == "function" then
		return TRUNCATE_TEXT(text, 18)
	end
	if #text > 18 then
		return text:sub(1, 17) .. "…"
	end
	return text
end

local function update_rows(hostname_val, ip_val, ssid_val, mask_val, router_val)
	row_values.hostname = hostname_val or ""
	row_values.ip = ip_val or ""
	row_values.ssid = ssid_val or ""
	row_values.mask = mask_val or ""
	row_values.router = router_val or ""

	for key, row in pairs(rows) do
		local text, color = display_value(row_values[key])
		row:set({
			label = {
				string = text,
				color = color,
			},
		})
	end

	local connected = not IS_EMPTY(row_values.ssid) or not IS_EMPTY(row_values.ip)
	local summary = not IS_EMPTY(row_values.ssid) and (truncate_summary(row_values.ssid) .. "  ↗")
		or (connected and "Connected  ↗" or "Offline  ↗")
	header_item:set({
		icon = {
			string = (connected and icons.wifi or icons.wifi_off) .. "  Wi-Fi",
			color = connected and colors.blue or colors.red,
		},
		label = {
			string = summary,
			color = connected and colors.subtext0 or colors.red,
		},
	})
end

refresh_status = function()
	if IS_SYSTEM_SLEEPING or status_refresh_in_flight then
		return
	end

	status_refresh_in_flight = true
	Sbar.exec("ipconfig getifaddr en0", function(ip_address)
		status_refresh_in_flight = false
		local ip_clean = (ip_address or ""):gsub("[\r\n]", "")
		local connected = (ip_clean ~= "")
		if IS_SYSTEM_SLEEPING then
			return
		end
		logger.debug("wifi", "refresh_status", { connected = connected, ip = ip_clean })
		if connected == false then
			logger.debug("wifi", "wifi_disconnected", { ip_lookup = "failed" })
		end
		wifi:set({
			icon = {
				string = connected and icons.wifi or icons.wifi_off,
			},
		})
	end)
end

refresh_popup_details = function()
	if IS_SYSTEM_SLEEPING or details_refresh_in_flight then
		return
	end

	details_refresh_in_flight = true
	logger.debug("wifi", "refresh_popup_details", {})
	Sbar.exec(
		[[
	network_name=$(networksetup -getcomputername 2>/dev/null)
	ip_address=$(ipconfig getifaddr en0 2>/dev/null || true)
	ssid=$(ipconfig getsummary en0 2>/dev/null | awk -F ' SSID : ' '/ SSID : / {print $2; exit}')
	network_info=$(networksetup -getinfo Wi-Fi 2>/dev/null)
		subnet=$(printf '%s\n' "$network_info" | awk -F ':' '/Subnet mask:/ {print $2}' | awk 'NR==1 {gsub(/^ +| +$/, "", $0); print; exit}')
		gateway=$(printf '%s\n' "$network_info" | awk -F ':' '/Router:/ {print $2}' | awk 'NR==1 {gsub(/^ +| +$/, "", $0); print; exit}')
		printf '%s\n%s\n%s\n%s\n%s\n' "$network_name" "$ip_address" "$ssid" "$subnet" "$gateway"
		]],
		function(result)
			details_refresh_in_flight = false
			if IS_EMPTY(result) then
				logger.warn("wifi", "popup_details_empty", {})
				return
			end
			local parts = {}
			-- Empty fields still occupy a line in the fixed-order shell response.
			for part in (result or ""):gmatch("([^\n]*)\n") do
				table.insert(parts, part)
			end
			update_rows(parts[1], parts[2], parts[3], parts[4], parts[5])
		end
	)
end

wifi:subscribe({ "wifi_change", "system_woke_debounced", "forced" }, refresh_status)

refresh_status()

return wifi
