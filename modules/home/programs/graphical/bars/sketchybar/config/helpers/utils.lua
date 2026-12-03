#!/usr/bin/env lua
local utf8 = require("utf8")
local settings = require("helpers.settings")
local logger = require("helpers.logger")
IS_SYSTEM_SLEEPING = false

local function _popup_item_name(target)
	if type(target) == "table" and type(target.name) == "string" then
		return target.name
	end
	if type(target) == "string" then
		return target
	end
	return nil
end

local function _is_popup_drawing(item_name)
	local query = Sbar.query(item_name)
	if query == nil or query.popup == nil then
		return false
	end

	local drawing = query.popup.drawing
	if drawing == true or drawing == "on" or drawing == "1" then
		return true
	end
	if drawing == false or drawing == "off" or drawing == "0" then
		return false
	end

	return false
end

Sbar.add("event", "system_woke_debounced")

local wake_generation = 0
local system_watcher = Sbar.add("item", {
	drawing = false,
})

system_watcher:subscribe("system_will_sleep", function()
	IS_SYSTEM_SLEEPING = true
	wake_generation = wake_generation + 1
end)

system_watcher:subscribe("system_woke", function()
	IS_SYSTEM_SLEEPING = false
	wake_generation = wake_generation + 1
	local generation = wake_generation
	-- Upstream fires system_woke up to 3 times per wake (+0ms, +500ms, unlock);
	-- coalesce heavy widget refreshes behind one debounced event.
	DELAY(settings.animation.wake_delay, function()
		if IS_SYSTEM_SLEEPING or generation ~= wake_generation then
			return
		end
		Sbar.trigger("system_woke_debounced")
	end)
end)

POPUP_TOGGLE = function(name)
	local popup_name = _popup_item_name(name)
	if popup_name == nil then
		return
	end

	local currently_open = _is_popup_drawing(popup_name)
	Sbar.set(popup_name, { popup = { drawing = not currently_open } })
end

POPUP_OFF = function(name)
	local popup_name = _popup_item_name(name)
	if popup_name == nil then
		return
	end

	Sbar.set(popup_name, { popup = { drawing = false } })
end

POPUP_ON = function(name)
	local popup_name = _popup_item_name(name)
	if popup_name == nil then
		return
	end

	Sbar.set(popup_name, { popup = { drawing = true } })
end

IS_EMPTY = function(s)
	return s == nil or s == ""
end

STR_TRIM = function(value)
	local text = tostring(value or "")
	text = text:gsub("[\r\n]", "")
	return text:gsub("^%s+", ""):gsub("%s+$", "")
end

STR_SPLIT = function(inputstr, sep)
	if inputstr == nil then
		return {}
	end
	if sep == nil then
		sep = "%s"
	end
	local t = {}
	for str in string.gmatch(inputstr, "([^" .. sep .. "]+)") do
		table.insert(t, str)
	end
	return t
end

PRINT_TABLE = function(t)
	for key, value in pairs(t) do
		if type(value) == "table" then
			logger.trace("utils", "print_table", { key = key, type = "table" })
			PRINT_TABLE(value)
		else
			logger.trace("utils", "print_table", { key = key, value = tostring(value) })
		end
	end
end

PARSE_NUMBER = function(value)
	local text = STR_TRIM(value)
	if text == "" then
		return nil
	end

	return tonumber(text)
end

DELAY = function(seconds, callback)
	if type(callback) ~= "function" then
		return
	end

	local duration = tonumber(seconds) or 0
	if duration <= 0 then
		callback()
		return
	end

	Sbar.delay(duration, callback)
end

COLOR_TO_HEX = function(color)
	return string.format("0x%x", color)
end

TRUNCATE_TEXT = function(value, maxLength)
	if value == nil then
		return ""
	end

	local text = tostring(value)
	local limit = tonumber(maxLength)
	local characters = utf8.len(text)
	if limit == nil or limit <= 0 or (characters or #text) <= limit then
		return text
	end

	if limit == 1 then
		return "…"
	end

	local boundary = characters and utf8.offset(text, limit) or limit
	return text:sub(1, boundary - 1) .. "…"
end

SHELL_QUOTE = function(value)
	local text = tostring(value or "")
	return "'" .. text:gsub("'", [['"'"']]) .. "'"
end

CLEAR_POPUP_ITEMS = function(item_name)
	local query = Sbar.query(item_name)
	if query.popup and next(query.popup.items) ~= nil then
		for _, child in pairs(query.popup.items) do
			Sbar.remove(child)
		end
	end
end

SETUP_POPUP_HOVER = function(item, additional_entered_logic, additional_exited_logic)
	item:subscribe("mouse.entered", function()
		item:set({ popup = { drawing = true } })
		if additional_entered_logic then
			additional_entered_logic()
		end
	end)
	item:subscribe({ "mouse.exited", "mouse.exited.global" }, function()
		item:set({ popup = { drawing = false } })
		if additional_exited_logic then
			additional_exited_logic()
		end
	end)
end

SETUP_STANDARD_CLICKS = function(item, update_trigger_name)
	item:subscribe("mouse.clicked", function(env)
		if env.BUTTON == "left" then
			POPUP_TOGGLE(env.NAME)
		elseif env.BUTTON == "right" and update_trigger_name then
			Sbar.trigger(update_trigger_name)
		end
	end)
end

EXEC_IF_AWAKE = function(command, callback)
	if IS_SYSTEM_SLEEPING then
		return
	end
	Sbar.exec(command, callback)
end
