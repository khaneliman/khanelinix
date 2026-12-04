#!/usr/bin/env lua

local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

return function(parent_item, popup_width, title_text, title_icon, header_text, header_color, exec_command, match_func)
	local protectedProcesses = {
		WindowServer = true,
		kernel_task = true,
		launchd = true,
		loginwindow = true,
		SystemUIServer = true,
		tccd = true,
		nix = true,
	}

	local parent_name = parent_item.name
	local metric_summary = ""
	local row_texts = {}
	local row_colors = {}
	local row_pids = {}
	local row_commands = {}
	local update_top_processes

	local controller = popup.new(parent_item, {
		on_open = function()
			if update_top_processes then
				update_top_processes()
			end
		end,
		on_right_click = function()
			if update_top_processes then
				update_top_processes()
			end
		end,
	})

	local header_item = controller:add_header(parent_name .. ".details.header", popup_width, {
		icon = title_icon or "",
		icon_color = header_color,
		title = title_text or parent_name,
		summary = "Activity  ↗",
		icon_ratio = 0.50,
		on_click = function()
			Sbar.exec("open -a 'Activity Monitor'", function() end)
			controller:close()
		end,
		on_right_click = function()
			if update_top_processes then
				update_top_processes()
			end
		end,
	})

	controller:add_separator(parent_name .. ".details.rule", popup_width)

	controller:add_row(parent_name .. ".details.columns", popup_width, {
		icon = { drawing = false },
		label = {
			string = header_text,
			font = {
				family = settings.nerd_font,
				size = settings.font_sizes.popup_label,
				style = "Bold",
				features = settings.nerd_caps_font_features,
			},
			align = "left",
			color = colors.subtext0,
			padding_left = settings.spacing.wide,
			padding_right = settings.spacing.wide,
			width = popup_width,
		},
		background = {
			height = settings.dimensions.github_popup_row_height,
		},
	}, false)

	local rows = {}
	for i = 1, 5 do
		rows[i] = controller:add_row(parent_name .. ".details." .. i, popup_width, {
			icon = { drawing = false },
			label = {
				string = "",
				font = {
					family = settings.nerd_font,
					size = settings.font_sizes.popup_label,
					style = "Regular",
					features = settings.nerd_numeric_font_features,
				},
				align = "left",
				color = colors.text,
				padding_left = settings.spacing.wide,
				padding_right = settings.spacing.wide,
				width = popup_width,
			},
			background = {
				height = settings.dimensions.github_popup_row_height,
			},
		}, true)

		rows[i]:subscribe("mouse.clicked", function(env)
			local pid = row_pids[i]
			local command = row_commands[i]
			local current_text = row_texts[i] or ""
			local restore_color = row_colors[i] or colors.text

			if env and env.BUTTON == "right" then
				if pid ~= nil and not protectedProcesses[command] then
					logger.info("process_monitor", "kill_requested", { pid = pid, command = tostring(command) })
					rows[i]:set({
						label = {
							string = "Terminating PID " .. tostring(pid) .. "…",
							color = colors.red,
						},
					})
					Sbar.exec("kill -TERM " .. pid .. " >/dev/null 2>&1 || true")
					DELAY(0.2, update_top_processes)
				else
					logger.debug("process_monitor", "kill_blocked", {
						pid = tostring(pid),
						command = tostring(command),
						button = tostring(env.BUTTON),
					})
					if command ~= nil and current_text ~= "" then
						rows[i]:set({
							label = {
								string = "Protected: " .. tostring(command),
								color = colors.yellow,
							},
						})
						DELAY(settings.animation.copy_delay, function()
							rows[i]:set({
								label = {
									string = row_texts[i] or current_text,
									color = row_colors[i] or restore_color,
								},
							})
						end)
					end
				end
				return
			end

			if pid == nil or current_text == "" then
				return
			end
			popup.copy_with_feedback(rows[i], pid .. " " .. tostring(command or ""), function()
				rows[i]:set({
					label = {
						string = row_texts[i] or current_text,
						color = row_colors[i] or restore_color,
					},
				})
			end)
		end)
	end

	controller:add_width_floor(parent_name .. ".details.width_floor", popup_width)

	update_top_processes = function()
		Sbar.exec(exec_command, function(result)
			if result == nil then
				logger.warn("process_monitor", "command_no_output", {})
				return
			end

			local lines = {}
			for line in (result or ""):gmatch("[^\r\n]+") do
				table.insert(lines, line)
			end

			logger.debug("process_monitor", "update_start", {
				parent = parent_name,
				rows = #lines,
			})

			for i, row in ipairs(rows) do
				local row_string = lines[i] or ""
				local pid, command = match_func(row_string)
				local color = protectedProcesses[command] and colors.yellow or colors.text
				row_pids[i] = pid
				row_commands[i] = command
				row_texts[i] = row_string
				row_colors[i] = color

				row:set({
					label = {
						string = row_string,
						color = color,
					},
				})
			end
		end)
	end

	return {
		update = update_top_processes,
		is_open = function()
			return controller.is_open
		end,
		close = function()
			controller:close()
		end,
		set_summary = function(value, color)
			metric_summary = tostring(value or "")
			local summary = metric_summary ~= "" and (metric_summary .. " · Activity  ↗") or "Activity  ↗"
			header_item:set({
				label = {
					string = summary,
					color = color or colors.subtext0,
				},
			})
		end,
	}
end
