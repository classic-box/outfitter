local Player = FindMetaTable("Player")

util.AddNetworkString("OFSkin")
util.AddNetworkString("outfitter_rate_limit")

function outfitter.RateLimitMessage(client, remaining)
	net.Start("outfitter_rate_limit")
	net.WriteUInt(math.ceil(remaining), 8)
	net.Send(client)
end

local precache_entity

function outfitter.PrecacheModel(model)
	local loaded = util.IsModelLoaded(model)

	if loaded then
		return
	end

	outfitter.dbg("ADDING TO LIST", string.format("%q", model))

	if StringTable then
		StringTable("modelprecache"):AddString(true, model)

		return
	end

	if not precache_entity or not precache_entity:IsValid() then
		precache_entity = ents.Create("base_entity")

		if not precache_entity or not precache_entity:IsValid() then
			return
		end

		precache_entity:SetNoDraw(true)
		precache_entity:Spawn()
		precache_entity:SetNoDraw(true)
	end

	precache_entity:SetModel(model)
end

function Player.OutfitSuppress(client, suppress, token)
	assert(IsValid(client) and client:IsPlayer(), "OutfitSuppress: expected a player")

	if not isstring(token) or token == "" then
		return false, "OutfitSuppress: token must be a string"
	end

	local active_tokens = client.outfitter_suppress_set or {}
	local token_order = client.outfitter_suppress_order or {}
	client.outfitter_suppress_set = active_tokens
	client.outfitter_suppress_order = token_order

	if suppress then
		if active_tokens[token] then
			return false
		end

		if not next(token_order) then
			client.outfitter_suppress_saved = client:GetNetData("OF")
			outfitter.SHNetworkOutfit(client)
		end

		active_tokens[token] = true
		token_order[#token_order + 1] = token
		client:SetNW2String("outfitter_suppress", token, true)

		return true
	end

	if not active_tokens[token] then
		return false
	end

	active_tokens[token] = nil

	for i, active_token in ipairs(token_order) do
		if active_token == token then
			table.remove(token_order, i)
			break
		end
	end

	if not next(token_order) then
		local saved = client.outfitter_suppress_saved
		client.outfitter_suppress_saved = nil

		if saved then
			local model, source, manifest = outfitter.DecodeOutfitterPayload(saved)
			client:OutfitSetInfo(model, source, client.outfitter_skin, nil, manifest)
			client:SetNetData("OF", saved)
		else
			outfitter.SHNetworkOutfit(client)
		end

		client:SetNW2String("outfitter_suppress", "", true)
	else
		client:SetNW2String("outfitter_suppress", token_order[1], true)
	end

	return true
end

function outfitter.NetData(client, key, value)
	if key ~= "OF" then
		return
	end

	if client:GetOutfitSuppress() then
		return false
	end

	local model, source, manifest

	if value ~= nil then
		model, source, manifest = outfitter.DecodeOutfitterPayload(value)

		if not model then
			return false
		end
	end

	if hook.Run("CanOutfit", client, model, source) == false then
		return false
	end

	if model then
		local limited, remaining = client:NetDataShouldLimit("OF", util.IsModelLoaded(model) and 3 or 14)

		if limited then
			outfitter.RateLimitMessage(client, math.abs(remaining))

			return false
		end

		outfitter.PrecacheModel(model)
	end

	-- Do not mutate the accepted outfit when a payload fails validation or rate limiting.
	local skin = client.outfitter_skin
	client:OutfitSetInfo(model, source, skin, nil, manifest)

	if model and skin and hook.Run("OutfitterCanSkin", client, skin, model) ~= false then
		client:SetSkin(skin)
	end

	return true
end

net.Receive("OFSkin", function(_, client)
	local skin = net.ReadUInt(10)
	local model = client:OutfitInfo()

	if hook.Run("OutfitterCanSkin", client, skin, model) == false then
		return
	end

	client.outfitter_skin = skin

	if model then
		client:SetSkin(skin)
	end
end)

--[=[
util.AddNetworkString("OFDebug")

-- Debug: admin copies their own outfit (incl. skin + bodygroups) onto a bot.
net.Receive("OFDebug", function(len, client)
	if not IsValid(client) or not client:IsAdmin() then
		return
	end

	local bot = net.ReadEntity()

	if not IsValid(bot) or not bot:IsPlayer() or not bot:IsBot() then
		return
	end

	local model = net.ReadString()
	local download_info = net.ReadString()
	local encoded_manifest = net.ReadString()
	local skin = net.ReadUInt(10)
	local groups = net.ReadString()
	local manifest

	if encoded_manifest ~= "" then
		manifest = outfitter.NormalizeDependencyManifest(util.JSONToTable(encoded_manifest))

		if not manifest then
			return
		end
	end

	if model == "" then
		model = nil
	end

	if not outfitter.SHNetworkOutfit(bot, model, download_info, manifest) then
		return
	end

	bot.outfitter_skin = skin
	bot:SetSkin(skin)

	-- Newer clients send the packed value. Older ones sent name=value pairs.
	if tonumber(groups) then
		bot:SetBodyGroupData(tonumber(groups))
	else
		for key, value in string.gmatch(groups, "([^,=]+)=(%d+)") do
			local index = bot:FindBodygroupByName(key)

			if index >= 0 then
				bot:SetBodygroup(index, tonumber(value))
			end
		end
	end
end)
]=]

CreateConVar("outfitter_workshop_enabled", "0", FCVAR_ARCHIVE, "Make clients download and mount workshop addon 3847537889")

local function apply_outfitter_workshop()
	if GetConVar("outfitter_workshop_enabled"):GetBool() then
		resource.AddWorkshop("3847537889")
		outfitter.dbgn(1, "outfitter_workshop_enabled=1, requiring workshop addon 3847537889 for clients")
	else
		resource.AddSingleFile("materials/icon64/outfitter.png")
	end
end

cvars.AddChangeCallback("outfitter_workshop_enabled", apply_outfitter_workshop)
apply_outfitter_workshop()

--[=[
function outfitter.TestOutfitsOnBots()
	local t = {
		{ "models/alvaroports/vrchat/spectrelightpm.mdl", 3731746852, { version = 1, dependencies = { "3486238431" } } },
		{ "models/pdthcloaker/pdthcloaker.mdl", "https://g3cf.metastruct.net/playermodel_test_1.gma" },
		{ "models/player/dewobedil/persona/yu/default_p.mdl", 1640675931 },
		{ "models/player/fillipuster/fillipuster.mdl", 1982247237 },
		{ "models/epangelmatikes/revan/revan.mdl", 2018997751 },
		{ "models/pechenko_121/deadpool/chr_deadpool2.mdl", 200700693 },
		{ "models/pechenko_121/deadpool/chr_deadpoolclassic.mdl", 200700693 },
		{ "models/raptor_player/raptor_player_red.mdl", 609850164 },
		{ "models/player/scoutplayer/scout.mdl", 352668843 },
		{ "models/player/vimeinen.mdl", 572932796 },
		{ "models/argonian.mdl", 646729594 },
		{ "models/captainbigbutt/vocaloid/apocalypse_miku.mdl", 629121990 },
		{ "models/player_chibiterasu.mdl", 503568129 },
	}

	for k, v in next, player.GetBots() do
		local of = t[(k - 1) % #t + 1]
		outfitter.PrecacheModel(of[1])
		outfitter.SHNetworkOutfit(v, unpack(of))
	end
end

concommand.Add("outfitter_testmode", function(client)
	if IsValid(client) and not client:IsSuperAdmin() then
		return
	end

	timer.Simple(3, function()
		if not player.GetBots()[1] then
			RunConsoleCommand("bot")

			RunConsoleCommand("bot_zombie", "1")
		end
		timer.Simple(1, function()
			local bot = player.GetBots()[1]

			if not IsValid(bot) then
				return
			end
			bot:GodEnable()
			outfitter.TestOutfitsOnBots()
		end)
	end)
end, nil, "(Admin) Spawn bots with test outfits")
]=]
