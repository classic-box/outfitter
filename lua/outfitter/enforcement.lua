local Player = FindMetaTable("Player")

local function enforce_ragdoll(ragdoll)
	local model = ragdoll.enforce_model

	if model then
		ragdoll:InvalidateBoneCache()

		ragdoll:SetModel(model)
		ragdoll:InvalidateBoneCache()
	end
end

local ragdolls = {}

function outfitter.ThinkEnforce_DeathRagdoll()
	for ragdoll, count in next, ragdolls do
		if ragdoll:IsValid() and count > 0 then
			ragdolls[ragdoll] = count - 1
			enforce_ragdoll(ragdoll)
		else
			ragdolls[ragdoll] = nil
		end
	end
end

function outfitter.DeathRagdoll_RenderOverride(ragdoll)
	if ragdoll.enforce_model then
		ragdoll:SetModel(ragdoll.enforce_model)

		if ragdolls[ragdoll] then
			ragdoll:InvalidateBoneCache()
		end
	end

	ragdoll:DrawModel()
end

local ragdoll_cache = {}

local function bad_ragdoll(model)
	local cached = ragdoll_cache[model]

	if cached ~= nil then
		return cached
	end

	ragdoll_cache[model] = false

	local size = file.Size(string.gsub(model, "%.mdl$", ".phy"), "GAME")

	cached = size and size > 100000 or false
	ragdoll_cache[model] = cached

	return cached
end

function outfitter.OnDeathRagdollCreated(ragdoll, client)
	local model = client:GetEnforceModel()

	if not model then
		return
	end

	if bad_ragdoll(model) and not outfitter.IsUnsafe() then
		outfitter.dbgn(2, "Bad ragdoll", model)

		return
	end

	ragdoll.enforce_model = model
	ragdolls[ragdoll] = 8
	enforce_ragdoll(ragdoll)

	ragdoll.RenderOverride = outfitter.DeathRagdoll_RenderOverride
end

local function enforce(client)
	if client.enforce_model then
		client:SetModel(client.enforce_model)
		client:ResetHull()
	end
end

local enforce_models = {}

function outfitter.ThinkEnforce()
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
function outfitter.StartEnforcing(client)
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

function Player.EnforceModel(client, model, skip_validation)
	outfitter.dbg("EnforceModel", client, model or "UNENFORCE")

	if not model then
		if client.original_model then
			client:SetModel(client.original_model)
			client.original_model = nil
		end

		client.enforce_model = nil

		-- Reset predicted animations when the server model is restored.
		if client == LocalPlayer() then
			outfitter.FixLocalPlayerAnimations(true)
		end

		return true
	end

	if not skip_validation and not outfitter.HasMDL(model) then
		return false, "invalid"
	end

	local changed = client:GetModel() ~= model
	remember_server_model(client)
	client.enforce_model = model

	outfitter.StartEnforcing(client)

	if client == LocalPlayer() and changed then
		outfitter.LazyFullupdate(model)

		if client:IsListenServerHost() then
			outfitter.FixLocalPlayerAnimations(true)
		end
	end

	return true
end

function Player.GetEnforceModel(client)
	return client.enforce_model
end

function outfitter.OnPlayerInPVS(client)
	if not client.enforce_model then
		return
	end

	remember_server_model(client)
	outfitter.StartEnforcing(client)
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

hook.Add("PlayerPostThink", "outfitter", enforce_local)
hook.Add("PlayerTick", "outfitter", enforce_local)

local pending_model, last_model

function outfitter.ThinkFullupdate()
	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	if pending_model and util.IsValidModel(pending_model) then
		pending_model = nil
		outfitter.FixLocalPlayerAnimations(true)
	end

	local model = client:GetModel()

	if model ~= last_model then
		last_model = model

		if model and not util.IsValidModel(model) then
			pending_model = model
		end
	end
end

function outfitter.LazyFullupdate(model)
	pending_model = model
end

local elapsed = 0

function outfitter.GetElapsedInteractive()
	return elapsed
end

local function elapsed_think()
	local frame_time = FrameTime()
	frame_time = frame_time > 0.3 and 0.3 or frame_time
	elapsed = elapsed + frame_time
end

local function think()
	outfitter.ThinkEnforce()
	outfitter.ThinkEnforce_DeathRagdoll()
	outfitter.ThinkFullupdate()
	elapsed_think()
end

hook.Add("Think", "outfitter", think)

do
	local function refresh_hands()
		local hands = LocalPlayer():GetHands()

		if not hands or not hands:IsValid() then
			return
		end

		local model = hands:GetModel()

		if not model then
			return
		end

		hands:SetModel(model)
	end

	local original_hands, hand_model

	local function pre_draw_player_hands(hands)
		if not hand_model then
			if original_hands then
				hands:SetModel(original_hands)
			end

			original_hands = nil
			hook.Remove("PreDrawPlayerHands", "outfitter")

			return
		end

		local current = hands:GetModel()

		if current ~= hand_model then
			original_hands = original_hands or current
			hands:SetModel(hand_model)
		end
	end

	function outfitter.EnforceHands(model, skin, bodygroup)
		hand_model = model

		local hands = { mdl = model, skin = skin, bodygroup = bodygroup }
		LocalPlayer().outfitter_hands = hands

		if hand_model then
			if not timer.Exists("outfitter_handshack") then
				timer.Create("outfitter_handshack", 5, 0, refresh_hands)
			end

			hook.Add("PreDrawPlayerHands", "outfitter", pre_draw_player_hands)
		else
			timer.Remove("outfitter_handshack")
		end
	end
end
