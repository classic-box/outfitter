---@class OutfitterData
---@field mdl string Model path (e.g. "models/player/kleiner.mdl")
---@field download_path string|false Workshop ID, HTTP URL, or false if no download source
---@field skin number|nil Skin index
---@field bodygroups table|nil Bodygroup overrides (e.g. {HeadAttachment = 0, Backpack = 2})
---@field dependency_manifest table|nil Dependency manifest {version = 1, dependencies = {"wsid1", "wsid2"}}

outfitter.api = outfitter.api or {}
local api = outfitter.api
local temporary_blocks = {}

---Returns the currently applied outfit, or nil if no outfit is set.
---@return OutfitterData|nil
function api.get_current()
	local client = LocalPlayer()

	if not client or not client:IsValid() then
		return nil
	end

	local model, download_path, skin, bodygroups, dependency_manifest = client:OutfitInfo()

	if not model then
		return nil
	end

	return {
		mdl = model,
		download_path = download_path,
		skin = skin,
		bodygroups = bodygroups,
		dependency_manifest = dependency_manifest,
	}
end

---Clears the current outfit and resets to the default player model.
function api.clear()
	outfitter.RemoveOutfit()
end

---Applies an outfit from a data table.
---Also broadcasts the outfit to the server if a valid download_path is present.
---@param data OutfitterData
---@return boolean ok Whether the application was started successfully
---@return string|nil err Error reason on failure
function api.apply(data)
	if not istable(data) or not isstring(data.mdl) or data.mdl == "" then
		return false, "no_model"
	end

	local client = LocalPlayer()

	if not client or not client:IsValid() then
		return false, "no_player"
	end

	local source = data.download_path or false
	local manifest, err = outfitter.NormalizeDependencyManifest(data.dependency_manifest)

	if err then
		return false, err
	end

	if source then
		local ok, reason = outfitter.NetworkOutfit(data.mdl, source, manifest)

		if not ok then
			return false, reason
		end
	end

	outfitter.OnChangeOutfit(client, data.mdl, source, data.skin, data.bodygroups, manifest)

	return true
end

do
	local blocklist = outfitter.ReadOutfitData("outfitter_model_blocklist") or {}

	function api.block(model)
		if not model then
			return
		end

		temporary_blocks[model] = nil
		blocklist[model] = true
		outfitter.SaveOutfitData("outfitter_model_blocklist", blocklist)

		for _, client in ipairs(player.GetAll()) do
			if client.outfitter_mdl == model then
				client:EnforceModel(false)
			end
		end
	end

	function api.unblock(model)
		if not model then
			return
		end

		temporary_blocks[model] = nil
		blocklist[model] = nil
		outfitter.SaveOutfitData("outfitter_model_blocklist", blocklist)

		for _, client in ipairs(player.GetAll()) do
			local data = api.get_player_networked_data(client)

			if data and data.mdl == model then
				client.outfitter_nvar = nil
				outfitter.OnPlayerVisible(client)
			end
		end
	end

	function api.is_blocked(model)
		if not model then
			return false
		end

		return blocklist[model] == true and not temporary_blocks[model]
	end

	function api.get_blocklist()
		return blocklist
	end
end

---Returns the decoded networked outfit data for any player, or nil.
---@param client Player
---@return OutfitterData|nil
function api.get_player_networked_data(client)
	if not IsValid(client) then
		return
	end

	local encoded = client:GetNetData("OF")

	if not encoded then
		return
	end

	local model, download_path, dependency_manifest = outfitter.DecodeOutfitterPayload(encoded)

	if not model then
		return
	end

	return {
		mdl = model,
		download_path = download_path,
		dependency_manifest = dependency_manifest,
	}
end

---Returns a human-readable description of why a player's outfit is not visible,
---along with the outfit data it relates to.
---@param client Player
---@return string|nil status
---@return OutfitterData|nil data
function api.describe_outfit_error(client)
	if not IsValid(client) then
		return nil
	end

	local last = client.outfitter_last_error
	local data = api.get_player_networked_data(client)

	if last then
		local reason = outfitter.ExplainErrorCode(last.error, last.download_path)

		return reason, { mdl = last.mdl, download_path = last.download_path }
	end

	if data then
		if api.is_blocked(data.mdl) then
			return outfitter.L("outfitter_err_blocklisted"), data
		end

		if client.enforce_model == data.mdl then
			return nil
		end

		return outfitter.L("outfitter_err_unknown"), data
	end

	return nil
end

