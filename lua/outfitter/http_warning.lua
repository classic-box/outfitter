local Tag = "outfitter"
module(Tag, package.seeall)

local FONT = "TargetID"
local FONT_SM = "TargetIDSmall"

-- First HTTP download ever: say that outfits also come from outside the Workshop, before the first one does.
-- ESC switches to manual downloads, otherwise they start after the countdown.
do
    local WARN_TAG = Tag .. "_http_warning"
    local WARN_TIME = 15
    local ACTIVE_TIME = 5 -- count down only if the player did something in the last seconds

    -- This is shown once, so it can't be raw keys when the Lua is newer than the localization files
    -- (clients get the Lua from the server, but the phrases from the Workshop addon)
    for key, english in pairs({
        outfitter_httpwarn_title = "Outfits from outside the Workshop",
        outfitter_httpwarn_text = "Some players' outfits are not on the Workshop. Outfitter will download them from trusted sites.",
        outfitter_httpwarn_any = "Some players' outfits are not on the Workshop. Outfitter will download them from any site.",
        outfitter_httpwarn_esc = "Press ESC to turn this off (%d)",
        outfitter_httpwarn_settings = "You can change this later in Outfitter's settings",
        outfitter_httpwarn_cancelled = "Outfits from outside the Workshop are now downloaded only when you ask: hold C and right-click a player, then Outfitter.",
    }) do
        if language.GetPhrase(key) == key then language.Add(key, english) end
    end

    local time_left
    local last_input = 0
    local last_buttons, last_x, last_y

    local COLOR_TITLE = Color(255, 200, 90)
    local COLOR_TEXT = Color(255, 255, 255)
    local COLOR_DIM = Color(180, 180, 180)

    local function Hide()
        time_left = nil
        hook.Remove("CreateMove", WARN_TAG)
        hook.Remove("OnPauseMenuShow", WARN_TAG)
        hook.Remove("HUDPaint", WARN_TAG)
    end

    local function OnInput(cmd)
        local buttons = cmd:GetButtons()
        if last_buttons and buttons ~= last_buttons or cmd:GetMouseX() ~= 0 or cmd:GetMouseY() ~= 0 then
            last_input = RealTime()
        end
        last_buttons = buttons
    end

    local function OnEscape()
        Hide()
        SetHTTPWarningShown()
        SetHTTPManual()
        SOUND("buttons/button2.wav")
        chat.AddText(COLOR_TITLE, "[Outfitter] ", COLOR_TEXT, L"outfitter_httpwarn_cancelled")
        return false -- keep the menu closed this once
    end

    local function Paint()
        -- answered by changing the setting meanwhile
        if HTTPWarningShown() then return Hide() end

        -- the cursor moves without CreateMove noticing while a window is open
        local x, y = input.GetCursorPos()
        if x ~= last_x or y ~= last_y then
            last_x, last_y = x, y
            last_input = RealTime()
        end

        -- Counting here means time only passes while this is actually on the screen
        local counting = system.HasFocus() and not gui.IsGameUIVisible() and RealTime() - last_input < ACTIVE_TIME
        if counting then
            time_left = time_left - math.min(RealFrameTime(), 0.1)
        end

        if time_left <= 0 then
            Hide()
            SetHTTPWarningShown()
            RetryHTTPPlayers()
            return
        end

        local lines = {
            {L"outfitter_httpwarn_title", FONT, COLOR_TITLE},
            {L(AllowsUntrustedURLs() and "outfitter_httpwarn_any" or "outfitter_httpwarn_text"), FONT_SM, COLOR_TEXT},
            {L("outfitter_httpwarn_esc", math.ceil(time_left)), FONT, COLOR_TEXT},
            {L"outfitter_httpwarn_settings", FONT_SM, COLOR_DIM},
        }

        local w, h = 0, 0
        for _, line in ipairs(lines) do
            surface.SetFont(line[2])
            local tw, th = surface.GetTextSize(line[1])
            w = math.max(w, tw)
            h = h + th + 4
        end
        w, h = w + 32, h + 24

        local cx = math.floor(ScrW() / 2)
        local left, top = math.floor(cx - w / 2), math.floor(ScrH() * 0.2)

        surface.SetDrawColor(0, 0, 0, 220)
        surface.DrawRect(left, top, w, h)
        surface.SetDrawColor(COLOR_TITLE.r, COLOR_TITLE.g, COLOR_TITLE.b, counting and 255 or 90)
        surface.DrawOutlinedRect(left, top, w, h)
        surface.DrawRect(left, top + h - 4, w * time_left / WARN_TIME, 4)

        local ty = top + 10
        for _, line in ipairs(lines) do
            local _, th = draw.SimpleText(line[1], line[2], cx, ty, line[3], TEXT_ALIGN_CENTER)
            ty = ty + th + 4
        end
    end

    function ShowHTTPWarning()
        if time_left or HTTPWarningShown() then return end
        time_left = WARN_TIME
        last_input = 0
        last_x, last_y = input.GetCursorPos()

        hook.Add("CreateMove", WARN_TAG, OnInput)
        hook.Add("OnPauseMenuShow", WARN_TAG, OnEscape)
        hook.Add("HUDPaint", WARN_TAG, Paint)
        SOUND("common/warning.wav")
    end
end
