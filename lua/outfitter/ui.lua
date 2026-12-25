module("outfitter", package.seeall)

local GENERIC = "ui/buttonclick.wav"

local NO_UI = OUTFITTER_NO_UI

function UIOpenGUI(requested_model)
	if not NO_UI then
		return GUIOpen(nil, requested_model)
	end
end

function UIStateChanged()
	hook.Run("OutfitterUIState")
end

local history = ReadOutfitData(Tag) or {}

function UIGetHistory()
	return history
end

function UIAddHistory(workshop_id, title, model)
	if not title or not model or not workshop_id then
		return
	end

	local hist = UIGetHistory()

	for k, v in next, hist do
		if tostring(v[1]) == tostring(workshop_id) and v[2] == model then
			table.remove(hist, k)
			break
		end
	end

	local t = { workshop_id, model, title }
	table.insert(hist, t)
	SaveOutfitData(Tag, hist)
	UIStateChanged()

	return t
end

function UIDelHistory(n)
	local hist = UIGetHistory()
	local result

	if n < 0 then
		table.Empty(hist)
	else
		result = table.remove(hist, n)
	end
	SaveOutfitData(Tag, hist)
	UIStateChanged()

	return result
end

function UIClearHistory()
	UIDelHistory(-1)
end

local function download_error(source, err)
	local key = IsHTTPURL(source) and "outfitter_dlfailurl" or "outfitter_dlfailws"

	return L(key, source, ExplainErrorCode(err, source) or L("outfitter_err_unknown"))
end

local selection_version = 0
local model_list
local hands_list
local chosen_download_info
local tried_mounting
local mount_path
local chosen_mdl
local model_details
local chosen_dependency_manifest

function UIGetMDLList()
	return model_list
end

function UIGetMDLListExtra()
	return model_details
end

function UITriedMounting()
	return tried_mounting
end

function UIGetChosenMDL()
	return chosen_mdl
end

function UIGetWSID()
	return tonumber(chosen_download_info)
end

function UIGetDownloadInfo()
	return not tonumber(chosen_download_info) and chosen_download_info
end

function UIGetDownloadInfoX()
	return chosen_download_info
end

function UIGetDependencyManifest()
	return chosen_dependency_manifest
end

local function find_model_index(mdls, model)
	for k, v in ipairs(mdls) do
		if v.Name == model then
			return k
		end
	end
end

-- Point the selection state at an outfit that is already worn (autowear, api.apply,
-- state lost to a Lua refresh) so frontends can show it. Applies and mounts nothing.
function UIAdoptOutfit(workshop_id, model, path, mdls, details, dependency_manifest)
	local list = {}

	for k, v in ipairs(istable(mdls) and mdls or {}) do
		list[k] = v
	end

	local n = find_model_index(list, model)

	if not n then
		n = #list + 1
		list[n] = { Name = model }
	end

	chosen_download_info = workshop_id
	model_list = list
	model_details = istable(details) and details or nil
	hands_list = model_details and model_details.hands
	mount_path = path
	tried_mounting = nil
	chosen_mdl = n
	chosen_dependency_manifest = NormalizeDependencyManifest(dependency_manifest)

	UIStateChanged()
end