---Retry a player's outfit. Workshop retries bypass title and size filters for this session.
---Manual HTTP retries still require a trusted site.
---@param client Player
---@return boolean ok
---@return string|nil err
function api.retry_outfit(client)
	if not IsValid(client) then
		return false, "no_player"
	end

	local data = api.get_player_networked_data(client)
	local model = data and data.mdl
	local download_path = data and data.download_path

	if not model then
		model, download_path = client:OutfitInfo()
	end

	if not model then
		return false, "no_outfit"
	end

	if api.is_blocked(model) then
		temporary_blocks[model] = true
	end

	if download_path and tonumber(download_path) then
		outfitter.TemporarilyAllowWS(download_path)
		outfitter.ResetWS(download_path)
	elseif outfitter.IsHTTPURL(download_path) then
		outfitter.AllowHTTPURLManually(download_path)
	end

	client.outfitter_last_error = nil

	if data then
		client.outfitter_nvar = nil
		outfitter.OnPlayerVisible(client)
	else
		outfitter.OnChangeOutfit(client, client:OutfitInfo())
	end

	return true
end

hook.Add("CanOutfit", "outfitter", function(_, model, _)
	if api.is_blocked(model) then
		return false
	end
end)

do
	local function add_retry_option(submenu, target)
		local last = target.outfitter_last_error
		local manual_download = last and outfitter.IsHTTPManualError(last.error)
		submenu
			:AddOption(manual_download and outfitter.L("outfitter_http_download", outfitter.URLDomain(last.download_path)) or "#outfitter_tempunblock", function()
				api.retry_outfit(target)
			end)
			:SetImage(manual_download and "icon16/world_go.png" or "icon16/arrow_refresh.png")
	end

	properties.Add("outfitter", {
		MenuLabel = "#outfitter",
		Order = 22,
		MenuIcon = "icon16/user_go.png",
		PrependSpacer = true,

		Filter = function(_, target, _)
			if not IsValid(target) or not target:IsPlayer() or not outfitter.IsEnabled() or not outfitter.CanPlayerMenu() then
				return false
			end

			local model = target:OutfitInfo()

			if model then
				return true
			end

			if api.get_player_networked_data(target) then
				return true
			end

			return false
		end,

		MenuOpen = function(_, option, target, _)
			if not IsValid(target) then
				return
			end

			local submenu = option:AddSubMenu()
			submenu
				:AddOption("#outfitter_openof", function()
					outfitter.UIOpenGUI()
				end)
				:SetImage("icon16/application_view_list.png")

			local model, download_path = target:OutfitInfo()
			local networked = api.get_player_networked_data(target)
			local reason = api.describe_outfit_error(target)

			if not model and networked then
				model, download_path = networked.mdl, networked.download_path

				if reason then
					submenu:AddOption(reason):SetImage("icon16/exclamation.png")
				end
			end

			if model then
				if api.is_blocked(model) then
					submenu
						:AddOption("#outfitter_unblockoutfit", function()
							api.unblock(model)
						end)
						:SetImage("icon16/status_online.png")
				else
					submenu
						:AddOption("#outfitter_blockof", function()
							api.block(model)
						end)
						:SetImage("icon16/status_offline.png")
				end

				local failed = not target:OutfitInfo()
					or target.outfitter_last_error
					or (download_path and outfitter._load_info_history[download_path] and outfitter._load_info_history[download_path].state == "error")
				if failed then
					add_retry_option(submenu, target)
				end

				submenu
					:AddOption("#outfitter_copymodelpath", function()
						SetClipboardText(model)
					end)
					:SetImage("icon16/page_white_copy.png")
			end

			if download_path and tonumber(download_path) then
				submenu
					:AddOption("#outfitter_openofwspage", function()
						gui.OpenURL("https://steamcommunity.com/workshop/filedetails/?id=" .. download_path)
					end)
					:SetImage("icon16/picture.png")
			end

			--[=[
			local developer = GetConVar("developer")
			local me = LocalPlayer()

			if IsValid(me) and me:IsAdmin() and developer and developer:GetBool() then
				local debugmenu = submenu:AddSubMenu("#debug", function() end, "icon16/wrench.png")
				debugmenu:AddOption("#outfitter_dbg_copytobot", function()
					local ok, err = outfitter.SendDebugOutfitToBot(target)

					if not ok then
						chat.AddText("[Outfitter] " .. tostring(err or "failed"))
					end
				end)
				debugmenu:AddOption("#outfitter_dbg_clearbot", function()
					local ok, err = outfitter.SendDebugClearOutfit(target)

					if not ok then
						chat.AddText("[Outfitter] " .. tostring(err or "failed"))
					end
				end)
				debugmenu:AddOption("#outfitter_dbg_dump", function()
					local debug_model, debug_source, skin, bodygroups, dependency_manifest = target:OutfitInfo()
					PrintTable({
						mdl = debug_model,
						download_path = debug_source,
						skin = skin,
						bodygroups = bodygroups,
						dependency_manifest = dependency_manifest,
					})
				end)
			end
			]=]
		end,

		Action = function(_, _)
			outfitter.UIOpenGUI()
		end,
	})
end
