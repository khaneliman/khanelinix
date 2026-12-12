local colors = require("helpers.colors")
local config = require("helpers.codexbar_config")
local icons = require("helpers.icons")
local popup = require("helpers.popup")
local settings = require("helpers.settings")

local width = 452
local cache_lifetime = 3600
local providers = {}
local refreshing = false
local last_update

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

local function update(results)
	local now = os.time()
	local previous = {}
	for _, provider in ipairs(providers) do
		previous[provider.key] = provider
	end
	-- A timeout has no provider list. A valid list replaces any disabled providers.
	if type(results) ~= "table" then
		results = {}
		for i, provider in ipairs(providers) do
			results[i] = { name = provider.name, key = provider.key }
		end
	end

	local peak
	last_update = nil
	for i, provider in ipairs(results) do
		local old = previous[provider.key]
		provider.used = tonumber(provider.used)
		if provider.used then
			provider.updated = now
			last_update = now
		elseif old and old.updated and now - old.updated < cache_lifetime then
			old.cached = true
			provider = old
			results[i] = old
		end
		if provider.used and (not peak or provider.used > peak.used) then
			peak = provider
		end
	end
	providers = results
	item:set({
		icon = { color = usage_color(peak and peak.used) },
		label = { string = peak and (peak.cached and "~" or "") .. percent(peak.used) or "?" },
	})
end

local controller = popup.new(item)
local refresh

local function render()
	controller:clear()
	local status = last_update and "Updated " .. os.date("%I:%M %p", last_update) or "No live data"
	controller:add_header("codexbar.header", width, {
		icon = icons.activity,
		title = "AI usage",
		icon_ratio = 0.45,
		summary = refreshing and "Refreshing…" or status .. "  ·  Refresh",
		on_click = refresh,
		on_right_click = refresh,
	})
	controller:add_separator("codexbar.rule", width)
	if #providers == 0 then
		controller:add_item_row("codexbar.empty", width, {
			label = refreshing and "Checking provider limits…" or "No usage available. Check provider sign-ins.",
			label_color = colors.subtext0,
			interactive = false,
		})
	end
	for i, provider in ipairs(providers) do
		local name = "codexbar.provider." .. i
		local used = provider.used
		local summary = used and percent(used) .. " used" or "Unavailable"
		controller:add_section_header(name, width, {
			title = TRUNCATE_TEXT(provider.name, 26),
			right_text = provider.cached and "Cached  ·  " .. summary or summary,
			right_color = usage_color(used),
		})
		for j, row in ipairs(provider.rows or {}) do
			controller:add_kv_row(name .. "." .. j, width, {
				key = TRUNCATE_TEXT(row.title, 26),
				value = row.value .. "    " .. icons.clock .. "  " .. row.reset,
				value_size = settings.font_sizes.popup_message,
				left_width = 194,
				interactive = false,
			})
		end
		if provider.credits and not provider.cached then
			controller:add_kv_row(name .. ".credits", width, {
				key = "Limit resets",
				value = TRUNCATE_TEXT(provider.credits, 28),
				interactive = false,
			})
		end
	end
	controller:add_width_floor("codexbar.width_floor", width)
end

refresh = function()
	if refreshing or IS_SYSTEM_SLEEPING then
		return
	end
	refreshing = true
	if controller.is_open then
		render()
	end
	Sbar.exec(SHELL_QUOTE(config.command), function(results)
		refreshing = false
		if IS_SYSTEM_SLEEPING then
			return
		end
		update(results)
		if controller.is_open then
			render()
		end
	end)
end

controller.on_open = render
controller.on_right_click = refresh
item:subscribe({ "routine", "forced", "system_woke_debounced" }, refresh)
refresh()

return item
