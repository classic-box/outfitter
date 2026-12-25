local Player = FindMetaTable("Player")

local function reset_model(client)
	client:EnforceModel(false)
	client.outfitter_mdl = nil
	client.outfitter_download_path = nil
	hook.Run("OutfitApply", client, "", "")
end

local function apply_model(client, model, source)
	if not outfitter.IsEnabled() then
		return false, "disabled"
	end

	if hook.Run("PreOutfitApply", client, model, source) == false then
		return false, "hook"
	end

	if outfitter.DidCrash("setmdl", model) then
		return false, "crash"
	end

	outfitter.CRITICAL("setmdl", model)
	local success, ok, err = pcall(client.EnforceModel, client, model)
	outfitter.CRITICAL(false)

	if not success then
		return false, ok
	end

	if not ok then
		return false, err
	end

	outfitter.UIOnEnforce(client)
	hook.Run("OutfitApply", client, model, source)

	return true
end

function outfitter.DisableEverything()
	outfitter.dbg("DisableEverything")

	for _, client in player.Iterator() do
		if client.outfitter_nvar then
			client.outfitter_nvar = nil

			client:SetWantOutfit(false)
		end
	end
end

function outfitter.RefreshPlayers()
	for _, client in player.Iterator() do
		outfitter.OnPlayerVisible(client)
	end
end

function outfitter.RefreshDependencies()
	local players = {}

	for _, client in player.Iterator() do
		local dependency_manifest = client:OutfitDependencyManifest()

		if dependency_manifest and #dependency_manifest.dependencies > 0 then
			players[#players + 1] = client
		end
	end

	return outfitter.co(function()
		for _, client in next, players do
			if client:IsValid() then
				if client == LocalPlayer() then
					local model, download_info, skin, bodygroups = client:OutfitInfo()

					if model then
						outfitter.OnChangeOutfit(client, model, download_info, skin, bodygroups, client:OutfitDependencyManifest())
					end
				else
					client.outfitter_nvar = nil
					outfitter.OnPlayerVisible(client)
				end
			end

			outfitter.co.sleep(0.25)
		end
	end)
end

function outfitter.EnableEverything()
	outfitter.dbg("EnableEverything")
	outfitter.RefreshPlayers()
end

function Player:SetWantOutfit(model, source, skin, bodygroups, manifest)
	self:OutfitSetInfo(model or false, source, skin, bodygroups, manifest)
	local thread = self.outfitter_co_thread

	if thread and coroutine.status(thread) ~= "dead" then
		return
	end

	self.outfitter_co_thread = outfitter.co(outfitter.ChangeOutfitThread, self)
end

function outfitter.OnChangeOutfit(client, ...)
	client:SetWantOutfit(...)
end

local function prepare_assets(client, model, source, manifest)
	if not outfitter.HasMDL(model) then
		return outfitter.AcquireAssets(source, client, model, manifest)
	end

	if not tonumber(source) then
		return true
	end

	local info = outfitter.co_steamworks_FileInfo(source)

	if istable(info) and outfitter.IsAddonNSFWBlocked(info, source) then
		return false, "blocked title"
	end

	if outfitter.ShouldMountChildren() then
		local ok, err, detail = outfitter.coMountWSChildren(source, manifest)

		if not ok then
			outfitter.coUIDependencyFailureMsg(client, source, err, detail)
		end
	end

	return true
end

function outfitter.ChangeOutfitThreadWorker(client, hash)
	local model, source, _, _, manifest = client:OutfitInfo()

	if not model then
		reset_model(client)

		return true
	end

	local ok, err = prepare_assets(client, model, source, manifest)

	if not IsValid(client) or not client:OutfitCheckHash(hash) then
		return false, "outdated"
	end

	if not ok or not outfitter.HasMDL(model) then
		reset_model(client)

		return false, err or "mdl"
	end

	if hook.Run("CanOutfit", client, client:OutfitInfo()) == false then
		return false, "canoutfit"
	end

	if not client:OutfitCheckHash(hash) then
		return false, "outdated"
	end

	return apply_model(client, model, source)
end

-- A newer request can arrive while a download yields. Only publish the latest result.
function outfitter.ChangeOutfitThread(client)
	client.outfitter_changing = true
	outfitter.co.waittick()

	while IsValid(client) do
		local hash = client:OutfitHash()
		local model, source = client:OutfitInfo()
		client.outfitter_last_error = nil

		if source then
			outfitter._load_info_history[source] = { state = "loading", time = SysTime() }
		end

		local success, ok, reason = pcall(outfitter.ChangeOutfitThreadWorker, client, hash)

		if not success then
			outfitter.dbge(ok)
			ok, reason = false, "invalid"
			outfitter.CRITICAL(false)
		end

		if not IsValid(client) then
			return
		end

		if client:OutfitCheckHash(hash) then
			client.outfitter_changing = false
			client.outfitter_co_thread = nil

			if source then
				outfitter._load_info_history[source] = { state = ok and "ready" or "error", error = reason, mdl = model, time = SysTime() }
			end

			if not ok then
				client.outfitter_last_error = { error = reason, download_path = source, mdl = model, time = SysTime() }

				if reason == "oversize" then
					outfitter.coUIOversizeMsg(client, source)
				elseif reason == "blocked title" then
					outfitter.coUIBlockedMsg(client, source)
				end
			end

			return
		end

		outfitter.co.waittick()
	end
end

function outfitter.AcquireAssets(download_info, client, model, dependency_manifest)
	if download_info and tonumber(download_info) then
		return outfitter.NeedWS(download_info, client, model, dependency_manifest)
	end

	if outfitter.IsHTTPURL(download_info) then
		local ok, err = outfitter.AllowedHTTPURLFor(download_info, client)

		if not ok then
			return nil, err
		end

		return outfitter.NeedHTTPGMA(download_info, client, model)
	end

	return nil, "invalid download_info"
end

function outfitter.RemoveOutfit()
	outfitter.NetworkOutfit()
	outfitter.OnChangeOutfit(LocalPlayer())
end

function outfitter.BroadcastMyOutfit()
	local model, download_info, _, _, dependency_manifest = LocalPlayer():OutfitInfo()

	if not outfitter.ShouldMountChildren() then
		dependency_manifest = nil
	end
	outfitter.dbg("BroadcastMyOutfit", model, download_info)

	outfitter.NetworkOutfit(model, download_info, dependency_manifest)

	return model, download_info
end

-- Distance, friendship and performance filters can change without another network update.
timer.Create("outfitter_visibility", 0.5, 0, function()
	if not IsValid(LocalPlayer()) or not outfitter.IsEnabled() then
		return
	end

	for _, client in player.Iterator() do
		if not client:IsDormant() then
			outfitter.OnPlayerVisible(client)
		end
	end
end)
