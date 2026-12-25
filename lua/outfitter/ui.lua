local CLICK_SOUND = "ui/buttonclick.wav"
local NO_UI = OUTFITTER_NO_UI

function outfitter.UIOpenGUI(requested_model)
	if not NO_UI then
		return outfitter.GUIOpen(nil, requested_model)
	end
end

function outfitter.UIStateChanged()
	hook.Run("OutfitterUIState")
end

local history = outfitter.ReadOutfitData("outfitter") or {}

function outfitter.UIGetHistory()
	return history
end

function outfitter.UIAddHistory(workshop_id, title, model)
	if not title or not model or not workshop_id then
		return
	end

	local entries = outfitter.UIGetHistory()

	for index, entry in next, entries do
		if tostring(entry[1]) == tostring(workshop_id) and entry[2] == model then
			table.remove(entries, index)
			break
		end
	end

	local new_entry = { workshop_id, model, title }
	table.insert(entries, new_entry)
	outfitter.SaveOutfitData("outfitter", entries)
	outfitter.UIStateChanged()

	return new_entry
end

function outfitter.UIDelHistory(index)
	local entries = outfitter.UIGetHistory()
	local result

	if index < 0 then
		table.Empty(entries)
	else
		result = table.remove(entries, index)
	end

	outfitter.SaveOutfitData("outfitter", entries)
	outfitter.UIStateChanged()

	return result
end

function outfitter.UIClearHistory()
	outfitter.UIDelHistory(-1)
end

local function download_error(source, err)
	local key = outfitter.IsHTTPURL(source) and "outfitter_dlfailurl" or "outfitter_dlfailws"

	return outfitter.L(key, source, outfitter.ExplainErrorCode(err, source))
end

local selection_version = 0
local model_list
local hands_list
local selected_source
local tried_mounting
local mount_path
local selected_index
local model_details
local selected_manifest

function outfitter.UIGetMDLList()
	return model_list
end

function outfitter.UIGetMDLListExtra()
	return model_details
end

function outfitter.UITriedMounting()
	return tried_mounting
end

function outfitter.UIGetChosenMDL()
	return selected_index
end

function outfitter.UIGetWSID()
	return tonumber(selected_source)
end

function outfitter.UIGetDownloadInfo()
	return not tonumber(selected_source) and selected_source
end

function outfitter.UIGetDownloadInfoX()
	return selected_source
end

function outfitter.UIGetDependencyManifest()
	return selected_manifest
end

local function find_model_index(models, model)
	for index, entry in ipairs(models) do
		if entry.Name == model then
			return index
		end
	end
end

-- Restore the UI selection without remounting or reapplying the current outfit.
function outfitter.UIAdoptOutfit(workshop_id, model, path, models, details, dependency_manifest)
	local list = {}

	for index, entry in ipairs(istable(models) and models or {}) do
		list[index] = entry
	end

	local index = find_model_index(list, model)

	if not index then
		index = #list + 1
		list[index] = { Name = model }
	end

	selected_source = workshop_id
	model_list = list
	model_details = istable(details) and details or nil
	hands_list = model_details and model_details.hands
	mount_path = path
	tried_mounting = nil
	selected_index = index
	selected_manifest = outfitter.NormalizeDependencyManifest(dependency_manifest)

	outfitter.UIStateChanged()
end

