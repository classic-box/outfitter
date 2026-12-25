local tag = "outfitter"
local net_tag = "OF"
local skin_channel = "OFSkin"

module(tag, package.seeall)

_M.NTagSkin = skin_channel
_M.NTag = net_tag

hook.Add("NetData", tag, function(...)
	return NetData(...)
end)

-- Payloads this client sent for itself recently. When they echo back from the server
-- they must not override a newer local choice, since several can be in transit at once.
local sent_recently = {}
local SENT_TTL = 30

local function mark_sent(encoded)
	local now = RealTime()

	for key, sent in pairs(sent_recently) do
		if now - sent >= SENT_TTL then
			sent_recently[key] = nil
		end
	end

	sent_recently[encoded or ""] = now
end

local function was_sent_recently(encoded)
	local t = sent_recently[encoded or ""]

	return t and RealTime() - t < SENT_TTL
end

function SHNetworkOutfit(client, model, source, manifest)
	local encoded, err

	if model then
		encoded, err = EncodeOutfitterPayload(model, source, manifest)

		if not encoded then
			return false, err
		end
	end

	if CLIENT and client == LocalPlayer() then
		mark_sent(encoded)
	end

	if SERVER then
		client:OutfitSetInfo(model, source, client.outfitter_skin, nil, manifest)
	end
	client:SetNetData(net_tag, encoded)

	return true
end

if SERVER then
	return
end

function NetData(plid, k, val)
	if k ~= net_tag then
		return
	end

	local client = findpl(plid)
	dbg("NetData", client or plid, k, "<-", val)

	if not client then
		dbgn(11, "Skip netdata callback for", plid)

		return
	end

	OnPlayerVisible(client, net.IsPlayerVarsBurst())
end

local outfitter_dbg_test_noserver = CreateClientConVar(
	"outfitter_dbg_test_noserver",
	"0",
	true,
	false,
	"1 = ignore outfits the server networks for you (the old behaviour): other players see them, but you keep wearing your own. "
		.. "0 = wear them yourself too, unless an OutfitterFromServer hook returns false."
)

-- The server (or an addon on it) changed the outfit networked for the local player.
-- Our own outfit is normally chosen client-side, so only adopt what we did not send.
local function on_server_set_my_outfit(me, new, model, download_info, dependency_manifest)
	if was_sent_recently(new) then
		dbgn(2, "OnPlayerVisible", "LocalPlayer", "own outfit echoed back")

		return
	end

	local cur_mdl, cur_download_info = me:OutfitInfo()

	if
		cur_mdl == model
		and tostring(cur_download_info) == tostring(download_info)
		and DependencyManifestID(me:OutfitDependencyManifest()) == DependencyManifestID(dependency_manifest)
	then
		return
	end

	if outfitter_dbg_test_noserver:GetBool() then
		dbg("OnPlayerVisible", "SKIP", "LocalPlayer", "outfitter_dbg_test_noserver")

		return
	end

	if hook.Run("OutfitterFromServer", me, model, download_info, dependency_manifest) == false then
		dbg("OnPlayerVisible", "SKIP", "LocalPlayer", "OutfitterFromServer hook")

		return
	end

	dbg("OnPlayerVisible", "LocalPlayer", "wearing outfit set by server:", model or "unset", download_info)
	OnChangeOutfit(me, model, download_info, nil, nil, dependency_manifest)
end

-- Repeatedly called on all visible players and sometimes invisible players due to dormant player state updates
function OnPlayerVisible(client, initial_sendings)
	-- check for changed outfit data
	local new = client:GetNetData(net_tag)
	local old = client.outfitter_nvar

	if new == old then
		return
	end

	client.outfitter_nvar_burst = initial_sendings

	local me = LocalPlayer()

	if client ~= me and new then
		if not IsEnabled() then
			client.outfitter_nvar = nil
			dbgn(2, "OnPlayerVisible", "IsEnabled", client)

			return
		end

		if VisibleFilter(me, client) then
			dbgn(2, "OnPlayerVisible", "VisibleFiltering", client)

			return
		end

		if IsHighPerf() then
			dbgn(2, "OnPlayerVisible", "high perf blocking")

			return
		end
	end

	local model, download_info, dependency_manifest

	if new then
		model, download_info, dependency_manifest = DecodeOutfitterPayload(new)

		if not model then
			return
		end

		local result = hook.Run("CanOutfit", client, model, download_info)

		if result == false then
			return
		end

		if result ~= true and not IsFriendly(client) then
			dbgn(3, "OnPlayerVisible", "unfriendly", client)

			return
		end
	end

	client.outfitter_nvar = new

	hook.Run("CouldOutfit", client, model, download_info)

	dbgn(2, "OnPlayerVisible", client == me and "SKIP" or client, model or "UNSET?", download_info)

	if client == me then
		return on_server_set_my_outfit(me, new, model, download_info, dependency_manifest)
	end

	OnChangeOutfit(client, model, download_info, nil, nil, dependency_manifest)
