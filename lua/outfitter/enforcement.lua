module("outfitter", package.seeall)

local Player = FindMetaTable("Player")

local function enforce_ragdoll(rag)
	local model = rag.enforce_model

	if model then
		rag:InvalidateBoneCache()

		rag:SetModel(model)
		rag:InvalidateBoneCache()
	end
end

local ragdolls = {}

function ThinkEnforce_DeathRagdoll()
	for rag, count in next, ragdolls do
		if rag:IsValid() and count > 0 then
			ragdolls[rag] = count - 1
			enforce_ragdoll(rag)
		else
			ragdolls[rag] = nil
		end
	end
end

function DeathRagdoll_RenderOverride(rag)
	if rag.enforce_model then
		rag:SetModel(rag.enforce_model)

		if ragdolls[rag] then
			rag:InvalidateBoneCache()
		end
	end
	rag:DrawModel()
end

local cache = {}

local function bad_ragdoll(model)
	local cached = cache[model]

	if cached ~= nil then
		return cached
	end

	cache[model] = false

	local size = file.Size(string.gsub(model, "%.mdl$", ".phy"), "GAME")

	cached = size and size > 100000 or false
	cache[model] = cached

	return cached
end

function OnDeathRagdollCreated(rag, client)
	local model = client:GetEnforceModel()

	if not model then
		return
	end

	if bad_ragdoll(model) then
		dbgn(2, "Bad ragdoll", model)

		if not IsUnsafe() then
			return
		end
	end

	rag.enforce_model = model
	ragdolls[rag] = 8
	enforce_ragdoll(rag)

	rag.RenderOverride = DeathRagdoll_RenderOverride
end

local function enforce(client)
	if client.enforce_model then
		client:SetModel(client.enforce_model)
		client:ResetHull()
	end
end

local enforce_models = {}

function ThinkEnforce()
	for client, count in next, enforce_models do
		if client:IsValid() and count > 0 then
			enforce_models[client] = count - 1
			enforce(client)
		else
			enforce_models[client] = nil
		end
	end
end

-- Keep applying the model briefly while the server and gamemode finish spawning the player.
function StartEnforcing(client)
	enforce_models[client] = 34
	enforce(client)
end

local function remember_server_model(client)
	local model = client:GetModel()

	if not model or model == "" or model == "models/error.mdl" or model == "models/player.mdl" then
		return
	end

	if model ~= client.enforce_model then
		client.original_model = model
	end
end

function Player.EnforceModel(client, model, nocheck)
	dbg("EnforceModel", client, model or "UNENFORCE")

	if not model then
		if client.original_model then
			client:SetModel(client.original_model)
			client.original_model = nil
		end

		client.enforce_model = nil

		-- need to fullupdate or it doesn't reset either
		if client == LocalPlayer() then
			FixLocalPlayerAnimations(true)
		end

		return true
	end

	if not nocheck and not HasMDL(model) then
		return false, "invalid"
	end

	local changed = client:GetModel() ~= model
	remember_server_model(client)
	client.enforce_model = model

	StartEnforcing(client)

	if client == LocalPlayer() and changed then
		LazyFullupdate(model)

		if client:GetNWBool("IsListenServerHost", false) then
			FixLocalPlayerAnimations(true)
		end
	end

	return true
end

function Player.GetEnforceModel(client)
	return client.enforce_model
end

function OnPlayerInPVS(client)
	if not client.enforce_model then
		return
	end

	remember_server_model(client)
	StartEnforcing(client)
end

-- Prediction can restore the server model in either player callback.
local recursing = false

local function enforce_local(client)
	if recursing or client ~= LocalPlayer() then
		return
	end

	recursing = true
	enforce(client)
	recursing = false
end

hook.Add("PlayerPostThink", Tag, enforce_local)
hook.Add("PlayerTick", Tag, enforce_local)

local pending_model, last_model

function ThinkFullupdate()
	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	if pending_model and util.IsValidModel(pending_model) then
		pending_model = nil
		FixLocalPlayerAnimations(true)
	end

	local model = client:GetModel()

	if model ~= last_model then
		last_model = model

		if model and not util.IsValidModel(model) then
			pending_model = model
		end
	end
end

function LazyFullupdate(model)
	pending_model = model
end

local elapsed = 0

function GetElapsedInteractive()
	return elapsed
end

local function elapsed_think()
	local ft = FrameTime()
	ft = ft > 0.3 and 0.3 or ft
	elapsed = elapsed + ft
end

local function think()
	ThinkEnforce()
	ThinkEnforce_DeathRagdoll()
	ThinkFullupdate()
	elapsed_think()
end

hook.Add("Think", Tag, think)

do
	local HANDS_TIMER = Tag .. "_handshack"

	local function refresh_hands()
		local h = LocalPlayer():GetHands()

		if not h or not h:IsValid() then
			return
		end

		local m = h:GetModel()

		if not m then
			return
		end
		h:SetModel(m)
	end

	local original_hands, hand_model

	local function pre_draw_player_hands(ent)
		if not hand_model then
			if original_hands then
				ent:SetModel(original_hands)
			end

			original_hands = nil
			hook.Remove("PreDrawPlayerHands", Tag)

			return
		end

		local current = ent:GetModel()

		if current ~= hand_model then
			original_hands = original_hands or current
			ent:SetModel(hand_model)
		end
	end

	function EnforceHands(model, skin, bodygroup)
		hand_model = model

		local t = { mdl = model, skin = skin, bodygroup = bodygroup }
		LocalPlayer().outfitter_hands = t

		if hand_model then
			if not timer.Exists(HANDS_TIMER) then
				timer.Create(HANDS_TIMER, 5, 0, refresh_hands)
			end

			hook.Add("PreDrawPlayerHands", Tag, pre_draw_player_hands)
		else
			timer.Remove(HANDS_TIMER)
		end
	end
end
