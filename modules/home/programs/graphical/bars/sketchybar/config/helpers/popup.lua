#!/usr/bin/env lua

local icons = require("helpers.icons")
local settings = require("helpers.settings")
local colors = require("helpers.colors")

local popup = {}
local controllers_by_target = setmetatable({}, { __mode = "k" })
local copy_generations = setmetatable({}, { __mode = "k" })

local default_grace_seconds = 0.2
local active_popup_key = nil
local active_popup_close = nil

function popup.close_active(except_key)
	if active_popup_key ~= nil and active_popup_key ~= except_key then
		local close_fn = active_popup_close
		active_popup_key = nil
		active_popup_close = nil
		if type(close_fn) == "function" then
			close_fn()
		end
	end
end

function popup.activate(key, close_fn)
	if active_popup_key ~= key then
		popup.close_active(key)
	end
	active_popup_key = key
	active_popup_close = close_fn
end

function popup.deactivate(key)
	if active_popup_key == key then
		active_popup_key = nil
		active_popup_close = nil
	end
end

local function popup_on(anchor)
	if type(POPUP_ON) == "function" then
		POPUP_ON(anchor.name)
	else
		anchor:set({ popup = { drawing = true } })
	end
end

local function popup_off(anchor)
	if type(POPUP_OFF) == "function" then
		POPUP_OFF(anchor.name)
	else
		anchor:set({ popup = { drawing = false } })
	end
end

local function clear_popup_items(anchor)
	if type(CLEAR_POPUP_ITEMS) == "function" then
		CLEAR_POPUP_ITEMS(anchor.name)
	end
end

local function schedule_delay(seconds, fn)
	if type(DELAY) == "function" then
		DELAY(seconds, fn)
	else
		fn()
	end
end

