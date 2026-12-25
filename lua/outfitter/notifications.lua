module("outfitter", package.seeall)

local GENERIC = "ui/buttonclick.wav"

local NO_UI = OUTFITTER_NO_UI

function SOUND(s, force)
	if NO_UI or (not force and not CanPlaySounds()) then
		return
	end
	surface.PlaySound(s)
end

local mounting
local overlay_until = 0

hook.Add("DrawOverlay", Tag, function()
	if not mounting and RealTime() >= overlay_until then
		return
	end

	local sw, sh = ScrW(), ScrH()
	surface.SetTextColor(255, 255, 255, 255)
	surface.SetFont("closecaption_normal")
	surface.SetDrawColor(90, 90, 90, 200)
	local txt = L("dupes.loading")
	local tw, th = surface.GetTextSize(txt)
	local bw, bh = tw + 24 * 2, th + 8 * 2
	local bx, by = sw * 0.5 - bw * 0.5, sh * 0.2 - bh * 0.9
	local tx, ty = bx + bw * 0.5 - tw * 0.5, by + bh * 0.5 - th * 0.5

	surface.DrawRect(bx, by, bw, bh)
	surface.SetDrawColor(255, 120, 120, 200)
	surface.DrawOutlinedRect(bx, by, bw, bh)
	surface.SetDrawColor(255, 0, 0, 200)
	surface.DrawOutlinedRect(bx - 1, by - 1, bw + 2, bh + 2)
	surface.DrawOutlinedRect(bx - 3, by - 3, bw + 6, bh + 6)
	surface.SetTextPos(tx, ty)
	surface.DrawText(txt)
end)

function UIMounting(yes)
	dbg("UIMounting", yes)

	if yes then
		if mounting then
			return
		end
		notification.AddProgress(Tag, L("outfitter_lagwarn"))
		SOUND(GENERIC)
	else
		if not mounting then
			return
		end

		overlay_until = RealTime() + 0.5
		timer.Simple(1, function()
			if mounting then
				return
			end

			notification.Kill(Tag)
		end)
		notification.AddProgress(Tag, L("outfitter_mounted"))
		SOUND("garrysmod/content_downloaded.wav")
	end

	mounting = yes
end

function UIFullupdate()
	notification.AddLegacy(L("outfitter_refplystate"), NOTIFY_ERROR, 4)
	SOUND("items/cart_explode_trigger.wav")
end

function UIOnEnforce(client)
	if CanPlaySounds() then
		client:EmitSound("items/powerup_pickup_agility.wav")
	end
end

local fetch_status = {}

function SetUIFetching(source, active, error_code, force)
	local key = tostring(source)
	local id = Tag .. key
	local progress = fetch_status[key]

	if active then
		if progress then
			progress.count = progress.count + 1

			return
		end

		progress = { title = key, count = 1, notify = force or CanDownloadNotification() }
		fetch_status[key] = progress
		SOUND("ui/hint.wav")

		if not progress.notify then
			return
		end

		notification.AddProgress(id, L("outfitter_downloadingnotif", key))

		if tonumber(source) then
			co(function()
				local info = co_steamworks_FileInfo(key)

				if info and info.title and fetch_status[key] == progress then
					progress.title = info.title
					notification.AddProgress(id, L("outfitter_downloadbrack", info.title))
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

	local result = error_code and ExplainErrorCode(error_code, key) or L("outfitter_finished")
	notification.AddProgress(id, progress.title .. " (" .. tostring(result) .. ")")
	timer.Simple(error_code and 4 or 1.5, function()
		if not fetch_status[key] then
			notification.Kill(id)
		end
	end)
end

local next_error = 0

function UIError(...)
	dbgn(2, ...)
	local t = { Color(200, 50, 10), "[Outfitter ERROR] ", color_white, ... }
	local now = RealTime()

	if next_error < now then
		next_error = now + 1
		SOUND("common/warning.wav")
	end

	local parts = {}

	for i = 1, select("#", ...) do
		parts[i] = tostring(select(i, ...))
	end

	local str = table.concat(parts, " ")

	notification.AddLegacy(str, NOTIFY_ERROR, 4)
	chat.AddText(unpack(t))
end

local next_message = 0

function UIMsg(...)
	local t = { Color(50, 200, 10), "[Outfitter] ", color_white, ... }
	local now = RealTime()

	if next_message < now then
		next_message = now + 1
		SOUND("weapons/grenade/tick1.wav")
	end
	chat.AddText(unpack(t))
end

local oversized = {}

function coUIOversizeMsg(client, workshop_id)
	if oversized[workshop_id] then
		return
	end

	oversized[workshop_id] = true

	local file_info = tonumber(workshop_id) and co_steamworks_FileInfo(workshop_id)

	local maxsz = NiceLimitSize(OutfitMaxSize())
	local szstr = ""

	if file_info and istable(file_info) and file_info.size then
		szstr = string.format("(%s) ", string.NiceSize(file_info.size or 0))
	end

	UIMsg(L("outfitter_plyoutfitwarn", IsValid(client) and client:Nick() or tostring(client), szstr, maxsz))
end

-- once per addon: whose outfit was blocked and which blocklist term / rating did it
local blocked_msgs = {}

function coUIBlockedMsg(client, workshop_id)
	workshop_id = tostring(workshop_id)

	if blocked_msgs[workshop_id] then
		return
	end

	blocked_msgs[workshop_id] = true

	local file_info = tonumber(workshop_id) and co_steamworks_FileInfo(workshop_id)
	local reason = istable(file_info) and IsAddonNSFWBlocked(file_info, workshop_id)

	if not reason then
		reason = ExplainErrorCode("blocked title", workshop_id)
	end

	local title = istable(file_info) and isstring(file_info.title) and file_info.title or workshop_id

	UIMsg(L("outfitter_blockedmsg", IsValid(client) and client:Nick() or tostring(client), title, reason))
end

local dependency_failures = {}

function coUIDependencyFailureMsg(client, workshop_id, err, err2)
	local key = table.concat({ tostring(client), tostring(workshop_id), tostring(err), tostring(err2) }, "|")

	if dependency_failures[key] then
		return
	end

	dependency_failures[key] = true

	local detail = err2 and " (" .. (err == "oversize" and string.NiceSize(err2) or tostring(err2)) .. ")" or ""
	local msg = L("outfitter_mounterror", IsValid(client) and client:Nick() or tostring(client), err, detail)

	Msg("[Outfitter] ")
	print(msg)
	UIMsg(msg)
	notification.AddLegacy("[Outfitter] " .. msg, NOTIFY_ERROR, 4)
end

local warned

function UIWarnDownloadFailures(workshop_id)
	workshop_id = tostring(workshop_id or "0")
	SetUIFetching(workshop_id, false, "TIMEOUT ERROR")
	SOUND("common/warning.wav")

	if not warned then
		warned = true
		chat.AddText(Color(255, 100, 100, 255), "!!! ALERT !!! ", Color(255, 144, 144, 255), L("outfitter_steambugalert"))
	end
end