-- Include both invalid files and valid models that cannot be worn.
function outfitter.UIGetRejectedModels(limit)
	local extra = model_details

	if not extra then
		return {}, 0
	end

	local listed = {}

	for _, entry in ipairs(model_list or {}) do
		listed[entry.Name] = true
	end

	local rejected = {}

	for _, candidates in ipairs({ extra.discards or {}, extra.potential or {} }) do
		for _, entry in pairs(candidates) do
			if entry.Name and not listed[entry.Name] then
				rejected[#rejected + 1] = entry
			end
		end
	end

	table.sort(rejected, function(a, b)
		return a.Name < b.Name
	end)

	local total = #rejected

	for i = total, (limit or 30) + 1, -1 do
		rejected[i] = nil
	end

	return rejected, total
end

local category_reasons = {
	arms = "outfitter_reject_arms",
	viewmodel = "outfitter_reject_viewmodel",
	worldmodel = "outfitter_reject_worldmodel",
	animation = "outfitter_reject_animation",
	prop = "outfitter_reject_prop",
}

function outfitter.UIGetRejectReasons(entry)
	local reasons = {}

	local function add(reason)
		if reason and not table.HasValue(reasons, reason) then
			reasons[#reasons + 1] = reason
		end
	end

	if entry.category and category_reasons[entry.category] then
		add(outfitter.L(category_reasons[entry.category]))
	end

	local function add_reason(err)
		if not err then
			return
		end

		local reason = outfitter.TranslateError(err)
		add(reason ~= err and reason or outfitter.L("outfitter_reject_other", err))
	end

	add_reason(entry.error_player)
	add_reason(entry.error_vvd)

	if entry.discard == "phy" then
		add(outfitter.L("outfitter_reject_phy"))
	elseif entry.discard == "MDLIsPlayermodel" then
		add(outfitter.L("outfitter_reject_unreadable"))
	end

	if #reasons == 0 then
		add(outfitter.L("outfitter_reject_notplayer"))
	end

	return reasons
end

-- Inspect unmounted models directly in the archive.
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

	local handle = file.Open(gma_path, "rb", "MOD") or file.Open(gma_path, "rb", "GAME")

	if not handle then
		return nil, "addon file not readable"
	end

	local archive, err = gmaparse.Parser(handle)
	local ok = archive and archive:ParseHeader()

	if not ok then
		handle:Close()

		return nil, err or "gma-parse"
	end

	local files, offset, size = {}, nil, nil

	while true do
		local entry, failure = archive:EnumFiles()

		if failure then
			handle:Close()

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
		handle:Close()

		return nil, "model not in addon"
	end

	local model, model_error = mdlinspect.Open(handle)

	if not model then
		handle:Close()

		return nil, tostring(model_error)
	end

	return model, size, files
end

function outfitter.UIGetModelInfo(path, gma_path)
	if not isstring(path) then
		return nil, "no model"
	end

	local model, size, archive_files = open_listed_mdl(path, gma_path)

	if not model then
		return nil, size
	end

	local info = { path = path, size = size }
	local ok = pcall(function()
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

		for _, texture in ipairs(model:Textures()) do
			local name = texture[1]
			local found

			for _, dir in ipairs(info.texturedirs) do
				local material_path = string.lower(string.gsub(string.gsub("materials/" .. dir .. name .. ".vmt", "\\", "/"), "//+", "/"))

				if (archive_files and archive_files[material_path]) or file.Exists(material_path, "GAME") then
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
		return nil, "hdr"
	end

	return info
end

function outfitter.coUIAdoptCurrentOutfit()
	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	local model, source = client:OutfitInfo()

	if not model or not source then
		return
	end

	if tostring(selected_source) == tostring(source) and model_list then
		local index = find_model_index(model_list, model)

		if index then
			local manifest = client:OutfitDependencyManifest()

			if selected_index ~= index or outfitter.DependencyManifestID(selected_manifest) ~= outfitter.DependencyManifestID(manifest) then
				selected_manifest = manifest
				selected_index = index
				outfitter.UIStateChanged()
			end

			return true
		end
	end

	if not tonumber(source) and not outfitter.GetDownloadedHTTPGMA(source) then
		return
	end

	local version = selection_version
	local outfit = outfitter.FetchOutfit(source)

	if not outfit or not IsValid(client) or version ~= selection_version then
		return
	end

	local current, current_source = client:OutfitInfo()

	if current ~= model or current_source ~= source then
		return
	end

	outfitter.UIAdoptOutfit(source, model, outfit.path, outfit.models, outfit.extra, client:OutfitDependencyManifest())

	return true
end

function outfitter.UISetDependencyManifest(dependency_manifest)
	selected_manifest = outfitter.NormalizeDependencyManifest(dependency_manifest)
end

function outfitter.UIApplyDependencyManifest(dependency_manifest)
	outfitter.UISetDependencyManifest(dependency_manifest)

	local client = LocalPlayer()
	local model, download_info, skin, bodygroups = client:OutfitInfo()

	if model and tostring(download_info) == tostring(selected_source) then
		outfitter.OnChangeOutfit(client, model, download_info, skin, bodygroups, selected_manifest)
	end
end

function outfitter.coUIReviewDependencies(workshop_id, dependency_manifest)
	local graph, err = outfitter.coResolveWSDependencies(workshop_id)

	if not graph then
		return nil, err
	end

	if graph.count == 0 then
		return outfitter.MakeDependencyManifest()
	end

	if not outfitter.GUIReviewDependencies then
		return nil, outfitter.L("outfitter_err_dep_gui")
	end

	local on_review, wait = outfitter.co.newcb()
	outfitter.GUIReviewDependencies(graph, dependency_manifest, on_review)

	return wait()
end

function outfitter.UICancelAll()
	selection_version = selection_version + 1
	hands_list = nil
	outfitter.UIMsg(outfitter.L("outfitter_unsetting"))

	model_list = nil
	model_details = nil
	selected_source = nil
	mount_path = nil
	tried_mounting = nil
	selected_index = nil
	selected_manifest = nil

	outfitter.UIClearBodyGroupData()
	outfitter.UIClearSkin()
	outfitter.RemoveOutfit()
	outfitter.EnforceHands()
	outfitter.UIStateChanged()
end

function outfitter.UIClearBodyGroupData()
	LocalPlayer():SetBodyGroupData(0)
end

function outfitter.UIClearSkin()
	LocalPlayer().outfitter_skin = 0
	outfitter.RequestSkin(0)
end

function outfitter.UIBroadcastMyOutfit()
	local model, workshop_id = outfitter.BroadcastMyOutfit()

	if model then
		outfitter.SOUND("ui/item_robot_arm_pickup.wav")
	else
		outfitter.SOUND("ui/item_robot_arm_drop.wav")
	end

	if model and tonumber(workshop_id) then
		outfitter.co(function()
			local info = outfitter.co_steamworks_FileInfo(workshop_id)

			if istable(info) and info.title then
				outfitter.UIAddHistory(workshop_id, info.title, model)
			end
		end)
	end

	return model, workshop_id
end

local open_after_apply

function outfitter.UIChangeModelToID(index, open_gui)
	if outfitter.co.make(outfitter.UIChangeModelToID, index, open_gui) then
		return
	end

	outfitter.dbg("UIChangeModelToID", index)

	if not selected_source then
		if open_gui then
			outfitter.UIOpenGUI()
		end

		return outfitter.UIError(outfitter.L("outfitter_typeonly"))
	end

	if not model_list or #model_list == 0 then
		if open_gui then
			outfitter.UIOpenGUI()
		end

		return outfitter.UIError(outfitter.L("outfitter_whatmodel"))
	end

	local model = model_list[index]

	if not model then
		if open_gui then
			outfitter.UIOpenGUI()
		end

		return outfitter.UIError(outfitter.L("outfitter_invalidindex"))
	end

	assert(mount_path, "mount_path missing for " .. tostring(selected_source))
	local version = selection_version
	tried_mounting = true
	local ok, err = outfitter.coMountWS(mount_path)

	if selection_version ~= version then
		return
	end

	if not ok then
		if open_gui then
			outfitter.UIOpenGUI()
		end

		return outfitter.UIError(outfitter.L("outfitter_mountwserror", outfitter.ExplainErrorCode(err)))
	end

	outfitter.UIClearBodyGroupData()
	outfitter.UIClearSkin()

	selected_index = index
	open_after_apply = open_gui

	outfitter.OnChangeOutfit(LocalPlayer(), model.Name, selected_source, nil, nil, selected_manifest)
	outfitter.dbg("EnforceHands?", outfitter.ShouldHands(), index, model_list[2] == nil, hands_list, hands_list and hands_list[1])

	if index == 1 and not model_list[2] and hands_list and next(hands_list) and outfitter.ShouldHands() then
		local _, entry = next(hands_list)
		outfitter.EnforceHands(entry.Name)
	else
		outfitter.EnforceHands()
	end
end

local silent_model

function outfitter.UISetSilentApplyModel(model)
	silent_model = model
end

hook.Add("OutfitApply", "outfitter", function(client, model)
	if client == LocalPlayer() and model then
		local open_gui = open_after_apply
		open_after_apply = false

		if NO_UI then
			return
		end

		if model ~= "" then
			outfitter.co(outfitter.coUIAdoptCurrentOutfit)
		elseif selected_index then
			selected_index = nil
			outfitter.UIStateChanged()
		end

		notification.AddLegacy(outfitter.L("outfitter_changed"), NOTIFY_UNDO, 2)
		outfitter.SOUND(CLICK_SOUND)

		-- Server-assigned outfits are already visible to other players.
		local networked = outfitter.api and outfitter.api.get_player_networked_data(client)

		if model ~= "" and silent_model ~= model and not (networked and networked.mdl == model) then
			outfitter.UIMsg(outfitter.L("outfitter_sendoutfit"))
		end

		silent_model = nil

		if open_gui then
			outfitter.UIOpenGUI()
		end
	end
end)

local function choose_source(source, open_gui, review)
	selection_version = selection_version + 1
	local version = selection_version
	local manifest

	if tostring(source) == tostring(selected_source) then
		manifest = selected_manifest
	end

	if not manifest then
		local current = outfitter.api.get_current()

		if current and tostring(current.download_path) == tostring(source) then
			manifest = current.dependency_manifest
		end
	end

	local outfit, err = outfitter.FetchOutfit(source)

	if selection_version ~= version then
		return
	end

	if not outfit then
		if open_gui then
			outfitter.UIOpenGUI()
		end

		return outfitter.UIError(download_error(source, err))
	end

	if review and outfit.models[1] and outfitter.ShouldMountChildren() then
		local selected, failure = outfitter.coUIReviewDependencies(source, manifest)

		if selection_version ~= version then
			return
		end

		if selected == false then
			outfitter.UIOpenGUI()

			return
		end

		if failure then
			outfitter.UIError(outfitter.L("outfitter_depreviewfailed", failure))
		end

		manifest = selected
	end

	selected_source = source
	selected_manifest = manifest
	mount_path = outfit.path
	model_list = outfit.models
	model_details = outfit.extra
	hands_list = outfit.extra.hands
	selected_index = nil
	tried_mounting = false
	outfitter.UIStateChanged()

	if not model_list[1] then
		outfitter.UIError(outfitter.L("outfitter_validplywarn", source))
	elseif not model_list[2] then
		outfitter.UIMsg(outfitter.L("outfitter_gotmodel", outfitter.MDLToUI(model_list[1].Name)))

		return outfitter.UIChangeModelToID(1, open_gui)
	else
		outfitter.UIMsg(outfitter.L("outfitter_models"))

		for index, model in ipairs(model_list) do
			outfitter.UIMsg(string.format(" %d. %s", index, outfitter.MDLToUI(model.Name)))
		end

		outfitter.UIMsg(outfitter.L("outfitter_choosemodelmnumber"))
	end

	if open_gui then
		outfitter.GUIOpen()
	end
end

function outfitter.UIChoseWorkshop(id, open_gui, review)
	if outfitter.co.make(outfitter.UIChoseWorkshop, id, open_gui, review) then
		return
	end

	return choose_source(id, open_gui, review)
end

function outfitter.UIChoseHTTPGMA(url, open_gui)
	if outfitter.co.make(outfitter.UIChoseHTTPGMA, url, open_gui) then
		return
	end

	return choose_source(url, open_gui, false)
end

function outfitter.SetAutowear()
	local client = LocalPlayer()
	local current = outfitter.api.get_current()

	if current then
		local saved = {
			mdl = current.mdl,
			wsid = current.download_path,
			skin = current.skin,
			bodygroup = current.bodygroups,
			setbodygroupdata = client:GetBodyGroupData(),
			hands = client.outfitter_hands,
			dependency_manifest = current.dependency_manifest,
		}

		outfitter.SaveOutfitData("outfitter_autowear", saved)
		outfitter.UIMsg(outfitter.L("outfitter_autowearon"))
	else
		outfitter.ClearAutowear()
	end
end

function outfitter.ClearAutowear()
	util.RemovePData("0", "outfitter_autowear")
	outfitter.UIMsg(outfitter.L("outfitter_autowearoff"))
end

function outfitter.GetAutowear()
	local saved = outfitter.ReadOutfitData("outfitter_autowear")

	if saved and outfitter.SanityCheckNData(saved.mdl, saved.wsid, saved.dependency_manifest) ~= false then
		return saved
	end
end

function outfitter.coDoAutowear()
	local saved = outfitter.GetAutowear()

	if not saved then
		return
	end

	local source, model = saved.wsid, saved.mdl

	if outfitter.IsHTTPURL(source) and not outfitter.CheckOwnHTTPURL(source) then
		return
	end

	selection_version = selection_version + 1
	local version = selection_version
	local outfit, err = outfitter.FetchOutfit(source)

	if version ~= selection_version then
		return
	end

	if not outfit then
		return outfitter.UIError(download_error(source, err))
	end

	if not find_model_index(outfit.models, model) then
		return outfitter.UIError(outfitter.L("outfitter_validplywarn", source))
	end

	local ok, reason = outfitter.coMountWS(outfit.path)

	if version ~= selection_version then
		return
	end

	if not ok then
		return outfitter.UIError(outfitter.L("outfitter_mountwserror", outfitter.ExplainErrorCode(reason)))
	end

	local client = LocalPlayer()

	if not IsValid(client) then
		return
	end

	local manifest = outfitter.NormalizeDependencyManifest(saved.dependency_manifest)
	outfitter.UISetSilentApplyModel(model)
	outfitter.OnChangeOutfit(client, model, source, saved.skin, saved.bodygroup, manifest)
	outfitter.UIAdoptOutfit(source, model, outfit.path, outfit.models, outfit.extra, manifest)

	local _, hands = next(outfit.extra.hands)
	local preferred = istable(saved.hands) and saved.hands.mdl

	if preferred and outfit.extra.hands[preferred] then
		hands = outfit.extra.hands[preferred]
	end

	outfitter.EnforceHands(outfitter.ShouldHands() and hands and hands.Name or nil)
	client:SetBodyGroupData(tonumber(saved.setbodygroupdata) or 0)
	outfitter.RequestSkin(saved.skin or 0)
	outfitter.BroadcastMyOutfit()

	return true
end
