#!/usr/bin/env lua

local utf8 = require("utf8")
local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")
local logger = require("helpers.logger")
local popup = require("helpers.popup")

local brew_done_marker = "__SKETCHYBAR_DONE__"
local max_visible_packages = 14
local min_popup_width = 280
local max_popup_width = 380
local last_rendered_signature = nil
local refresh_in_flight = false

local brew_outdated_cmd = table.concat({
	"env -i",
	"HOME=" .. SHELL_QUOTE(os.getenv("HOME") or ""),
	"USER=" .. SHELL_QUOTE(os.getenv("USER") or ""),
	"LOGNAME=" .. SHELL_QUOTE(os.getenv("LOGNAME") or ""),
	"TMPDIR=" .. SHELL_QUOTE(os.getenv("TMPDIR") or "/tmp"),
	"PATH=" .. SHELL_QUOTE("/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin"),
	"HOMEBREW_NO_AUTO_UPDATE=1",
	"HOMEBREW_NO_ANALYTICS=1",
	"/opt/homebrew/bin/brew outdated --quiet 2>/dev/null || true;",
	"printf %s " .. SHELL_QUOTE(brew_done_marker .. "\n"),
}, " ")

local brew = Sbar.add("item", "brew", {
	position = "right",
	background = {
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.tight,
	},
	icon = {
		string = icons.brew,
		padding_left = settings.spacing.default,
		padding_right = settings.spacing.tight,
		font = {
			family = settings.font,
			style = "Semibold",
			size = settings.font_sizes.control_icon,
		},
	},
	label = {
		string = "?",
		align = "left",
		padding_left = settings.spacing.tight,
		padding_right = settings.spacing.default,
		font = {
			features = settings.numeric_font_features,
			typographical_width = true,
		},
	},
	update_freq = 14400,
	popup = {
		align = "right",
		height = settings.spacing.none,
	},
})

local controller = popup.new(brew, {
	on_right_click = function()
		Sbar.trigger("brew_update")
	end,
})

local function char_count(value)
	local text = tostring(value or "")
	return utf8.len(text) or #text
end

local function compute_popup_width(packages)
	local longest = #"All packages up to date"
	for index = 1, math.min(#packages, max_visible_packages) do
		longest = math.max(longest, char_count(packages[index]))
	end
	local desired = math.ceil(longest * 7.2) + 72
	return math.min(max_popup_width, math.max(min_popup_width, desired))
end

local function render_packages(packages)
	local count = #packages
	local popup_width = compute_popup_width(packages)
	local summary_text = count == 0 and "Up to date" or (tostring(count) .. " outdated")
	local summary_color = count == 0 and colors.green or colors.yellow

	controller:clear()
	local header_item = controller:add_header("brew.header", popup_width, {
		icon = icons.brew,
		icon_color = count == 0 and colors.text or summary_color,
		title = "Homebrew",
		summary = summary_text,
		summary_color = summary_color,
		icon_ratio = 0.56,
	})
	header_item:subscribe("mouse.clicked", function(env)
		if env and env.BUTTON == "right" then
			Sbar.trigger("brew_update")
			return
		end
		if count > 0 then
			popup.copy_with_feedback(header_item, "brew upgrade", function()
				header_item:set({
					label = {
						string = summary_text,
						color = summary_color,
					},
				})
			end)
		else
			Sbar.trigger("brew_update")
		end
	end)

	controller:add_separator("brew.rule", popup_width)

	if count == 0 then
		controller:add_item_row("brew.empty", popup_width, {
			icon = icons.checkmark,
			icon_color = colors.green,
			label = "All packages up to date",
			label_color = colors.subtext0,
			interactive = false,
		})
		controller:add_width_floor("brew.width_floor", popup_width)
		return
	end

	local visible = math.min(count, max_visible_packages)
	for index = 1, visible do
		local pkg = tostring(packages[index])
		local row = controller:add_item_row("brew.package." .. tostring(index), popup_width, {
			icon = icons.brew,
			icon_color = colors.blue,
			label = pkg,
			label_color = colors.text,
			indent = settings.spacing.wide,
		})
		row:subscribe("mouse.clicked", function(env)
			if env and env.BUTTON == "right" then
				row:set({
					label = {
						string = "Upgrading…",
						color = colors.yellow,
					},
				})
				Sbar.exec("/opt/homebrew/bin/brew upgrade " .. SHELL_QUOTE(pkg) .. " >/dev/null 2>&1", function()
					Sbar.trigger("brew_update")
				end)
				return
			end

			popup.copy_with_feedback(row, "brew upgrade " .. pkg, function()
				row:set({
					label = {
						string = pkg,
						color = colors.text,
					},
				})
			end)
		end)
	end

	local remaining = count - visible
	if remaining > 0 then
		controller:add_item_row("brew.more", popup_width, {
			icon = "",
			label = "+" .. tostring(remaining) .. " more outdated",
			label_color = colors.subtext0,
			label_size = settings.font_sizes.popup_message,
		})
	end

	controller:add_width_floor("brew.width_floor", popup_width)
end

-- Seed an initial empty state before the first brew outdated scan finishes.
render_packages({})

brew:subscribe({
	"routine",
	"forced",
	"brew_update",
	"system_woke_debounced",
}, function(_)
	if IS_SYSTEM_SLEEPING or refresh_in_flight then
		return
	end

	refresh_in_flight = true
	logger.debug("brew", "refresh_start", {})
	Sbar.exec(brew_outdated_cmd, function(outdated)
		refresh_in_flight = false
		if IS_EMPTY(outdated) then
			logger.warn("brew", "command_empty", {})
			return
		end

		local thresholds = {
			{ count = 30, color = colors.red },
			{ count = 20, color = colors.peach },
			{ count = 10, color = colors.yellow },
			{ count = 1, color = colors.green },
			{ count = 0, color = colors.text },
		}

		local packages = {}
		for package in outdated:gmatch("[^\n]+") do
			if package ~= brew_done_marker and package ~= "" then
				table.insert(packages, package)
			end
		end

		local count = #packages
		logger.info("brew", "count_updated", { count = count })
		if count > 20 then
			logger.warn("brew", "many_outdated", { count = count })
		end

		local signature = table.concat(packages, "\n")
		if signature ~= last_rendered_signature then
			last_rendered_signature = signature
			render_packages(packages)
		end

		for _, threshold in ipairs(thresholds) do
			if count >= threshold.count then
				brew:set({
					icon = {
						color = threshold.color,
					},
					label = count,
				})
				break
			end
		end
	end)
end)

return brew
