#!/usr/bin/env lua

local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")
local tailscale_config = require("helpers.tailscale_config")

Sbar.add("event", "tailscale_update")

local popup_width = 304
local tailscale_cli = not IS_EMPTY(tailscale_config.cli) and tailscale_config.cli or "tailscale"
local refresh_in_flight = false
local refresh_pending = false
local toggle_in_flight = false
local current_state_kind = "unavailable"
local current_running = false

local row_values = {
	tailnet = "",
	ip = "",
	dns = "",
}

local tailscale = Sbar.add("item", "tailscale", {
	position = "right",
	align = "right",
	update_freq = 30,
	icon = {
		drawing = true,
		string = icons.tailscale.disconnected,
		color = colors.red,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.default,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.control_icon,
		},
	},
	label = {
		drawing = false,
	},
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local refresh_status
local toggle_connection

local controller = popup.new(tailscale, {
	on_open = function()
		if refresh_status then
			refresh_status()
		end
	end,
	on_right_click = function()
		if toggle_connection then
			toggle_connection()
		end
	end,
})

local header_item = controller:add_header("tailscale.header", popup_width, {
	icon = icons.lock,
	icon_color = colors.cyan,
	title = "Tailscale",
	summary = "Loading…  ↗",
	icon_ratio = 0.50,
	on_click = function()
		Sbar.exec("open -a Tailscale", function() end)
		controller:close()
	end,
	on_right_click = function()
		if refresh_status then
			refresh_status()
		end
	end,
})

controller:add_separator("tailscale.rule", popup_width)

local toggle_row = controller:add_kv_row("tailscale.toggle", popup_width, {
	icon = icons.power_sf,
	key = "Connection",
	key_color = colors.text,
	value = "Off",
	value_color = colors.subtext0,
	left_width = 160,
})

toggle_row:subscribe("mouse.clicked", function()
	if toggle_connection then
		toggle_connection()
	end
end)

local function truncate_text(value, max_length)
	local text = tostring(value or "")
	if type(TRUNCATE_TEXT) == "function" then
		return TRUNCATE_TEXT(text, max_length)
	end
	if #text > max_length then
		return text:sub(1, max_length - 1) .. "…"
	end
	return text
end

local function display_value(value, max_length)
	if IS_EMPTY(value) then
		return "—", colors.subtext0
	end
	if max_length then
		return truncate_text(value, max_length), colors.text
	end
	return value, colors.text
end

local function make_copy_row(field_key, icon_string, label_title, max_length)
	local row = controller:add_kv_row("tailscale." .. field_key, popup_width, {
		icon = icon_string,
		key = label_title,
		key_color = colors.subtext0,
		value = "—",
		value_color = colors.subtext0,
		left_width = 120,
	})
	row:subscribe("mouse.clicked", function()
		local value = row_values[field_key]
		if IS_EMPTY(value) then
			logger.warn("tailscale", "copy_label_empty", { field = field_key })
			return
		end
		logger.debug("tailscale", "copy_label", { field = field_key })
		popup.copy_with_feedback(row, value, function()
			local current_display, current_color = display_value(row_values[field_key], max_length)
			row:set({
				label = {
					string = current_display,
					color = current_color,
				},
			})
		end)
	end)
	return {
		item = row,
		max_length = max_length,
	}
end

local rows = {
	tailnet = make_copy_row("tailnet", icons.wifi_ip, "Tailnet", 22),
	ip = make_copy_row("ip", icons.wifi_host, "Tailscale IP"),
	dns = make_copy_row("dns", icons.wifi_router, "MagicDNS", 22),
}

local peers_row = controller:add_kv_row("tailscale.peers", popup_width, {
	icon = icons.activity,
	key = "Peers",
	key_color = colors.subtext0,
	value = "—",
	value_color = colors.subtext0,
	left_width = 120,
	interactive = false,
})

local detail_row = controller:add_kv_row("tailscale.detail", popup_width, {
	icon = icons.git.alert,
	key = "Notice",
	key_color = colors.subtext0,
	value = "—",
	value_color = colors.subtext0,
	left_width = 120,
	interactive = false,
	drawing = false,
})

controller:add_width_floor("tailscale.width_floor", popup_width)

local function primary_ipv4(self_info)
	if type(self_info) ~= "table" or type(self_info.TailscaleIPs) ~= "table" then
		return ""
	end
	local first = ""
	for _, addr in ipairs(self_info.TailscaleIPs) do
		if type(addr) == "string" and addr ~= "" then
			if first == "" then
				first = addr
			end
			if addr:match("^%d+%.%d+%.%d+%.%d+$") then
				return addr
			end
		end
	end
	return first
end

local function trim_dns_name(dns_name)
	if type(dns_name) ~= "string" then
		return ""
	end
	return (dns_name:gsub("%.+$", ""))
end

local function count_peers(peer_map)
	if type(peer_map) ~= "table" then
		return nil, nil
	end
	local total = 0
	local online = 0
	for _, peer in pairs(peer_map) do
		if type(peer) == "table" then
			total = total + 1
			if peer.Online == true then
				online = online + 1
			end
		end
	end
	return online, total
end

local function active_exit_node(data)
	local status = type(data.ExitNodeStatus) == "table" and data.ExitNodeStatus or nil
	if status == nil then
		return ""
	end
	local target_id = type(status.ID) == "string" and status.ID or ""
	if target_id ~= "" and type(data.Peer) == "table" then
		for _, peer in pairs(data.Peer) do
			if type(peer) == "table" and peer.ID == target_id then
				local dns = trim_dns_name(peer.DNSName)
				if dns ~= "" then
					return dns:match("^([^.]+)") or dns
				end
				if type(peer.HostName) == "string" and peer.HostName ~= "" then
					return peer.HostName
				end
			end
		end
	end
	if type(status.TailscaleIPs) == "table" and type(status.TailscaleIPs[1]) == "string" then
		return (status.TailscaleIPs[1]:gsub("/.*$", ""))
	end
	return target_id
end

local function relevant_health_notice(health, backend_state)
	if type(health) ~= "table" then
		return ""
	end
	for _, msg in ipairs(health) do
		if type(msg) == "string" and msg ~= "" then
			if not (backend_state == "Stopped" and msg == "Tailscale is stopped.") then
				return msg
			end
		end
	end
	return ""
end

local function classify_status(data)
	if type(data) ~= "table" then
		return {
			kind = "unavailable",
			running = false,
			icon = icons.tailscale.disconnected,
			color = colors.red,
			label = "Unavailable",
		}
	end

	local backend = type(data.BackendState) == "string" and data.BackendState or ""
	local self_info = type(data.Self) == "table" and data.Self or {}

	if backend == "Running" then
		if self_info.Online == true then
			return {
				kind = "connected",
				running = true,
				icon = icons.tailscale.connected,
				color = colors.cyan,
				label = "Connected",
			}
		end
		return {
			kind = "warning",
			running = true,
			icon = icons.tailscale.warning,
			color = colors.yellow,
			label = "Offline",
		}
	end

	if backend == "Starting" then
		return {
			kind = "warning",
			running = true,
			icon = icons.tailscale.warning,
			color = colors.yellow,
			label = "Starting",
		}
	end

	if backend == "NeedsLogin" then
		return {
			kind = "warning",
			running = false,
			icon = icons.tailscale.warning,
			color = colors.yellow,
			label = "Needs Login",
		}
	end

	if backend == "NeedsMachineAuth" then
		return {
			kind = "warning",
			running = false,
			icon = icons.tailscale.warning,
			color = colors.yellow,
			label = "Needs Auth",
		}
	end

	if backend == "Stopped" or backend == "NoState" then
		return {
			kind = "disconnected",
			running = false,
			icon = icons.tailscale.disconnected,
			color = colors.red,
			label = "Stopped",
		}
	end

	return {
		kind = "warning",
		running = false,
		icon = icons.tailscale.warning,
		color = colors.yellow,
		label = backend ~= "" and backend or "Unknown",
	}
end

local function render_status(data)
	local state = classify_status(data)
	current_state_kind = state.kind
	current_running = state.running

	local tailnet = ""
	local ip = ""
	local dns = ""
	local peers_text = "—"
	local peers_color = colors.subtext0
	local notice_key = ""
	local notice_value = ""
	local notice_color = colors.yellow

	if type(data) == "table" then
		local current_tailnet = type(data.CurrentTailnet) == "table" and data.CurrentTailnet or nil
		if current_tailnet and type(current_tailnet.Name) == "string" then
			tailnet = current_tailnet.Name
		end
		ip = primary_ipv4(data.Self)
		dns = trim_dns_name(type(data.Self) == "table" and data.Self.DNSName or nil)

		local online, total = count_peers(data.Peer)
		if online ~= nil then
			peers_text = string.format("%d/%d online", online, total)
			peers_color = colors.text
		end

		local exit_node = active_exit_node(data)
		local health_msg = relevant_health_notice(data.Health, data.BackendState)
		if exit_node ~= "" then
			notice_key = "Exit Node"
			notice_value = truncate_text(exit_node, 20)
			notice_color = colors.cyan
		elseif health_msg ~= "" then
			notice_key = "Notice"
			notice_value = truncate_text(health_msg, 20)
			notice_color = colors.yellow
		end
	end

	row_values.tailnet = tailnet
	row_values.ip = ip
	row_values.dns = dns

	tailscale:set({
		icon = {
			string = state.icon,
			color = state.color,
		},
	})

	header_item:set({
		icon = {
			string = icons.lock .. "  Tailscale",
			color = state.color,
		},
		label = {
			string = state.label .. "  ↗",
			color = state.color,
		},
	})

	local toggle_text = state.running and "On" or (state.kind == "unavailable" and "Open App" or "Off")
	toggle_row:set({
		icon = {
			color = state.running and colors.cyan or colors.text,
		},
		label = {
			string = toggle_text,
			color = state.running and colors.cyan or colors.subtext0,
		},
	})

	for key, entry in pairs(rows) do
		local text, color = display_value(row_values[key], entry.max_length)
		entry.item:set({
			label = {
				string = text,
				color = color,
			},
		})
	end

	peers_row:set({
		label = {
			string = peers_text,
			color = peers_color,
		},
	})

	if notice_value ~= "" then
		detail_row:set({
			drawing = true,
			icon = {
				string = icons.git.alert .. "  " .. notice_key,
			},
			label = {
				string = notice_value,
				color = notice_color,
			},
		})
	else
		detail_row:set({
			drawing = false,
		})
	end
end

refresh_status = function()
	if IS_SYSTEM_SLEEPING then
		return
	end
	if refresh_in_flight then
		refresh_pending = true
		return
	end

	refresh_in_flight = true
	Sbar.exec(SHELL_QUOTE(tailscale_cli) .. " status --json 2>/dev/null", function(data)
		refresh_in_flight = false
		if IS_SYSTEM_SLEEPING then
			refresh_pending = false
			return
		end

		if type(data) ~= "table" then
			logger.debug("tailscale", "status_unavailable", { payload_type = type(data) })
			render_status(nil)
		else
			logger.debug("tailscale", "status_updated", {
				backend = tostring(data.BackendState or ""),
				online = type(data.Self) == "table" and data.Self.Online == true or false,
			})
			render_status(data)
		end

		if refresh_pending then
			refresh_pending = false
			refresh_status()
		end
	end)
end

toggle_connection = function()
	if toggle_in_flight then
		return
	end

	if current_state_kind == "unavailable" then
		toggle_in_flight = true
		logger.debug("tailscale", "open_app_requested", {})
		toggle_row:set({
			label = {
				string = "Opening…",
				color = colors.yellow,
			},
		})
		Sbar.exec("open -a Tailscale", function()
			toggle_in_flight = false
			DELAY(2, refresh_status)
		end)
		return
	end

	toggle_in_flight = true
	local subcommand = current_running and "down" or "up"
	local pending_text = current_running and "Disconnecting…" or "Connecting…"
	logger.debug("tailscale", "toggle_requested", { subcommand = subcommand })

	toggle_row:set({
		label = {
			string = pending_text,
			color = colors.yellow,
		},
	})

	Sbar.exec(SHELL_QUOTE(tailscale_cli) .. " " .. subcommand .. " >/dev/null 2>&1", function()
		toggle_in_flight = false
		refresh_status()
		DELAY(1.5, refresh_status)
	end)
end

tailscale:subscribe({
	"routine",
	"forced",
	"wifi_change",
	"tailscale_update",
	"system_woke_debounced",
}, function()
	refresh_status()
end)

refresh_status()

return tailscale