-- extra.discards failed a check; extra.potential passed checks but is not a player model.
-- Returns at most max entries sorted by path, and the total count.
function UIGetRejectedModels(max)
	local extra = model_details

	if not extra then
		return {}, 0
	end

	local listed = {}

	for _, v in ipairs(model_list or {}) do
		listed[v.Name] = true
	end

	local t = {}

	for _, src in ipairs({ extra.discards or {}, extra.potential or {} }) do
		for _, entry in pairs(src) do
			if entry.Name and not listed[entry.Name] then
				t[#t + 1] = entry
			end
		end
	end
	table.sort(t, function(a, b)
		return a.Name < b.Name
	end)

	local total = #t

	for i = total, (max or 30) + 1, -1 do
		t[i] = nil
	end

	return t, total
end

local category_reasons = {
	arms = "outfitter_reject_arms",
	viewmodel = "outfitter_reject_viewmodel",
	worldmodel = "outfitter_reject_worldmodel",
	animation = "outfitter_reject_animation",
	prop = "outfitter_reject_prop",
}

local player_reasons = {
	nobones = "outfitter_err_nobones",
	noattachments = "outfitter_err_noattachments",
	attachments = "outfitter_reject_attachments",
	physics = "outfitter_reject_physics",
	["bad model version"] = "outfitter_reject_version",
	valid = "outfitter_reject_valid",
	arms = "outfitter_reject_arms",
	badinclude = "outfitter_reject_badinclude",
	hdr = "outfitter_reject_header",
}

-- Human readable reasons why a rejected model entry is not offered as a player model
function UIGetRejectReasons(entry)
	local t = {}

	local function add(s)
		if s and not table.HasValue(t, s) then
			t[#t + 1] = s
		end
	end

	if entry.category and category_reasons[entry.category] then
		add(L(category_reasons[entry.category]))
	end

	local perr = entry.error_player

	if perr then
		add(player_reasons[perr] and L(player_reasons[perr]) or L("outfitter_reject_other", perr))
	end

	local verr = entry.error_vvd

	if verr then
		local translated = TranslateError(verr)
		add(translated ~= verr and translated or L("outfitter_reject_other", verr))
	end

	if entry.discard == "phy" then
		add(L("outfitter_reject_phy"))
	elseif entry.discard == "MDLIsPlayermodel" then
		add(L("outfitter_reject_unreadable"))
	end

	if #t == 0 then
		add(L("outfitter_reject_notplayer"))
	end

	return t
end

-- Opens a listed model for inspection: from the game filesystem when mounted, otherwise
-- straight out of the chosen addon's gma. Returns mdl, size, set of files in the gma.
local function open_listed_mdl(path, gma_path)
	if file.Exists(path, "GAME") then
		local model = mdlinspect.Open(path)

		if model then
			return model, file.Size(path, "GAME")
		end
	end

	gma_path = gma_path or mount_path

	if not gma_path then
		return nil, "not downloaded"
	end

	local f = file.Open(gma_path, "rb", "MOD") or file.Open(gma_path, "rb", "GAME")

	if not f then
		return nil, "addon file not readable"
	end

	local archive, err = gmaparse.Parser(f)
	local ok = archive and archive:ParseHeader()

	if not ok then
		f:Close()

		return nil, tostring(err or (archive and archive:GetError()) or "gma")
	end

	local files, offset, size = {}, nil, nil

	while true do
		local entry, failure = archive:EnumFiles()

		if failure then
			f:Close()

			return nil, failure
		end

		if not entry then
			break
		end

		files[string.lower(entry.Name)] = true

		if entry.Name == path then
			offset, size = entry.Offset, entry.Size
		end
	end

	if not offset or not archive:SeekToFileOffset(offset) then
		f:Close()

		return nil, "model not in addon"
	end

	local model, model_error = mdlinspect.Open(f)

	if not model then
		f:Close()

		return nil, tostring(model_error)
	end

	return model, size, files
end

-- gma_path defaults to the chosen addon
function UIGetModelInfo(path, gma_path)
	if not isstring(path) then
		return nil, "no model"
	end

	local model, size, gmafiles = open_listed_mdl(path, gma_path)

	if not model then
		return nil, size
	end

	local info = { path = path, size = size }
	local ok, err = pcall(function()
		assert(model:ParseHeader(), "header")
		info.name = model.name
		info.version = model.version
		info.bones = model.bone_count
		info.skins = model.skinrfamily_count
		info.bodygroups = model.bodypart_count
		info.attachments = model.attachment_count
		info.sequences = model.localseq_count
		info.flexes = model.flexdesc_count
		info.includes = model.includemodel_count

		info.texturedirs = {}

		for i, dir in ipairs(model:TextureDirs()) do
			info.texturedirs[i] = string.gsub(dir, "\\", "/")
		end

		info.textures = {}
		info.missing = {}

		for _, t in ipairs(model:Textures()) do
			local name = t[1]
			local found

			for _, dir in ipairs(info.texturedirs) do
				local vmt = string.lower(string.gsub(string.gsub("materials/" .. dir .. name .. ".vmt", "\\", "/"), "//+", "/"))

				if (gmafiles and gmafiles[vmt]) or file.Exists(vmt, "GAME") then
					found = true
					break
				end
			end

			info.textures[#info.textures + 1] = name

			if not found then
				info.missing[name] = true
			end
		end
	end)
	model:Close()

	if not ok then
		return nil, tostring(err)
	end

	return info
end

function coUIAdoptCurrentOutfit()
	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	local model, source = client:OutfitInfo()

	if not model or not source then
		return
	end

	if tostring(chosen_download_info) == tostring(source) and model_list then
		local index = find_model_index(model_list, model)

		if index then
			local manifest = client:OutfitDependencyManifest()

			if chosen_mdl ~= index or DependencyManifestID(chosen_dependency_manifest) ~= DependencyManifestID(manifest) then
				chosen_dependency_manifest = manifest
				chosen_mdl = index
				UIStateChanged()
			end

			return true
		end
	end

	if not tonumber(source) and not GetDownloadedHTTPGMA(source) then
		return
	end

	local version = selection_version
	local outfit = FetchOutfit(source)

	if not outfit or not IsValid(client) or version ~= selection_version then
		return
	end

	local current, current_source = client:OutfitInfo()

	if current ~= model or current_source ~= source then
		return
	end
	UIAdoptOutfit(source, model, outfit.path, outfit.models, outfit.extra, client:OutfitDependencyManifest())

	return true
end

function UISetDependencyManifest(dependency_manifest)
	chosen_dependency_manifest = NormalizeDependencyManifest(dependency_manifest)
end

function UIApplyDependencyManifest(dependency_manifest)
	UISetDependencyManifest(dependency_manifest)

	local client = LocalPlayer()
	local model, download_info, skin, bodygroups = client:OutfitInfo()

	if model and tostring(download_info) == tostring(chosen_download_info) then
		OnChangeOutfit(client, model, download_info, skin, bodygroups, chosen_dependency_manifest)
	end
end

function coUIReviewDependencies(workshop_id, dependency_manifest)
	local graph, err = coResolveWSDependencies(workshop_id)

	if not graph then
		return nil, err
	end

	if graph.count == 0 then
		return MakeDependencyManifest()
	end

	if not GUIReviewDependencies then
		return nil, "no dependency review gui"
	end

	local cb, wait = co.newcb()
	GUIReviewDependencies(graph, dependency_manifest, cb)

	return wait()
end

function UICancelAll()
	selection_version = selection_version + 1
	hands_list = nil
	UIMsg(L("outfitter_unsetting"))

	model_list = nil
	model_details = nil
	chosen_download_info = nil
	mount_path = nil
	tried_mounting = nil
	chosen_mdl = nil
	chosen_dependency_manifest = nil

	UIClearBodyGroupData()
	UIClearSkin()
	RemoveOutfit()
	EnforceHands()
	UIStateChanged()
end

function UIClearBodyGroupData()
	LocalPlayer():SetBodyGroupData(0)
end

function UIClearSkin()
	LocalPlayer().outfitter_skin = 0
	RequestSkin(0)
end

function UIBroadcastMyOutfit()
	local model, workshop_id = BroadcastMyOutfit()

	if model then
		SOUND("ui/item_robot_arm_pickup.wav")
	else
		SOUND("ui/item_robot_arm_drop.wav")
	end

	if model and tonumber(workshop_id) then
		co(function()
			local info = co_steamworks_FileInfo(workshop_id)

			if istable(info) and info.title then
				UIAddHistory(workshop_id, info.title, model)
			end
		end)
	end

	return model, workshop_id
end

local relay_opengui

function UIChangeModelToID(n, open_gui)
	if co.make(n, open_gui) then
		return
	end

	dbg("UIChangeModelToID", n)

	if not chosen_download_info then
		if open_gui then
			UIOpenGUI()
		end

		return UIError(L("outfitter_typeonly"))
	end

	if not model_list or #model_list == 0 then
		if open_gui then
			UIOpenGUI()
		end

		return UIError(L("outfitter_whatmodel"))
	end

	local model = model_list[n]

	if not model then
		if open_gui then
			UIOpenGUI()
		end

		return UIError(L("outfitter_invalidindex"))
	end

	assert(mount_path, "mount_path missing for " .. tostring(chosen_download_info))
	local version = selection_version
	tried_mounting = true
	local ok, err = coMountWS(mount_path)

	if selection_version ~= version then
		return
	end

	if not ok then
		if open_gui then
			UIOpenGUI()
		end

		return UIError(L("outfitter_mountwserror", err))
	end

	UIClearBodyGroupData()
	UIClearSkin()

	chosen_mdl = n
	relay_opengui = open_gui

	OnChangeOutfit(LocalPlayer(), model.Name, chosen_download_info, nil, nil, chosen_dependency_manifest)
	dbg("EnforceHands?", ShouldHands(), n, model_list[2] == nil, hands_list, hands_list and hands_list[1])

	if n == 1 and not model_list[2] and hands_list and next(hands_list) and ShouldHands() then
		local _, entry = next(hands_list)
		EnforceHands(entry.Name)
	else
		EnforceHands()
	end
end

local silent_apply_mdl

function UISetSilentApplyModel(model)
	silent_apply_mdl = model
end

hook.Add("OutfitApply", Tag, function(client, model)
	if client == LocalPlayer() and model then
		local open_gui = relay_opengui
		relay_opengui = false

		if NO_UI then
			return
		end

		if model ~= "" then
			co(coUIAdoptCurrentOutfit)
		elseif chosen_mdl then
			chosen_mdl = nil
			UIStateChanged()
		end

		notification.AddLegacy(L("outfitter_changed"), NOTIFY_UNDO, 2)
		SOUND(GENERIC)
		-- no "type !outfit send" nag when everyone already sees it (e.g. set by the server)
		local networked = api and api.get_player_networked_data(client)

		if model ~= "" and silent_apply_mdl ~= model and not (networked and networked.mdl == model) then
			UIMsg(L("outfitter_sendoutfit"))
		end

		silent_apply_mdl = nil

		if open_gui then
			UIOpenGUI()
		end
	end
end)

local function choose_source(source, open_gui, review)
	selection_version = selection_version + 1
	local version = selection_version
	local manifest

	if tostring(source) == tostring(chosen_download_info) then
		manifest = chosen_dependency_manifest
	end

	if not manifest then
		local current = api.get_current()

		if current and tostring(current.download_path) == tostring(source) then
			manifest = current.dependency_manifest
		end
	end

	local outfit, err = FetchOutfit(source)

	if selection_version ~= version then
		return
	end

	if not outfit then
		if open_gui then
			UIOpenGUI()
		end

		return UIError(download_error(source, err))
	end

	if review and outfit.models[1] and ShouldMountChildren() then
		local selected, failure = coUIReviewDependencies(source, manifest)

		if selection_version ~= version then
			return
		end

		if selected == false then
			UIOpenGUI()

			return
		end

		if failure then
			UIError(L("outfitter_depreviewfailed", failure))
		end

		manifest = selected
	end

	chosen_download_info = source
	chosen_dependency_manifest = manifest
	mount_path = outfit.path
	model_list = outfit.models
	model_details = outfit.extra
	hands_list = outfit.extra.hands
	chosen_mdl = nil
	tried_mounting = false
	UIStateChanged()

	if not model_list[1] then
		UIError(L("outfitter_validplywarn", source))
	elseif not model_list[2] then
		UIMsg(L("outfitter_gotmodel", MDLToUI(model_list[1].Name)))

		return UIChangeModelToID(1, open_gui)
	else
		UIMsg(L("outfitter_models"))

		for index, model in ipairs(model_list) do
			UIMsg(string.format(" %d. %s", index, MDLToUI(model.Name)))
		end
		UIMsg(L("outfitter_choosemodelmnumber"))
	end

	if open_gui then
		GUIOpen()
	end
end

function UIChoseWorkshop(id, open_gui, review)
	if co.make(id, open_gui, review) then
		return
	end

	return choose_source(id, open_gui, review)
end

function UIChoseHTTPGMA(url, open_gui)
	if co.make(url, open_gui) then
		return
	end

	return choose_source(url, open_gui, false)
end

function SetAutowear()
	local client = LocalPlayer()

	local current = api.get_current()

	if current then
		local t = {
			mdl = current.mdl,
			wsid = current.download_path,
			skin = current.skin,
			bodygroup = current.bodygroups,
			setbodygroupdata = client:GetBodyGroupData(),
			hands = client.outfitter_hands,
			dependency_manifest = current.dependency_manifest,
		}

		SaveOutfitData(Tag .. "_autowear", t)
		UIMsg(L("outfitter_autowearon"))
	else
		ClearAutowear()
	end
end

function ClearAutowear()
	util.RemovePData("0", Tag .. "_autowear")
	UIMsg(L("outfitter_autowearoff"))
end

function GetAutowear()
	local saved = ReadOutfitData(Tag .. "_autowear")

	if saved and SanityCheckNData(saved.mdl, saved.wsid, saved.dependency_manifest) ~= false then
		return saved
	end
end

function coDoAutowear()
	local saved = GetAutowear()

	if not saved then
		return
	end

	local source, model = saved.wsid, saved.mdl

	if IsHTTPURL(source) and not CheckOwnHTTPURL(source) then
		return
	end

	selection_version = selection_version + 1
	local version = selection_version
	local outfit, err = FetchOutfit(source)

	if version ~= selection_version then
		return
	end

	if not outfit then
		return UIError(download_error(source, err))
	end

	if not find_model_index(outfit.models, model) then
		return UIError(L("outfitter_validplywarn", source))
	end

	local ok, reason = coMountWS(outfit.path)

	if version ~= selection_version then
		return
	end

	if not ok then
		return UIError(L("outfitter_mountwserror", reason))
	end

	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	local manifest = NormalizeDependencyManifest(saved.dependency_manifest)
	UISetSilentApplyModel(model)
	OnChangeOutfit(client, model, source, saved.skin, saved.bodygroup, manifest)
	UIAdoptOutfit(source, model, outfit.path, outfit.models, outfit.extra, manifest)

	local _, hands = next(outfit.extra.hands)
	local preferred = istable(saved.hands) and saved.hands.mdl

	if preferred and outfit.extra.hands[preferred] then
		hands = outfit.extra.hands[preferred]
	end
	EnforceHands(ShouldHands() and hands and hands.Name or nil)
	client:SetBodyGroupData(tonumber(saved.setbodygroupdata) or 0)
	RequestSkin(saved.skin or 0)
	BroadcastMyOutfit()

	return true
end
