#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local icons = require("helpers.icons")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local popup_width = 280
local current_op = nil
local current_runtime = ""
local current_scope = ""

local nix = Sbar.add("item", "nix", {
	position = "right",
	background = {
		padding_left = settings.spacing.compact,
		padding_right = settings.spacing.compact,
	},
	updates = true,
	label = {
		font = {
			family = settings.font,
			size = settings.font_sizes.nix_label,
			style = "Heavy",
			features = settings.caps_font_features,
		},
		color = colors.text,
		padding_left = settings.offsets.nix_label_overlap, -- Pull label left over the icon
		y_offset = settings.offsets.nix_label_y,
	},
	icon = {
		string = icons.nix,
		color = colors.blue,
		font = {
			size = settings.font_sizes.control_icon,
		},
		y_offset = settings.offsets.nix_icon_y,
	},
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
	update_freq = 300,
	drawing = false,
})

local controller = popup.new(nix, {
	on_right_click = function()
		Sbar.trigger("nix_update")
	end,
})

local nix_header = controller:add_header("nix.header", popup_width, {
	icon = icons.clock,
	icon_color = colors.blue,
	title = "Nix Store",
	summary = "Idle",
	icon_ratio = 0.56,
	on_click = function()
		Sbar.trigger("nix_update")
	end,
	on_right_click = function()
		Sbar.trigger("nix_update")
	end,
})

controller:add_separator("nix.rule", popup_width)

local nix_details = controller:add_kv_row("nix.details", popup_width, {
	key = "Elapsed",
	value = "—",
	left_width = 120,
})

nix_details:subscribe("mouse.clicked", function()
	local restore_text = current_runtime ~= "" and current_runtime or "—"
	popup.copy_with_feedback(nix_details, function()
		if not current_op then
			return ""
		end
		return string.format("Nix %s running %s (%s)", current_op, current_runtime, current_scope)
	end, function()
		nix_details:set({
			label = {
				string = restore_text,
				color = colors.text,
			},
		})
	end)
end)

local nix_stop = controller:add_item_row("nix.stop", popup_width, {
	icon = icons.power_sf,
	icon_color = colors.red,
	label = "Stop active job…",
	label_color = colors.red,
})

nix_stop:subscribe("mouse.clicked", function()
	logger.debug("nix", "manual_kill_requested", { op = tostring(current_op) })
	if current_op == "Optimize" then
		Sbar.exec(
			'osascript -e \'do shell script "pkill -f \\"nix-store --optimise\\"; pkill -f \\"fast-nix-optimise\\"" with administrator privileges\''
		)
	else
		Sbar.exec(
			'osascript -e \'do shell script "pkill -f \\"fast-nix-gc\\"; pkill -f \\"nix-collect-garbage\\"; pkill -f \\"nix store gc\\"; pkill -f \\"nh clean user\\"" with administrator privileges\''
		)
	end
	controller:close()
	Sbar.trigger("nix_update")
end)

controller:add_width_floor("nix.width_floor", popup_width)

local refresh_in_flight = false

nix:subscribe({ "forced", "system_woke_debounced", "routine", "nix_update" }, function()
	if IS_SYSTEM_SLEEPING or refresh_in_flight then
		return
	end

	refresh_in_flight = true
	logger.debug("nix", "update_start", {})
	local cmd = [[
		launchd_pid() {
			launchctl print "$1" 2>/dev/null | awk '
				/state = running/ { running = 1 }
				$1 == "pid" && $2 == "=" { pid = $3 }
				END {
					if (running && pid != "") {
						print pid
					}
				}
			'
		}

		print_status() {
			runtime=$(ps -o etime= -p "$2" | tr -d ' ')

			if [ -n "$runtime" ]; then
				printf '%s|%s|%s\n' "$1" "$runtime" "$3"
			fi
		}

		pid=$(launchd_pid system/org.nixos.nix-gc)
		if [ -n "$pid" ]; then
			print_status "GC" "$pid" "system"
			exit 0
		fi

		pid=$(launchd_pid system/org.nixos.nix-optimise)
		if [ -n "$pid" ]; then
			print_status "Optimize" "$pid" "system"
			exit 0
		fi

		pid=$(launchd_pid "gui/$(id -u)/org.nix-community.home.nh-clean")
		if [ -n "$pid" ]; then
			print_status "GC" "$pid" "user"
			exit 0
		fi

		pid=$(pgrep -f -u "$(id -u)" 'nix store gc' | head -n 1)
		if [ -n "$pid" ]; then
			print_status "GC" "$pid" "user"
		fi
	]]
	Sbar.exec(cmd, function(result)
		refresh_in_flight = false
		if IS_EMPTY(result) then
			logger.debug("nix", "no_active_jobs", {})
			current_op = nil
			current_runtime = ""
			current_scope = ""
			nix:set({ drawing = false })
			controller:close()
			return
		end

		result = result:gsub("\n", "")
		if result ~= "" then
			local op_type, runtime, scope = result:match("([^|]+)|([^|]+)|([^|]+)")
			if op_type and runtime and scope then
				local icon_color = op_type == "Optimize" and colors.yellow or colors.red
				current_op = op_type
				current_runtime = runtime
				current_scope = scope

				nix:set({
					drawing = true,
					label = op_type,
					icon = { color = icon_color },
				})
				nix_header:set({
					icon = {
						color = icon_color,
					},
					label = {
						string = op_type .. " · " .. scope,
						color = icon_color,
					},
				})
				nix_details:set({
					label = {
						string = runtime,
						color = colors.text,
					},
				})
				logger.info("nix", "job_active", { type = op_type, runtime = runtime, scope = scope })
			else
				logger.warn("nix", "parse_failed", { payload = result })
				nix:set({ drawing = false })
				controller:close()
			end
		end
	end)
end)

return nix
