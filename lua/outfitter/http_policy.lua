module("outfitter", package.seeall)

do
	-- Whose outfits may be downloaded from HTTP URLs without asking.
	-- Manual: only when picked from the player's right-click menu (api.retry_outfit).
	local MANUAL, EVERYONE, FRIENDS = 0, 1, 2
	local outfitter_allow_http = CreateClientConVar(
		"outfitter_allow_http",
		tostring(EVERYONE),
		true,
		false,
		"Download outfits from outside the Workshop: 0 = manually (right-click a player), 1 = everyone's, 2 = friends' only",
		0,
		2
	)
	local outfitter_allow_unsafe_http =
		CreateClientConVar("outfitter_allow_unsafe_http", "0", true, false, "Load outfits from untrusted URLs (may leak IP)")

	-- The first automatic HTTP download ever waits for ShowHTTPWarning (http_warning.lua)
	local warned_key = Tag .. "_http_warned"
	local warned = util.GetPData("0", warned_key) == "1"

	function HTTPWarningShown()
		return warned
	end

	function SetHTTPWarningShown(shown)
		warned = shown ~= false

		if warned then
			util.SetPData("0", warned_key, "1")
		else
			util.RemovePData("0", warned_key)
		end
	end

	function SetHTTPManual()
		outfitter_allow_http:SetInt(MANUAL)
	end

	function AllowsUntrustedURLs()
		return outfitter_allow_unsafe_http:GetBool()
	end

	cvars.AddChangeCallback("outfitter_allow_http", function()
		-- whoever changes this knows what it does
		SetHTTPWarningShown()
		RetryHTTPPlayers()
	end, Tag)

	cvars.AddChangeCallback("outfitter_allow_unsafe_http", function(_, _, new)
		if tobool(new) then
			RetryHTTPPlayers()
		end
	end, Tag)

	-- Fills a DComboBox with the outfitter_allow_http choices
	function SetupHTTPModeCombo(combo)
		combo:SetSortItems(false)
		combo:SetTooltip("#outfitter_http_modetip")
		combo.OnSelect = function(_, _, _, data)
			outfitter_allow_http:SetInt(tonumber(data))
			-- picking the current value again is an answer to the first download warning, too
			if not warned then
				SetHTTPWarningShown()
				RetryHTTPPlayers()
			end
		end
		combo:AddChoice("#outfitter_http_everyone", tostring(EVERYONE), nil, "icon16/world.png")
		combo:AddChoice("#outfitter_http_friends", tostring(FRIENDS), nil, "icon16/group.png")
		combo:AddChoice("#outfitter_http_manual", tostring(MANUAL), nil, "icon16/mouse.png")
		combo:SetConVar("outfitter_allow_http")
	end

	function URLDomain(url)
		return string.match(string.match(url, "^%w-://(.+)") or url, "^([^/]+)") or url
	end

	-- Is the URL on a trusted download site (or are untrusted ones allowed)?
	function AllowedHTTPURL(url)
		if outfitter_allow_unsafe_http:GetBool() then
			return true
		end

		if _G.gurl and _G.gurl.check_url then
			return _G.gurl.check_url(url)
		end

		return false, "gurl addon missing"
	end

	-- URLs the user typed in themselves this session: they may wear these even when
	-- the URL is not on the allowed list (other players will still refuse them).
	local own_urls = {}

	function AllowHTTPURLForSelf(url)
		own_urls[url] = true
	end

	-- URLs picked from a player's right-click menu this session. Still have to be on a trusted site.
	local manual_urls = {}

	function AllowHTTPURLManually(url)
		manual_urls[url] = true
	end

	-- Returns true, or false and an error code for ExplainErrorCode
	function AllowedHTTPURLFor(url, client)
		local is_me = client == LocalPlayer()

		if is_me and own_urls[url] then
			return true
		end

		if not AllowedHTTPURL(url) then
			return false, "http-untrusted"
		end

		if manual_urls[url] then
			return true
		end

		local mode = outfitter_allow_http:GetInt()

		if mode == MANUAL then
			return false, "http-manual"
		end

		if mode == FRIENDS and not is_me and not IsFriend(client) then
			return false, "http-friends"
		end

		if not warned then
			ShowHTTPWarning()

			return false, "http-warning"
		end

		return true
	end

	-- Would downloading it manually help?
	function IsHTTPManualError(err)
		return err == "http-manual" or err == "http-friends" or err == "http-warning"
	end

	-- The settings changed: try the outfits they were blocking again
	function RetryHTTPPlayers()
		for _, client in player.Iterator() do
			local last = client.outfitter_last_error

			if last and (IsHTTPManualError(last.error) or last.error == "http-untrusted") then
				if client == LocalPlayer() and client:OutfitInfo() then
					OnChangeOutfit(client, client:OutfitInfo())
				else
					client.outfitter_nvar = nil
					OnPlayerVisible(client)
				end
			end
		end
	end

	-- Called when the user enters a URL in the GUI. Returns whether to go ahead and wear it.
	-- Their own choice, so this works no matter whose outfits outfitter_allow_http lets through.
	function CheckOwnHTTPURL(url)
		if not AllowedHTTPURL(url) then
			chat.AddText(
				Color(255, 100, 0),
				"[Outfitter] ",
				Color(255, 255, 255),
				L("outfitter_warnlist_others", URLDomain(url), "https://github.com/Metastruct/outfitter/#http-url-feature")
			)
		end
		AllowHTTPURLForSelf(url)

		return true
	end
end
