return function(ctx)
	local rootDir = ctx.dynamicIslandDir or ((os.getenv("HOME") or "") .. "/.config/dynamic-island-sketchybar")
	---@type fun(ctx: table, options: table)
	local meter = dofile(rootDir .. "/lua/islands/helpers/meter.lua")

	meter(ctx, {
		name = "brightness",
		eventName = "brightness_change",
		getIcon = function(percent)
			if percent >= 40 then
				return ctx.get("icons.brightness.high", "􀆭")
			end
			return ctx.get("icons.brightness.low", "􀆫")
		end,
	})
end
