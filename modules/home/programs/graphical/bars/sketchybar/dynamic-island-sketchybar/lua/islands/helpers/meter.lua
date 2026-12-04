return function(ctx, options)
	local function clamp(value, minimum, maximum)
		if value < minimum then
			return minimum
		end
		if value > maximum then
			return maximum
		end
		return value
	end

	local function toPercent(infoValue)
		local numeric = tonumber(infoValue) or 0
		if (numeric > 0 and numeric < 1) or (numeric == 1 and tostring(infoValue):find("%.", 1, true)) then
			numeric = numeric * ctx.layout.meter.percentMax
		end
		return clamp(math.floor(numeric + ctx.layout.meter.roundingBias), 0, ctx.layout.meter.percentMax)
	end

	local name = options.name
	local eventName = options.eventName
	local getIcon = options.getIcon

	local maxExpandWidth = ctx.expandedHalfWidth("islands." .. name .. ".maxExpandWidth", 145)
	local expandHeight = ctx.asNumber(ctx.get("islands." .. name .. ".expandHeight", "65"), 65)
	local cornerRadius = ctx.asNumber(ctx.get("islands." .. name .. ".cornerRadius", "12"), 12)
	local maxExpandHeight = expandHeight + math.floor(ctx.squishAmount / 2)
	local contentYOffset = ctx.contentYOffset or -20

	local iconItem = ctx.Sbar.add("item", "island." .. name .. "_icon", {
		position = "left",
		icon = {
			color = ctx.colorTransparent,
			font = {
				family = ctx.fontFamily,
				style = "Bold",
				size = ctx.layout.fontSizes.meterIcon,
			},
			y_offset = contentYOffset + ctx.layout.meter.iconYOffset,
		},
		padding_left = ctx.layout.meter.paddingLeft,
		padding_right = ctx.layout.spacing.none,
		width = ctx.layout.dimensions.emptyWidth,
		drawing = false,
	})

	local barItem = ctx.Sbar.add("item", "island." .. name .. "_bar", {
		position = "left",
		background = {
			height = ctx.layout.dimensions.meterBarHeight,
			color = ctx.colorTransparent,
			border_color = ctx.colorTransparent,
			y_offset = contentYOffset + ctx.layout.meter.barYOffset,
			shadow = {
				drawing = false,
			},
		},
		drawing = false,
		y_offset = contentYOffset + ctx.layout.meter.barItemYOffset,
		padding_left = ctx.layout.meter.paddingLeft,
		width = ctx.layout.dimensions.emptyWidth,
	})

	local listener = ctx.Sbar.add("item", name .. "ChangeListener", {
		position = "center",
		width = ctx.layout.dimensions.emptyWidth,
	})

	listener:subscribe(eventName, function(env)
		if ctx.islandState.isSleeping then
			return
		end
		local percent = toPercent(env.INFO)
		local icon = getIcon(percent)

		ctx.logDebug("[" .. name .. "][lua] info=" .. tostring(env.INFO) .. " percent=" .. tostring(percent))

		local maxExpandWidthPx = ctx.calculateIslandWidth(maxExpandWidth)
		local expandMargin = ctx.calculateMargin(maxExpandWidth)
		local barWidth = math.max(
			ctx.layout.dimensions.emptyWidth,
			math.floor(
				(percent / ctx.layout.meter.percentMax) * (maxExpandWidthPx - ctx.layout.dimensions.meterBarInset)
					+ ctx.layout.meter.roundingBias
			)
		)

		ctx.hidePersistentIsland(name)

		iconItem:set({
			drawing = true,
			icon = {
				string = icon,
			},
		})
		barItem:set({
			drawing = true,
		})

		ctx.animateIsland({
			owner = name,
			margin = expandMargin,
			cornerRadius = cornerRadius,
			height = expandHeight,
			maxExpandHeight = maxExpandHeight,
			duration = ctx.layout.animation.meterFadeDelay + ctx.layout.animation.meterShrinkDelay,
			onExpand = function(token)
				ctx.Sbar.animate("tanh", ctx.layout.animation.meterFadeDuration, function()
					if not ctx.isIslandAnimationCurrent(token) then
						return
					end
					barItem:set({
						width = barWidth,
					})
				end)

				ctx.Sbar.animate("sin", ctx.layout.animation.meterFlashDuration, function()
					if not ctx.isIslandAnimationCurrent(token) then
						return
					end
					barItem:set({
						background = {
							color = ctx.colorWhite,
							border_color = ctx.colorWhite,
						},
					})
					iconItem:set({
						icon = {
							color = ctx.colorWhite,
						},
					})
				end)
			end,
			onHideContent = function()
				iconItem:set({
					icon = {
						color = ctx.colorTransparent,
					},
				})
				barItem:set({
					width = ctx.layout.dimensions.emptyWidth,
					background = {
						color = ctx.colorTransparent,
						border_color = ctx.colorTransparent,
					},
				})
			end,
			onCleanup = function()
				iconItem:set({ drawing = false })
				barItem:set({ drawing = false })
			end,
		})
	end)

	if ctx.registry ~= nil then
		ctx.registry[name .. "IconItem"] = iconItem
		ctx.registry[name .. "BarItem"] = barItem
		ctx.registry[name .. "ChangeListener"] = listener
	end

	ctx.subscribeItem(name .. "ChangeListener", eventName)
	ctx.logDebug("[" .. name .. "][lua] module loaded")
end
