local tag = "outfitter"
module(tag, package.seeall)

---@class OutfitterData
---@field mdl string Model path (e.g. "models/player/kleiner.mdl")
---@field download_path string|false Workshop ID, HTTP URL, or false if no download source
---@field skin number|nil Skin index
---@field bodygroups table|nil Bodygroup overrides (e.g. {HeadAttachment = 0, Backpack = 2})
---@field dependency_manifest table|nil Dependency manifest {version = 1, dependencies = {"wsid1", "wsid2"}}

local api = rawget(_M, "api") or {}
local temporary = {}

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
	RemoveOutfit()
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
	local manifest, err = NormalizeDependencyManifest(data.dependency_manifest)

	if err then
		return false, err
	end

	if source then
		local ok, reason = NetworkOutfit(data.mdl, source, manifest)

		if not ok then
			return false, reason
		end
	end

	OnChangeOutfit(client, data.mdl, source, data.skin, data.bodygroups, manifest)

	return true
end

do
	local blocklist_key = tag .. "_model_blocklist"
	local blocklist = ReadOutfitData(blocklist_key) or {}

	function api.block(model)
		if not model then
			return
		end

		temporary[model] = nil
		blocklist[model] = true
		SaveOutfitData(blocklist_key, blocklist)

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

		temporary[model] = nil
		blocklist[model] = nil
		SaveOutfitData(blocklist_key, blocklist)

		for _, client in ipairs(player.GetAll()) do
			local data = api.get_player_networked_data(client)

			if data and data.mdl == model then
				client.outfitter_nvar = nil
				OnPlayerVisible(client)
			end
		end
	end

	function api.is_blocked(model)
		if not model then
			return false
		end

		return blocklist[model] == true and not temporary[model]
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

	local encoded = client:GetNetData(NTag)

	if not encoded then
		return
	end

	local model, download_path, dependency_manifest = DecodeOutfitterPayload(encoded)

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
		local reason = ExplainErrorCode(last.error, last.download_path)

		return reason, { mdl = last.mdl, download_path = last.download_path }
	end

	if data then
		if api.is_blocked(data.mdl) then
			return L("outfitter_err_blocklisted"), data
		end

		if client.enforce_model == data.mdl then
			return nil
		end

		return L("outfitter_err_unknown"), data
	end

	return nil
end

---Temporarily unblocks a player's outfit (session-only, also bypasses the size limit) and retries downloading/applying it.
---Outfits from HTTP URLs are downloaded no matter whose outfits outfitter_allow_http lets through, if the site is trusted.
---Clears the workshop fetch failure cache so a previously-blocked item is fetched again.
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
		temporary[model] = true
	end

	if download_path and tonumber(download_path) then
		TemporarilyAllowWS(download_path)
		ResetWS(download_path)
	elseif IsHTTPURL(download_path) then
		AllowHTTPURLManually(download_path)
	end

	client.outfitter_last_error = nil

	if data then
		client.outfitter_nvar = nil
		OnPlayerVisible(client)
	else
		OnChangeOutfit(client, client:OutfitInfo())
	end

	return true
end

hook.Add("CanOutfit", tag, function(client, model, download_info)
	if api.is_blocked(model) then
		return false
	end
end)

_M.api = api

do
	-- "Download from <site>" when only outfitter_allow_http is in the way, otherwise "retry"
	local function add_retry_option(submenu, ent)
		local last = ent.outfitter_last_error
		local http = last and IsHTTPManualError(last.error)
		submenu
			:AddOption(http and L("outfitter_http_download", URLDomain(last.download_path)) or "#outfitter_tempunblock", function()
				api.retry_outfit(ent)
			end)
			:SetImage(http and "icon16/world_go.png" or "icon16/arrow_refresh.png")
	end

	properties.Add("outfitter", {
		MenuLabel = "#outfitter",
		Order = 22,
		MenuIcon = "icon16/user_go.png",
		PrependSpacer = true,

		Filter = function(self, ent, client)
			if not IsValid(ent) or not ent:IsPlayer() or not IsEnabled() or not CanPlayerMenu() then
				return false
			end

			local model = ent:OutfitInfo()

			if model then
				return true
			end

			if api.get_player_networked_data(ent) then
				return true
			end

			return false
		end,

		MenuOpen = function(self, option, ent, tr)
			if not IsValid(ent) then
				return
			end

			local submenu = option:AddSubMenu()
			submenu
				:AddOption("#outfitter_openof", function()
					UIOpenGUI()
				end)
				:SetImage("icon16/application_view_list.png")
			local model, download_path = ent:OutfitInfo()

			local networked = api.get_player_networked_data(ent)
			local reason = api.describe_outfit_error(ent)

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

				local failed = not ent:OutfitInfo()
					or ent.outfitter_last_error
					or (download_path and _load_info_history[download_path] and _load_info_history[download_path].state == "error")
				if failed then
					add_retry_option(submenu, ent)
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

			local developer = GetConVar("developer")
			local me = LocalPlayer()

			if IsValid(me) and me:IsAdmin() and developer and developer:GetBool() then
				local debugmenu = submenu:AddSubMenu("#debug", function() end, "icon16/wrench.png")
				debugmenu:AddOption("#outfitter_dbg_copytobot", function()
					local ok, err = SendDebugOutfitToBot(ent)

					if not ok then
						chat.AddText("[Outfitter] " .. tostring(err or "failed"))
					end
				end)
				debugmenu:AddOption("#outfitter_dbg_clearbot", function()
					local ok, err = SendDebugClearOutfit(ent)

					if not ok then
						chat.AddText("[Outfitter] " .. tostring(err or "failed"))
					end
				end)
				debugmenu:AddOption("#outfitter_dbg_dump", function()
					local debug_model, debug_source, skin, bodygroups, dependency_manifest = ent:OutfitInfo()
					PrintTable({
						mdl = debug_model,
						download_path = debug_source,
						skin = skin,
						bodygroups = bodygroups,
						dependency_manifest = dependency_manifest,
					})
				end)
			end
		end,

		Action = function(self, ent)
			UIOpenGUI()
		end,
	})
end
