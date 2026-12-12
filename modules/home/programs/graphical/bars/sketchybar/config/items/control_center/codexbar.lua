local colors = require("helpers.colors")
local config = require("helpers.codexbar_config")
local icons = require("helpers.icons")
local popup = require("helpers.popup")
local settings = require("helpers.settings")

local width = 452
local cache_lifetime = 3600
local providers = {}
local active

local item = Sbar.add("item", "codexbar", {
	position = "right",
	update_freq = 300,
	background = { padding_left = settings.spacing.tight, padding_right = settings.spacing.tight },
	icon = {
		string = icons.codexbar,
		color = colors.subtext0,
		padding_right = settings.spacing.tight,
		font = { family = settings.nerd_font, style = "Regular", size = settings.font_sizes.control_nerd_icon },
	},
	label = {
		string = "…",
		padding_left = settings.spacing.tight,
		font = { features = settings.numeric_font_features, typographical_width = true },
	},
})

local function usage_color(used)
	if not used then
		return colors.subtext0
	elseif used >= 90 then
		return colors.red
	elseif used >= 70 then
		return colors.yellow
	end
	return colors.cyan
end

local function percent(used)
	return math.floor(used + 0.5) .. "%"
end

local function resolve(provider, results)
	local now = os.time()
	local previous = {}
	for _, account in ipairs(provider.accounts) do
		previous[account.key] = account
	end
	if type(results) ~= "table" or #results == 0 then
		results = {}
		for i, account in ipairs(provider.accounts) do
			results[i] = { name = account.name, key = account.key }
		end
	end

	for i, account in ipairs(results) do
		local old = previous[account.key]
		if account.used then
			account.updated = now
		elseif old and old.updated then
			old.cached = true
			results[i] = old
		end
	end
	provider.accounts = results
	provider.pending = false
end

local controller = popup.new(item)
local refresh

local function render(accounts, last_update)
	controller:clear()
	local status = "Refreshing…"
	if not active then
		status = (last_update and "Updated " .. os.date("%I:%M %p", last_update) or "No live data") .. "  ·  Refresh"
	elseif active.remaining then
		status = string.format("%d of %d checked", #providers - active.remaining, #providers)
	end
	controller:add_header("codexbar.header", width, {
		icon = icons.activity,
		title = "AI usage",
		icon_ratio = 0.45,
		summary = status,
		on_click = refresh,
		on_right_click = refresh,
	})
	controller:add_separator("codexbar.rule", width)
	if #providers == 0 then
		controller:add_item_row("codexbar.empty", width, {
			label = active and "Finding providers…" or "No usage available. Check provider sign-ins.",
			label_color = colors.subtext0,
			interactive = false,
		})
	end
	for i, account in ipairs(accounts) do
		local name = "codexbar.provider." .. i
		local used = account.used
		local summary = used and percent(used) .. " used" or "Unavailable"
		if account.pending then
			summary = used and "Updating  ·  " .. summary or "Checking…"
		elseif account.cached then
			summary = "Cached  ·  " .. summary
		end
		controller:add_section_header(name, width, {
			title = TRUNCATE_TEXT(account.name, 26),
			right_text = summary,
			right_color = usage_color(used),
		})
		for j, row in ipairs(account.rows or {}) do
			controller:add_kv_row(name .. "." .. j, width, {
				key = TRUNCATE_TEXT(row.title, 26),
				value = row.value .. "    " .. icons.clock .. "  " .. row.reset,
				value_size = settings.font_sizes.popup_message,
				left_width = 194,
				interactive = false,
			})
		end
		if account.credits and not account.cached then
			controller:add_kv_row(name .. ".credits", width, {
				key = "Limit resets",
				value = TRUNCATE_TEXT(account.credits, 28),
				interactive = false,
			})
		end
	end
	controller:add_width_floor("codexbar.width_floor", width)
end

local function redraw()
	local now = os.time()
	local accounts, peak, last_update = {}, nil, nil
	for _, provider in ipairs(providers) do
		for i, account in ipairs(provider.accounts) do
			-- A slow request after wake must not leave an expired reading in the lead.
			if account.updated and now - account.updated >= cache_lifetime then
				account = { name = account.name, key = account.key }
				provider.accounts[i] = account
			end
			account.pending = provider.pending
			table.insert(accounts, account)
			if account.updated and not account.cached then
				last_update = math.max(last_update or 0, account.updated)
			end
			if account.used and (not peak or account.used > peak.used) then
				peak = account
			end
		end
	end
	item:set({
		icon = { color = usage_color(peak and peak.used) },
		label = { string = peak and (peak.cached and "~" or "") .. percent(peak.used) or (active and "…" or "?") },
	})
	if controller.is_open then
		render(accounts, last_update)
	end
end

refresh = function()
	if active or IS_SYSTEM_SLEEPING then
		return
	end
	local batch = {}
	active = batch
	local command = SHELL_QUOTE(config.command)
	redraw()
	Sbar.exec(command, function(enabled)
		if active ~= batch or IS_SYSTEM_SLEEPING then
			return
		end
		if type(enabled) ~= "table" then
			for _, provider in ipairs(providers) do
				resolve(provider, nil)
			end
			active = nil
			redraw()
			return
		end

		-- Keep configuration order even when providers finish out of order.
		local previous = {}
		for _, provider in ipairs(providers) do
			previous[provider.id] = provider.accounts
		end
		providers = enabled
		batch.remaining = #providers
		for _, provider in ipairs(providers) do
			provider.accounts = previous[provider.id] or { { key = provider.id, name = provider.name } }
			provider.pending = true
		end
		if #providers == 0 then
			active = nil
		end
		redraw()
		for _, provider in ipairs(providers) do
			Sbar.exec(command .. " " .. SHELL_QUOTE(provider.id), function(results)
				if active ~= batch or IS_SYSTEM_SLEEPING then
					return
				end
				resolve(provider, results)
				batch.remaining = batch.remaining - 1
				if batch.remaining == 0 then
					active = nil
				end
				redraw()
			end)
		end
	end)
end

controller.on_open = redraw
controller.on_right_click = refresh
item:subscribe("system_will_sleep", function()
	active = nil
end)
item:subscribe({ "routine", "forced", "system_woke_debounced" }, refresh)
refresh()

return item
