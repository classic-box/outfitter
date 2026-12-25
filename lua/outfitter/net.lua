hook.Add("NetData", "outfitter", function(...)
	return outfitter.NetData(...)
end)

-- Ignore echoes of earlier submissions so they cannot overwrite a newer local choice.
local sent_recently = {}
local ECHO_TIMEOUT = 30

local function mark_sent(encoded)
	local now = RealTime()

	for key, sent_at in pairs(sent_recently) do
		if now - sent_at >= ECHO_TIMEOUT then
			sent_recently[key] = nil
		end
	end

	sent_recently[encoded or ""] = now
end

local function was_sent_recently(encoded)
	local sent_at = sent_recently[encoded or ""]

	return sent_at and RealTime() - sent_at < ECHO_TIMEOUT
end

function outfitter.SHNetworkOutfit(client, model, source, manifest)
	local encoded, err

	if model then
		encoded, err = outfitter.EncodeOutfitterPayload(model, source, manifest)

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

	client:SetNetData("OF", encoded)

	return true
end

if SERVER then
	return
end

net.Receive("outfitter_rate_limit", function()
	chat.AddText("[Outfitter] ", outfitter.L("outfitter_rate_limit", net.ReadUInt(8)))
end)

function outfitter.NetData(user_id, key, value)
	if key ~= "OF" then
		return
	end

	local client = outfitter.findpl(user_id)
	outfitter.dbg("NetData", client or user_id, key, "<-", value)

	if not client then
		outfitter.dbgn(11, "Skip netdata callback for", user_id)

		return
	end

	outfitter.OnPlayerVisible(client, net.IsPlayerVarsBurst())
end

--[=[
local outfitter_dbg_test_noserver = CreateClientConVar(
	"outfitter_dbg_test_noserver",
	"0",
	true,
	false,
	"1 = ignore outfits the server networks for you (the old behaviour): other players see them, but you keep wearing your own. "
		.. "0 = wear them yourself too, unless an OutfitterFromServer hook returns false."
)
]=]

local function apply_server_outfit(me, new, model, download_info, dependency_manifest)
	if was_sent_recently(new) then
		outfitter.dbgn(2, "OnPlayerVisible", "LocalPlayer", "own outfit echoed back")

		return
	end

	local current_model, current_source = me:OutfitInfo()

	if
		current_model == model
		and tostring(current_source) == tostring(download_info)
		and outfitter.DependencyManifestID(me:OutfitDependencyManifest()) == outfitter.DependencyManifestID(dependency_manifest)
	then
		return
	end

	--[=[
	if outfitter_dbg_test_noserver:GetBool() then
		-- outfitter.dbg("OnPlayerVisible", "SKIP", "LocalPlayer", "outfitter_dbg_test_noserver")

		return
	end
	]=]

	if hook.Run("OutfitterFromServer", me, model, download_info, dependency_manifest) == false then
		outfitter.dbg("OnPlayerVisible", "SKIP", "LocalPlayer", "OutfitterFromServer hook")

		return
	end

	outfitter.dbg("OnPlayerVisible", "LocalPlayer", "wearing outfit set by server:", model or "unset", download_info)
	outfitter.OnChangeOutfit(me, model, download_info, nil, nil, dependency_manifest)
end

-- Dormancy updates can trigger this even when a player is out of sight.
function outfitter.OnPlayerVisible(client, initial_burst)
	local new = client:GetNetData("OF")
	local old = client.outfitter_nvar

	if new == old then
		return
	end

	client.outfitter_nvar_burst = initial_burst

	local me = LocalPlayer()

	if client ~= me and new then
		if not outfitter.IsEnabled() then
			client.outfitter_nvar = nil
			outfitter.dbgn(2, "OnPlayerVisible", "IsEnabled", client)

			return
		end

		if outfitter.VisibleFilter(me, client) then
			outfitter.dbgn(2, "OnPlayerVisible", "VisibleFiltering", client)

			return
		end

		if outfitter.IsHighPerf() then
			outfitter.dbgn(2, "OnPlayerVisible", "high perf blocking")

			return
		end
	end

	local model, download_info, dependency_manifest

	if new then
		model, download_info, dependency_manifest = outfitter.DecodeOutfitterPayload(new)

		if not model then
			return
		end

		local result = hook.Run("CanOutfit", client, model, download_info)

		if result == false then
			return
		end

		if result ~= true and not outfitter.IsFriendly(client) then
			outfitter.dbgn(3, "OnPlayerVisible", "unfriendly", client)

			return
		end
	end

	client.outfitter_nvar = new

	hook.Run("CouldOutfit", client, model, download_info)

	outfitter.dbgn(2, "OnPlayerVisible", client == me and "SKIP" or client, model or "UNSET?", download_info)

	if client == me then
		return apply_server_outfit(me, new, model, download_info, dependency_manifest)
	end

	outfitter.OnChangeOutfit(client, model, download_info, nil, nil, dependency_manifest)
end

hook.Add("NetworkEntityCreated", "outfitter", function(entity)
	if entity:IsPlayer() then
		outfitter.OnPlayerVisible(entity)
	elseif entity:GetClass() == "class C_HL2MPRagdoll" then
		local owner = entity:GetRagdollOwner()

		if IsValid(owner) then
			outfitter.OnDeathRagdollCreated(entity, owner)

			return
		end
	end
end)

local function on_player_pvs(client, in_pvs)
	if in_pvs == false then
		return
	end

	outfitter.OnPlayerInPVS(client)
end

hook.Add("NotifyShouldTransmit", "outfitter", function(client, in_pvs)
	if client:IsPlayer() then
		on_player_pvs(client, in_pvs)
	end
end)

function outfitter.NetworkOutfit(...)
	return outfitter.SHNetworkOutfit(LocalPlayer(), ...)
end

function outfitter.RequestSkin(skin_id)
	skin_id = math.Clamp(math.floor(tonumber(skin_id) or 0), 0, 1023)
	LocalPlayer().outfitter_skin = skin_id

	RunConsoleCommand("cl_playerskin", tostring(skin_id))
	LocalPlayer():SetSkin(skin_id)

	net.Start("OFSkin")
	net.WriteUInt(skin_id, 10)
	net.SendToServer()
end

--[=[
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

	net.Start("OFDebug")
	net.WriteEntity(bot)
	net.WriteString(clear and "" or model)
	net.WriteString(clear and "" or tostring(source or ""))
	net.WriteString(not clear and manifest and util.TableToJSON(manifest) or "")
	net.WriteUInt(not clear and skin or 0, 10)
	net.WriteString(tostring(not clear and me:GetBodyGroupData() or 0))
	net.SendToServer()

	return true
end

function outfitter.SendDebugOutfitToBot(bot)
	return send_bot_outfit(bot, false)
end

function outfitter.SendDebugClearOutfit(bot)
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
	local send = copy and outfitter.SendDebugOutfitToBot or outfitter.SendDebugClearOutfit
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
]=]
