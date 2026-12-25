local CLICK_SOUND = "ui/buttonclick.wav"
local NO_UI = OUTFITTER_NO_UI

function outfitter.SOUND(sound_path, force)
	if NO_UI or (not force and not outfitter.CanPlaySounds()) then
		return
	end

	surface.PlaySound(sound_path)
end

local mounting
local overlay_until = 0

hook.Add("DrawOverlay", "outfitter", function()
	if not mounting and RealTime() >= overlay_until then
		return
	end

	local screen_width, screen_height = ScrW(), ScrH()

	surface.SetTextColor(255, 255, 255, 255)
	surface.SetFont("closecaption_normal")
	surface.SetDrawColor(90, 90, 90, 200)

	local text = outfitter.L("outfitter_mounting")
	local text_width, text_height = surface.GetTextSize(text)
	local box_width, box_height = text_width + 24 * 2, text_height + 8 * 2
	local box_x, box_y = screen_width * 0.5 - box_width * 0.5, screen_height * 0.2 - box_height * 0.9
	local text_x, text_y = box_x + box_width * 0.5 - text_width * 0.5, box_y + box_height * 0.5 - text_height * 0.5

	surface.DrawRect(box_x, box_y, box_width, box_height)
	surface.SetDrawColor(255, 120, 120, 200)
	surface.DrawOutlinedRect(box_x, box_y, box_width, box_height)
	surface.SetDrawColor(255, 0, 0, 200)
	surface.DrawOutlinedRect(box_x - 1, box_y - 1, box_width + 2, box_height + 2)
	surface.DrawOutlinedRect(box_x - 3, box_y - 3, box_width + 6, box_height + 6)
	surface.SetTextPos(text_x, text_y)
	surface.DrawText(text)
end)

function outfitter.UIMounting(active)
	outfitter.dbg("UIMounting", active)

	if active then
		if mounting then
			return
		end

		notification.AddProgress("outfitter", outfitter.L("outfitter_lagwarn"))
		outfitter.SOUND(CLICK_SOUND)
	else
		if not mounting then
			return
		end

		overlay_until = RealTime() + 0.5
		timer.Simple(1, function()
			if mounting then
				return
			end

			notification.Kill("outfitter")
		end)

		notification.AddProgress("outfitter", outfitter.L("outfitter_mounted"))
		outfitter.SOUND("garrysmod/content_downloaded.wav")
	end

	mounting = active
end

function outfitter.UIFullupdate()
	notification.AddLegacy(outfitter.L("outfitter_refplystate"), NOTIFY_ERROR, 4)
	outfitter.SOUND("items/cart_explode_trigger.wav")
end

function outfitter.UIOnEnforce(client)
	if outfitter.CanPlaySounds() then
		client:EmitSound("items/powerup_pickup_agility.wav")
	end
end

local fetch_status = {}

function outfitter.SetUIFetching(source, active, error_code, force)
	local key = tostring(source)
	local id = "outfitter" .. key
	local progress = fetch_status[key]

	if active then
		if progress then
			progress.count = progress.count + 1

			return
		end

		progress = { title = key, count = 1, notify = force or outfitter.CanDownloadNotification() }
		fetch_status[key] = progress
		outfitter.SOUND("ui/hint.wav")

		if not progress.notify then
			return
		end

		notification.AddProgress(id, outfitter.L("outfitter_downloadingnotif", key))

		if tonumber(source) then
			outfitter.co(function()
				local info = outfitter.co_steamworks_FileInfo(key)

				if info and info.title and fetch_status[key] == progress then
					progress.title = info.title
					notification.AddProgress(id, outfitter.L("outfitter_downloadbrack", info.title))
				end
			end)
		end

		return
	end

	if not progress then
		return
	end

	progress.count = progress.count - 1

	if progress.count > 0 then
		return
	end

	fetch_status[key] = nil

	if not progress.notify then
		return
	end

	local result = error_code and outfitter.ExplainErrorCode(error_code, key) or outfitter.L("outfitter_finished")
	notification.AddProgress(id, progress.title .. " (" .. tostring(result) .. ")")
	timer.Simple(error_code and 4 or 1.5, function()
		if not fetch_status[key] then
			notification.Kill(id)
		end
	end)
