return function(ctx)
	-- Privacy dots are small, persistent indicators that appear within the island boundary
	-- when camera or microphone are in use.
	local inFlight = false
	local lastCameraState = nil
	local lastMicState = nil
	local suppressed = false
	local pollInterval = ctx.asNumber(ctx.get("islands.privacy.pollInterval", "60"), 60)
	local yOffset = ctx.asNumber(ctx.get("islands.privacy.yOffset", "0"), 0)

	local camDot = ctx.Sbar.add("item", "island.privacy.camera", {
		position = "center",
		drawing = false,
		icon = {
			string = ctx.get("icons.privacy.camera", "􀌞"),
			color = ctx.get("colors.privacyCamera", 0xff33ff33),
			font = { size = ctx.layout.fontSizes.privacyIcon },
		},
		y_offset = yOffset,
		width = ctx.layout.dimensions.emptyWidth,
	})

	local micDot = ctx.Sbar.add("item", "island.privacy.mic", {
		position = "center",
		drawing = false,
		icon = {
			string = ctx.get("icons.privacy.microphone", "􀊰"),
			color = ctx.get("colors.privacyMicrophone", 0xffff9933),
			font = { size = ctx.layout.fontSizes.privacyIcon },
		},
		y_offset = yOffset,
		width = ctx.layout.dimensions.emptyWidth,
	})

	local function applyCameraState()
		camDot:set({ drawing = lastCameraState == true and not suppressed })
	end

	local function applyMicState()
		micDot:set({ drawing = lastMicState == true and not suppressed })
	end

	local listener = ctx.Sbar.add("item", "privacyListener", {
		position = "center",
		width = ctx.layout.dimensions.emptyWidth,
		update_freq = pollInterval,
	})

	listener:subscribe("routine", function()
		if ctx.islandState.isSleeping then
			return
		end
		if inFlight then
			return
		end
		inFlight = true

		local privacyCheckCommand = [[
			cam=0
			mic=0
			if /usr/sbin/ioreg -r -n AppleH13CamIn -d 1 -w 0 2>/dev/null | grep -q '"FrontCameraStreaming" = Yes'; then
				cam=1
			elif /usr/sbin/ioreg -r -n AppleCamIn -d 1 -w 0 2>/dev/null | grep -q '"FrontCameraStreaming" = Yes'; then
				cam=1
			fi
			if /usr/sbin/ioreg -r -c AppleSecondaryAudio -d 1 -w 0 2>/dev/null | awk '/"device name" = "(CS42L84 Input|Digital Mic)"/{m=1} /"device name" = "/ && !/"(CS42L84 Input|Digital Mic)"/{m=0} m && /"current state" = "on"/{found=1} END{exit !found}'; then
				mic=1
			elif /usr/sbin/ioreg -r -c IOAudioEngine -d 2 -w 0 2>/dev/null | awk '/"IOAudioStreamDirection" = 1/{has_in=1} /"IOAudioEngineState" = 1/{running=1} END{exit !(has_in && running)}'; then
				mic=1
			fi
			printf '%d|%d' "$cam" "$mic"
		]]

		ctx.Sbar.exec(privacyCheckCommand, function(result)
			inFlight = false
			local cameraFlag, micFlag = tostring(result or ""):match("^(%d)|(%d)$")
			local camActive = cameraFlag == "1"
			local micActive = micFlag == "1"

			if lastCameraState ~= camActive then
				lastCameraState = camActive
				applyCameraState()
			end

			if lastMicState ~= micActive then
				lastMicState = micActive
				applyMicState()
			end
		end)
	end)

	ctx.registry.setPrivacySuppressed = function(value)
		suppressed = value == true
		applyCameraState()
		applyMicState()
	end

	ctx.registry.privacyCamDot = camDot
	ctx.registry.privacyMicDot = micDot
	ctx.registry.privacyListener = listener
	ctx.subscribeItem("privacyListener", "routine")
	ctx.logDebug("[privacy][lua] module loaded")
end