local function shell_quote(value)
	if type(SHELL_QUOTE) == "function" then
		return SHELL_QUOTE(value)
	end
	local text = tostring(value or "")
	return "'" .. text:gsub("'", [['"'"']]) .. "'"
end

local function configure_anchor(anchor, align)
	anchor:set({
		popup = {
			align = align or "right",
			height = settings.spacing.none,
		},
	})
end

function popup.controller_for(target)
	if target == nil then
		return nil
	end
	return controllers_by_target[target]
end

function popup.copy_with_feedback(item, get_text, restore_fn)
	local value = type(get_text) == "function" and get_text() or get_text
	if value == nil or value == "" then
		return false
	end

	Sbar.exec("printf %s " .. shell_quote(value) .. " | pbcopy")

	local next_gen = (copy_generations[item] or 0) + 1
	copy_generations[item] = next_gen

	item:set({
		label = {
			string = icons.checkmark .. " Copied",
			color = colors.green,
		},
	})

	schedule_delay(settings.animation.copy_delay, function()
		if copy_generations[item] == next_gen and type(restore_fn) == "function" then
			restore_fn()
		end
	end)

	return true
end

function popup.new(anchor, opts)
	local options = opts or {}
	local controller = {
		anchor = anchor,
		align = options.align or "right",
		grace_seconds = options.grace_seconds or default_grace_seconds,
		manage_hover = options.manage_hover ~= false,
		on_open = options.on_open,
		on_close = options.on_close,
		on_left_click = options.on_left_click,
		on_right_click = options.on_right_click,
		is_open = false,
		is_hovered = false,
		is_pinned = false,
		hover_generation = 0,
		item_index = 0,
		attached_targets = setmetatable({}, { __mode = "k" }),
	}

	function controller:popup_position()
		return "popup." .. self.anchor.name
	end

	function controller:next_name(prefix)
		self.item_index = self.item_index + 1
		return self.anchor.name .. "." .. prefix .. "." .. tostring(self.item_index)
	end

	function controller:clear()
		clear_popup_items(self.anchor)
		self.item_index = 0
	end

	function controller:open(skip_on_open)
		popup.activate(self, function()
			self:close()
		end)
		self.hover_generation = self.hover_generation + 1
		local was_open = self.is_open
		self.is_open = true
		if not skip_on_open and not was_open and type(self.on_open) == "function" then
			self.on_open()
		end
		popup_on(self.anchor)
	end

	function controller:close()
		popup.deactivate(self)
		self.hover_generation = self.hover_generation + 1
		self.is_hovered = false
		self.is_pinned = false
		if self.is_open then
			self.is_open = false
			if type(self.on_close) == "function" then
				self.on_close()
			end
		end
		popup_off(self.anchor)
	end

	function controller:schedule_close()
		self.hover_generation = self.hover_generation + 1
		local generation = self.hover_generation
		schedule_delay(self.grace_seconds, function()
			if generation == self.hover_generation and not self.is_hovered and not self.is_pinned then
				self:close()
			end
		end)
	end

	function controller:handle_target_enter(extra_fn)
		self.is_hovered = true
		self:open()
		if type(extra_fn) == "function" then
			extra_fn()
		end
	end

	function controller:handle_target_exit(extra_fn, is_global)
		self.is_hovered = false
		if is_global then
			self.is_pinned = false
		end
		if type(extra_fn) == "function" then
			extra_fn()
		end
		if is_global or not self.is_pinned then
			self:schedule_close()
		end
	end

	function controller:handle_target_click(env)
		if env and env.BUTTON == "right" then
			if type(self.on_right_click) == "function" then
				self.on_right_click(env)
			end
			return
		end

		if type(self.on_left_click) == "function" then
			self.on_left_click(env)
			return
		end

		if self.is_pinned then
			self:close()
		else
			self.is_pinned = true
			self:open()
		end
	end

	function controller:set_anchor(new_anchor)
		if new_anchor == nil or new_anchor.name == nil then
			return
		end
		if self.anchor.name ~= new_anchor.name then
			self:close()
			self:clear()
			self.anchor = new_anchor
		end
		configure_anchor(self.anchor, self.align)
	end

	function controller:attach_target(target)
		if target == nil or self.attached_targets[target] then
			return
		end
		self.attached_targets[target] = true
		controllers_by_target[target] = self

		if not self.manage_hover then
			return
		end

		target:subscribe("mouse.entered", function()
			self:handle_target_enter()
		end)
		target:subscribe("mouse.exited", function()
			self:handle_target_exit(nil, false)
		end)
		target:subscribe("mouse.exited.global", function()
			self:handle_target_exit(nil, true)
		end)
		target:subscribe("mouse.clicked", function(env)
			self:handle_target_click(env)
		end)
	end

	function controller:attach_targets(targets)
		for _, target in ipairs(targets or {}) do
			self:attach_target(target)
		end
	end

	function controller:attach_row_hover(item, is_interactive, extra)
		item:subscribe("mouse.entered", function()
			self.hover_generation = self.hover_generation + 1
			self.is_hovered = true
			if is_interactive then
				item:set({
					background = {
						drawing = true,
						color = colors.surface0,
						corner_radius = 6,
					},
				})
			end
			if extra and type(extra.on_enter) == "function" then
				extra.on_enter()
			end
		end)
		item:subscribe("mouse.exited", function()
			self.is_hovered = false
			if is_interactive then
				item:set({
					background = {
						drawing = true,
						color = 0x00000000,
					},
				})
			end
			if extra and type(extra.on_exit) == "function" then
				extra.on_exit()
			end
			if not self.is_pinned then
				self:schedule_close()
			end
		end)
	end

	function controller:add_row(name, popup_width, row_options, is_interactive, extra)
		local spec = row_options or {}
		spec.position = self:popup_position()
		spec.width = spec.width or popup_width
		if spec.drawing == nil then
			spec.drawing = true
		end
		local background = spec.background or {}
		if background.drawing == nil then
			background.drawing = true
		end
		if background.color == nil then
			background.color = 0x00000000
		end
		if background.corner_radius == nil then
			background.corner_radius = 6
		end
		if background.height == nil then
			background.height = settings.dimensions.github_popup_row_height
		end
		if background.padding_left == nil then
			background.padding_left = settings.spacing.compact
		end
		if background.padding_right == nil then
			background.padding_right = settings.spacing.compact
		end
		spec.background = background

		local item = Sbar.add("item", name, spec)
		self:attach_row_hover(item, is_interactive == true, extra)
		return item
	end

	function controller:add_header(name, popup_width, spec)
		local icon_ratio = spec.icon_ratio or 0.55
		local icon_width = math.floor(popup_width * icon_ratio)
		local label_width = popup_width - icon_width
		local icon_text = spec.title or ""
		if spec.icon ~= nil and spec.icon ~= "" then
			icon_text = spec.icon .. "  " .. icon_text
		end

		local item = self:add_row(name, popup_width, {
			icon = {
				string = icon_text,
				color = spec.icon_color or colors.text,
				align = "left",
				width = icon_width,
				padding_left = settings.spacing.wide,
				padding_right = settings.spacing.compact,
				font = spec.icon_font or {
					family = settings.font,
					style = "Bold",
					size = settings.font_sizes.popup_header,
				},
			},
			label = {
				string = spec.summary or "",
				color = spec.summary_color or colors.subtext0,
				align = "right",
				width = label_width,
				padding_left = settings.spacing.compact,
				padding_right = settings.spacing.wide,
				font = spec.label_font or {
					family = settings.font,
					style = "Medium",
					size = settings.font_sizes.popup_message,
					features = settings.numeric_font_features,
				},
			},
			background = {
				height = spec.height or settings.dimensions.github_popup_header_height,
			},
		}, spec.interactive ~= false)

		if type(spec.on_click) == "function" or type(spec.on_right_click) == "function" then
			item:subscribe("mouse.clicked", function(env)
				if env and env.BUTTON == "right" and type(spec.on_right_click) == "function" then
					spec.on_right_click(env)
				elseif (not env or env.BUTTON ~= "right") and type(spec.on_click) == "function" then
					spec.on_click(env)
				end
			end)
		end

		return item
	end

	function controller:add_separator(name, popup_width)
		local rule_padding = settings.spacing.wide + settings.spacing.compact
		return self:add_row(name, popup_width - (settings.spacing.wide * 2), {
			icon = { drawing = false },
			label = { drawing = false },
			background = {
				color = colors.surface1,
				corner_radius = settings.spacing.none,
				height = settings.dimensions.separator_height,
				padding_left = rule_padding,
				padding_right = rule_padding,
			},
		}, false)
	end

	function controller:add_spacer(name, popup_width, height)
		return self:add_row(name, popup_width, {
			icon = { drawing = false },
			label = { drawing = false },
			background = {
				color = 0x00000000,
				corner_radius = settings.spacing.none,
				height = height or settings.spacing.row_gap,
			},
		}, false)
	end

	function controller:add_width_floor(name, popup_width)
		return self:add_spacer(name, popup_width, settings.spacing.hairline)
	end

	function controller:add_section_header(name, popup_width, spec)
		local has_icon = spec.icon ~= nil and spec.icon ~= ""
		local row_options
		if spec.right_text ~= nil then
			local icon_width = math.floor(popup_width * (spec.icon_ratio or 0.58))
			local label_width = popup_width - icon_width
			local left_text = has_icon and (spec.icon .. "  " .. (spec.title or "")) or (spec.title or "")
			row_options = {
				icon = {
					string = left_text,
					color = spec.color or colors.blue,
					align = "left",
					width = icon_width,
					padding_left = settings.spacing.wide + settings.spacing.tight,
					padding_right = settings.spacing.compact,
					font = {
						family = settings.font,
						style = "Bold",
						size = settings.font_sizes.popup_row,
					},
				},
				label = {
					string = spec.right_text,
					color = spec.right_color or colors.subtext0,
					align = "right",
					width = label_width,
					padding_left = settings.spacing.compact,
					padding_right = settings.spacing.wide,
					font = {
						family = settings.font,
						style = "Medium",
						size = settings.font_sizes.popup_message,
						features = settings.numeric_font_features,
					},
				},
			}
		elseif has_icon then
			row_options = {
				icon = {
					string = spec.icon,
					color = spec.color or colors.blue,
					align = "left",
					padding_left = settings.spacing.wide + settings.spacing.tight,
					padding_right = settings.spacing.row_gap,
					font = {
						family = spec.icon_font_family or settings.font,
						style = "Bold",
						size = settings.font_sizes.popup_row,
					},
				},
				label = {
					string = spec.title or "",
					color = spec.color or colors.blue,
					align = "left",
					padding_left = settings.spacing.none,
					padding_right = settings.spacing.wide,
					font = {
						family = settings.font,
						style = "Bold",
						size = settings.font_sizes.popup_row,
					},
				},
			}
		else
			row_options = {
				icon = { drawing = false },
				label = {
					string = spec.title or "",
					color = spec.color or colors.blue,
					align = "left",
					padding_left = settings.spacing.wide,
					padding_right = settings.spacing.wide,
					font = {
						family = settings.font,
						style = "Bold",
						size = settings.font_sizes.popup_row,
					},
				},
			}
		end

		return self:add_row(name, popup_width, row_options, spec.interactive == true)
	end

	function controller:add_item_row(name, popup_width, spec)
		local indent = spec.indent or settings.spacing.wide
		local icon_slot = spec.icon_slot or settings.widths.popup_icon
		local icon_gap = spec.icon_gap or settings.spacing.tight
		local icon_box_width = indent + icon_slot + icon_gap
		local label_width = popup_width - icon_box_width

		return self:add_row(name, popup_width, {
			icon = {
				string = spec.icon or "",
				color = spec.icon_color or colors.blue,
				align = "center",
				width = icon_box_width,
				padding_left = indent,
				padding_right = icon_gap,
				font = spec.icon_font or {
					family = spec.icon_font_family or settings.font,
					style = "Semibold",
					size = spec.icon_size or settings.font_sizes.popup_row,
				},
			},
			label = {
				string = spec.label or "",
				color = spec.label_color or colors.text,
				align = "left",
				width = label_width,
				padding_left = settings.spacing.tight,
				padding_right = settings.spacing.wide,
				font = spec.label_font or {
					family = settings.font,
					style = spec.label_style or "Medium",
					size = spec.label_size or settings.font_sizes.popup_row,
				},
			},
			background = {
				height = spec.height or settings.dimensions.github_popup_row_height,
			},
		}, spec.interactive ~= false)
	end

	function controller:add_kv_row(name, popup_width, spec)
		local left_width = spec.left_width or math.floor(popup_width * 0.48)
		local right_width = popup_width - left_width
		local key_text = spec.key or ""
		if spec.icon ~= nil and spec.icon ~= "" then
			key_text = spec.icon .. "  " .. key_text
		end

		return self:add_row(name, popup_width, {
			icon = {
				string = key_text,
				color = spec.key_color or colors.subtext0,
				align = "left",
				width = left_width,
				padding_left = spec.padding_left or settings.spacing.wide,
				padding_right = settings.spacing.compact,
				font = spec.key_font or {
					family = settings.font,
					style = spec.key_style or "Medium",
					size = spec.key_size or settings.font_sizes.popup_row,
					features = settings.numeric_font_features,
				},
			},
			label = {
				string = spec.value or "",
				color = spec.value_color or colors.text,
				align = spec.value_align or "right",
				width = right_width,
				padding_left = settings.spacing.compact,
				padding_right = spec.padding_right or settings.spacing.wide,
				font = spec.value_font or {
					family = settings.font,
					style = spec.value_style or "Semibold",
					size = spec.value_size or settings.font_sizes.popup_row,
					features = settings.numeric_font_features,
				},
			},
			background = {
				height = spec.height or settings.dimensions.github_popup_row_height,
			},
		}, spec.interactive ~= false)
	end

	if options.configure_anchor ~= false then
		configure_anchor(anchor, options.align)
	end

	controller:attach_targets(options.targets or { anchor })
	return controller
end

return popup
