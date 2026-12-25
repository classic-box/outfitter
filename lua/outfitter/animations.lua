local tag = "outfitter"

module(tag, package.seeall)

local function fix_npc_wrong_anim(client, slot)
	local seq_bad = client:LookupSequence("jump_holding_land")

	if seq_bad <= 0 then
		return
	end

	local seq_ok = client:LookupSequence("jump_land")

	if seq_ok <= 0 then
		return
	end
	client:AnimSetGestureSequence(slot, seq_ok)
end

local Player = FindMetaTable("Player")
_M.original_gesture = rawget(_M, "original_gesture") or Player.AnimRestartGesture

function Player:AnimRestartGesture(slot, act, ...)
	local result = original_gesture(self, slot, act, ...)

	if act == ACT_LAND then
		fix_npc_wrong_anim(self, slot)
	end

	return result
end

do
	local fix_tag = tag .. "_fix_anims"

	local fixing

	local function do_fix()
		fixing = false
		FixLocalPlayerAnimations()
	end

	local function queue_fix()
		if fixing then
			return
		end
		timer.Create(fix_tag, 0.678, 1, do_fix)
		fixing = true
		dbgn(5, "Queueing local player animation fixing due to changed model")
	end

	local last_model_index

	local function create_move()
		local client = LocalPlayer()

		if not IsValid(client) then
			return
		end

		local model_index = client:GetInternalVariable("m_nModelIndex")

		if last_model_index == model_index then
			return
		end

		last_model_index = model_index
		queue_fix()
	end

	hook.Add("CreateMove", fix_tag, create_move)
end

-- Fix TTT and other gamemodes setting playermodel
TTTFIX = engine.ActiveGamemode() == "terrortown" and true or nil

if TTTFIX then
	local ttt_tag = "outfitter_tttfix"

	hook.Add("PrePlayerDraw", ttt_tag, function(client)
		local model = client:GetEnforceModel()

		if not model or model == "" then
			return
		end

		if client == LocalPlayer() then
			return
		end

		if model == client:GetModel() then
			return
		end
		dbgn(11, "fixEnforce", client, client:GetModel(), "->", model)
		client:EnforceModel(model)
	end)
end