end

local next_error = 0

function outfitter.UIError(...)
	outfitter.dbgn(2, ...)
	local chat_args = { Color(200, 50, 10), "[Outfitter] ", color_white, ... }
	local now = RealTime()

	if next_error < now then
		next_error = now + 1
		outfitter.SOUND("common/warning.wav")
	end

	local parts = {}

	for i = 1, select("#", ...) do
		parts[i] = tostring(select(i, ...))
	end

	local message = table.concat(parts, " ")

	notification.AddLegacy(message, NOTIFY_ERROR, 4)
	chat.AddText(unpack(chat_args))
end

local next_message = 0

function outfitter.UIMsg(...)
	local chat_args = { Color(50, 200, 10), "[Outfitter] ", color_white, ... }
	local now = RealTime()

	if next_message < now then
		next_message = now + 1
		outfitter.SOUND("weapons/grenade/tick1.wav")
	end

	chat.AddText(unpack(chat_args))
end

local oversized = {}

function outfitter.coUIOversizeMsg(client, workshop_id)
	if oversized[workshop_id] then
		return
	end

	oversized[workshop_id] = true

	local file_info = tonumber(workshop_id) and outfitter.co_steamworks_FileInfo(workshop_id)

	local limit = outfitter.NiceLimitSize(outfitter.OutfitMaxSize())
	local size = ""

	if istable(file_info) and file_info.size then
		size = string.format(" (%s)", outfitter.NiceSize(file_info.size))
	end

	outfitter.UIMsg(outfitter.L("outfitter_plyoutfitwarn", IsValid(client) and client:Nick() or tostring(client), size, limit))
end

-- Report each blocked addon once, even if several players wear it.
local blocked_notifications = {}

function outfitter.coUIBlockedMsg(client, workshop_id)
	workshop_id = tostring(workshop_id)

	if blocked_notifications[workshop_id] then
		return
	end

	blocked_notifications[workshop_id] = true

	local file_info = tonumber(workshop_id) and outfitter.co_steamworks_FileInfo(workshop_id)
	local reason = istable(file_info) and outfitter.IsAddonNSFWBlocked(file_info, workshop_id)

	if not reason then
		reason = outfitter.ExplainErrorCode("blocked title", workshop_id)
	end

	local title = istable(file_info) and isstring(file_info.title) and file_info.title or workshop_id

	outfitter.UIMsg(outfitter.L("outfitter_blockedmsg", IsValid(client) and client:Nick() or tostring(client), title, reason))
end

local dependency_failures = {}

function outfitter.coUIDependencyFailureMsg(client, workshop_id, err, details)
	local key = table.concat({ tostring(client), tostring(workshop_id), tostring(err), tostring(details) }, "|")

	if dependency_failures[key] then
		return
	end

	dependency_failures[key] = true

	local suffix = details and " (" .. (err == "oversize" and outfitter.NiceSize(details) or tostring(details)) .. ")" or ""
	local message = outfitter.L("outfitter_mounterror", IsValid(client) and client:Nick() or tostring(client), outfitter.ExplainErrorCode(err, workshop_id), suffix)

	Msg("[Outfitter] ")
	print(message)
	outfitter.UIMsg(message)
	notification.AddLegacy("[Outfitter] " .. message, NOTIFY_ERROR, 4)
end

local warned

function outfitter.UIWarnDownloadFailures(workshop_id)
	workshop_id = tostring(workshop_id or "0")
	outfitter.SetUIFetching(workshop_id, false, "timeout")
	outfitter.SOUND("common/warning.wav")

	if not warned then
		warned = true
		chat.AddText(Color(255, 100, 100, 255), outfitter.L("outfitter_alert_title") .. " ", Color(255, 144, 144, 255), outfitter.L("outfitter_steambugalert"))
	end
end
