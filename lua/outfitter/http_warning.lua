local FONT = "TargetID"
local SMALL_FONT = "TargetIDSmall"

-- Escape switches to manual downloads before the first automatic HTTP request.
do
	local WARN_TIME = 15
	local ACTIVE_TIME = 5 -- count down only if the player did something in the last seconds

	-- Server Lua can be newer than the client's Workshop translations.
	for key, english in pairs({
		outfitter_httpwarn_title = "Outfits from outside the Workshop",
		outfitter_httpwarn_text = "Some players' outfits are not on the Workshop. Outfitter will download them from trusted sites.",
		outfitter_httpwarn_any = "Some players' outfits are not on the Workshop. Outfitter will download them from any site.",
		outfitter_httpwarn_esc = "Press ESC to turn this off (%d)",
		outfitter_httpwarn_settings = "You can change this later in Outfitter's settings",
		outfitter_httpwarn_cancelled = "Outfits from outside the Workshop are now downloaded only when you ask: hold C and right-click a player, then Outfitter.",
	}) do
		if language.GetPhrase(key) == key then
			language.Add(key, english)
		end
	end

	local time_left
	local last_input = 0
	local last_buttons, last_x, last_y

	local COLOR_TITLE = Color(255, 200, 90)
	local COLOR_TEXT = Color(255, 255, 255)
	local COLOR_DIM = Color(180, 180, 180)

	local function hide()
		time_left = nil
		hook.Remove("CreateMove", "outfitter_http_warning")
		hook.Remove("OnPauseMenuShow", "outfitter_http_warning")
		hook.Remove("HUDPaint", "outfitter_http_warning")
	end

	local function on_input(cmd)
		local buttons = cmd:GetButtons()

		if last_buttons and buttons ~= last_buttons or cmd:GetMouseX() ~= 0 or cmd:GetMouseY() ~= 0 then
			last_input = RealTime()
		end

		last_buttons = buttons
	end

	local function on_escape()
		hide()
		outfitter.SetHTTPWarningShown()
		outfitter.SetHTTPManual()
		outfitter.SOUND("buttons/button2.wav")
		chat.AddText(COLOR_TITLE, "[Outfitter] ", COLOR_TEXT, outfitter.L("outfitter_httpwarn_cancelled"))

		return false -- keep the menu closed this once
	end

	local function paint()
		-- Changing the setting also dismisses the prompt.
		if outfitter.HTTPWarningShown() then
			return hide()
		end

		-- CreateMove misses cursor movement while a window is open.
		local x, y = input.GetCursorPos()

		if x ~= last_x or y ~= last_y then
			last_x, last_y = x, y
			last_input = RealTime()
		end

		-- Only count time while the player can see the warning.
		local counting = system.HasFocus() and not gui.IsGameUIVisible() and RealTime() - last_input < ACTIVE_TIME

		if counting then
			time_left = time_left - math.min(RealFrameTime(), 0.1)
		end

		if time_left <= 0 then
			hide()
			outfitter.SetHTTPWarningShown()
			outfitter.RetryHTTPPlayers()

			return
		end

		local lines = {
			{ outfitter.L("outfitter_httpwarn_title"), FONT, COLOR_TITLE },
			{ outfitter.L(outfitter.AllowsUntrustedURLs() and "outfitter_httpwarn_any" or "outfitter_httpwarn_text"), SMALL_FONT, COLOR_TEXT },
			{ outfitter.L("outfitter_httpwarn_esc", math.ceil(time_left)), FONT, COLOR_TEXT },
			{ outfitter.L("outfitter_httpwarn_settings"), SMALL_FONT, COLOR_DIM },
		}

		local w, h = 0, 0

		for _, line in ipairs(lines) do
			surface.SetFont(line[2])
			local text_width, text_height = surface.GetTextSize(line[1])
			w = math.max(w, text_width)
			h = h + text_height + 4
		end

		w, h = w + 32, h + 24

		local center_x = math.floor(ScrW() / 2)
		local left, top = math.floor(center_x - w / 2), math.floor(ScrH() * 0.2)

		surface.SetDrawColor(0, 0, 0, 220)
		surface.DrawRect(left, top, w, h)
		surface.SetDrawColor(COLOR_TITLE.r, COLOR_TITLE.g, COLOR_TITLE.b, counting and 255 or 90)
		surface.DrawOutlinedRect(left, top, w, h)
		surface.DrawRect(left, top + h - 4, w * time_left / WARN_TIME, 4)

		local text_y = top + 10

		for _, line in ipairs(lines) do
			local _, text_height = draw.SimpleText(line[1], line[2], center_x, text_y, line[3], TEXT_ALIGN_CENTER)
			text_y = text_y + text_height + 4
		end
	end

	function outfitter.ShowHTTPWarning()
		if time_left or outfitter.HTTPWarningShown() then
			return
		end

		time_left = WARN_TIME
		last_input = 0
		last_x, last_y = input.GetCursorPos()

		hook.Add("CreateMove", "outfitter_http_warning", on_input)
		hook.Add("OnPauseMenuShow", "outfitter_http_warning", on_escape)
		hook.Add("HUDPaint", "outfitter_http_warning", paint)
		outfitter.SOUND("common/warning.wav")
	end
end
