module("outfitter", package.seeall)

local function open_model(file_handle, size)
	local model, err, detail = mdlinspect.Open(file_handle)

	if not model then
		return nil, err, detail
	end

	if model.version < 44 or model.version > 49 then
		return false, "bad model version"
	end

	local parsed, reason = model:ParseHeader()

	if not parsed then
		return false, reason or "hdr"
	end

	if not model.bone_count or model.bone_count <= 2 then
		return false, "nobones"
	end

	if size and not model:Validate(size) then
		return false, "valid"
	end

	return model
end

local player_animations = {
	["models/m_anm.mdl"] = true,
	["models/f_anm.mdl"] = true,
	["models/z_anm.mdl"] = true,
}

local player_attachments = {
	eyes = true,
	mouth = true,
	anim_attachment_head = true,
	anim_attachment_RH = true,
	anim_attachment_LH = true,
}

local function check_player(model)
	local has_animations = false

	for _, entry in ipairs(model:IncludedModels()) do
		local path = entry[2]

		if path and string.find(path, "_arms_", 1, true) then
			return false, "arms"
		end

		if path and not string.match(path, "%.mdl$") then
			return false, "badinclude", path
		end

		if player_animations[path] then
			has_animations = true
		end
	end

	if has_animations or CLIENT and IsUnsafe() then
		return true, has_animations
	end

	local attachments = model:Attachments()

	if not attachments or not next(attachments) then
		return false, "noattachments"
	end

	for _, entry in ipairs(attachments) do
		if player_attachments[entry[1]] then
			return true, false
		end
	end

	return false, "attachments"
end

local invalid_hand_bones = {
	["valvebiped.bip01_r_foot"] = true,
	["valvebiped.bip01_head1"] = true,
	["valvebiped.bip01_head"] = true,
}

local spines = {
	["valvebiped.bip01_spine4"] = true,
	["valvebiped.bip01_spine3"] = true,
	["valvebiped.bip01_spine2"] = true,
	["valvebiped.bip01_spine1"] = true,
}

local arm_bones = {
	["valvebiped.bip01_r_clavicle"] = true,
	["valvebiped.bip01_r_upperarm"] = true,
	["valvebiped.bip01_r_forearm"] = true,
	["valvebiped.bip01_r_hand"] = true,
	["valvebiped.bip01_l_hand"] = true,
}

local function check_hands(model)
	for _, entry in ipairs(model:IncludedModels()) do
		local path = entry[2]

		if path == "models/m_anm.mdl" then
			return false, "player"
		end

		if path and not string.match(path, "%.mdl$") then
			return false, "badinclude", path
		end
	end

	local has_spine, has_arm

	for _, bone in ipairs(model:BoneNames()) do
		local name = string.lower(bone)

		if invalid_hand_bones[name] then
			return false, "bones", name
		end

		has_spine = has_spine or spines[name]
		has_arm = has_arm or arm_bones[name]
	end

	if not has_spine or not has_arm then
		return false, "bones"
	end

	for _, entry in ipairs(model:Attachments() or {}) do
		local name = entry[1]

		if name == "eyes" or name == "anim_attachment_head" or name == "mouth" then
			return false, "player"
		end
	end

	return true
end

function MDLIsPlayermodel(handle, size)
	local model, reason, detail = open_model(handle, size)

	if not model then
		return model, reason, detail
	end

	return check_player(model)
end

function MDLIsHands(handle, size)
	local model, reason, detail = open_model(handle, size)

	if not model then
		return model, reason, detail
	end

	return check_hands(model)
end

-- Inspect both roles from one header, even for an unmounted Workshop file.
function InspectOutfitModel(handle, size, has_physics)
	local model, reason = open_model(handle, size)

	if not model then
		return false, false, reason, reason
	end

	local playable, animation_or_error = check_player(model)
	local hands, hands_error = check_hands(model)
	local player_error

	if not playable then
		player_error = animation_or_error
	elseif not has_physics and not animation_or_error then
		playable, player_error = false, "physics"
	end

	if playable and has_physics then
		hands, hands_error = false, "physics"
	end

	if playable and hands then
		return false, false, "ambiguous", "ambiguous"
	end

	return playable, hands, player_error, hands_error
end

local MAX_NUM_LODS = 8

function ParseVVD(f)
	local dat = {}
	dat.id = f:Read(4)

	if dat.id ~= "IDSV" then
		return nil, "not vvd"
	end

	dat.version = f:ReadLong()

	if (dat.version or 9999) > 10 then
		return nil, "invalid vvd"
	end

	dat.checksum = f:ReadLong()
	dat.numLODs = f:ReadLong()

	if (dat.numLODs or 9999) > MAX_NUM_LODS then
		return nil, "invalid vvd"
	end

	local t = {}

	for i = 1, MAX_NUM_LODS do
		t[i] = f:ReadLong()
	end

	dat.numLODVertexes = t
	dat.numFixups = f:ReadLong()
	dat.fixupTableStart = f:ReadLong()
	dat.vertexDataStart = f:ReadLong()
	dat.tangentDataStart = f:ReadLong()

	return dat
end

function ValidateVVDVerts(source)
	local handle = source

	if isstring(source) then
		handle = file.Open(source, "rb", "GAME")
	end

	if not handle then
		return nil, "file missing"
	end

	local data, err = ParseVVD(handle)

	if isstring(source) then
		handle:Close()
	end

	if not data then
		return nil, err
	end

	local count = data.numLODVertexes[1]

	if not count or count < 0 then
		return nil, "invalid vvd"
	end

	local limit = jit.arch == "x64" and 131072 or 64534

	if count > limit then
		return false, "maxverts", count
	end

	return true, count
end

local r_drawdecals = CLIENT and GetConVar("r_drawdecals")

function DrawingDecals()
	return r_drawdecals and r_drawdecals:GetBool()
end

function MDLToUI(s)
	if not s then
		return s
	end

	if #s == 0 then
		return s
	end

	s = string.gsub(s, "^models/player/", "")
	s = string.gsub(s, "^models/", "")

	s = string.gsub(s, "_([a-z])", function(a)
		return " " .. string.upper(a)
	end)

	s = string.gsub(s, "_", " ")

	s = string.gsub(s, "%.mdl", "")

	s = string.gsub(s, "/([a-z])", function(a)
		return "/" .. string.upper(a)
	end)

	local a, b = string.match(s, "^(.+)/(.-)$")

	if b then
		s = string.format("%s ( %s )", b, a)
	end

	s = string.gsub(s, "/", ", ")

	return s
end