end

hook.Add("NetworkEntityCreated", tag, function(ent)
	if ent:IsPlayer() then
		OnPlayerVisible(ent)
	elseif ent:GetClass() == "class C_HL2MPRagdoll" then
		local owner = ent:GetRagdollOwner()

		if IsValid(owner) then
			OnDeathRagdollCreated(ent, owner)

			return
		end
	end
end)

local function on_player_pvs(client, inpvs)
	if inpvs == false then
		return
	end
	OnPlayerInPVS(client)
end

hook.Add("NotifyShouldTransmit", tag, function(client, inpvs)
	if client:IsPlayer() then
		on_player_pvs(client, inpvs)
	end
end)

-- I want to tell others about my outfit
function NetworkOutfit(...)
	return SHNetworkOutfit(LocalPlayer(), ...)
end

function RequestSkin(n)
	n = math.Clamp(math.floor(tonumber(n) or 0), 0, 1023)
	LocalPlayer().outfitter_skin = n

	RunConsoleCommand("cl_playerskin", tostring(n))
	LocalPlayer():SetSkin(n)

	net.Start(skin_channel)
	net.WriteUInt(n, 10)
	net.SendToServer()
end

local debug_channel = "OFDebug"
_M.NTagDebug = debug_channel

local function send_bot_outfit(bot, clear)
	if not IsValid(bot) then
		return false, "no target"
	end

	if not bot:IsPlayer() or not bot:IsBot() then
		return false, "not a bot"
	end

	local me = LocalPlayer()
	local model, source, skin, _, manifest = me:OutfitInfo()

	if not clear and not model then
		return false, "no outfit"
	end

	net.Start(debug_channel)
	net.WriteEntity(bot)
	net.WriteString(clear and "" or model)
	net.WriteString(clear and "" or tostring(source or ""))
	net.WriteString(not clear and manifest and util.TableToJSON(manifest) or "")
	net.WriteUInt(not clear and skin or 0, 10)
	net.WriteString(tostring(not clear and me:GetBodyGroupData() or 0))
	net.SendToServer()

	return true
end

function SendDebugOutfitToBot(bot)
	return send_bot_outfit(bot, false)
end

function SendDebugClearOutfit(bot)
	return send_bot_outfit(bot, true)
end

local function bot_command(_, command, args)
	local me = LocalPlayer()

	if not IsValid(me) then
		return
	end

	local developer = GetConVar("developer")

	if not developer or not developer:GetBool() or not me:IsAdmin() then
		chat.AddText("[Outfitter] Requires developer 1 and admin")

		return
	end

	local index = tonumber(args[1])
	local bot = index and Entity(index) or me:GetEyeTrace().Entity

	if not IsValid(bot) or not bot:IsPlayer() or not bot:IsBot() then
		chat.AddText("[Outfitter] Aim at a bot or pass its entity index")

		return
	end

	local copy = command == "outfitter_debug_setbot_outfit"
	local send = copy and SendDebugOutfitToBot or SendDebugClearOutfit
	local ok, err = send(bot)

	if not ok then
		chat.AddText("[Outfitter] " .. tostring(err))

		return
	end

	local action = copy and "Copied your outfit to " or "Cleared the outfit of "
	chat.AddText("[Outfitter] " .. action .. bot:Nick() .. " (" .. bot:EntIndex() .. ")")
end

concommand.Add("outfitter_debug_setbot_outfit", bot_command, nil, "Copy your outfit to a bot (developer 1 + admin)")
concommand.Add("outfitter_debug_clearbot_outfit", bot_command, nil, "Remove the outfit from a bot (developer 1 + admin)")
