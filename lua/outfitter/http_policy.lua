do
	local MANUAL, EVERYONE, FRIENDS = 0, 1, 2
	local outfitter_allow_http = CreateClientConVar("outfitter_allow_http", tostring(EVERYONE), true, false, outfitter.L("outfitter_help_http"), 0, 2)
	local outfitter_allow_unsafe_http = CreateClientConVar("outfitter_allow_unsafe_http", "0", true, false, outfitter.L("outfitter_untrustedurl"))

	local warned = util.GetPData("0", "outfitter_http_warned") == "1"

	function outfitter.HTTPWarningShown()
		return warned
	end

	function outfitter.SetHTTPWarningShown(shown)
		warned = shown ~= false

		if warned then
			util.SetPData("0", "outfitter_http_warned", "1")
		else
			util.RemovePData("0", "outfitter_http_warned")
		end
	end

	function outfitter.SetHTTPManual()
		outfitter_allow_http:SetInt(MANUAL)
	end

	function outfitter.AllowsUntrustedURLs()
		return outfitter_allow_unsafe_http:GetBool()
	end

	cvars.AddChangeCallback("outfitter_allow_http", function()
		outfitter.SetHTTPWarningShown()
		outfitter.RetryHTTPPlayers()
	end, "outfitter")

	cvars.AddChangeCallback("outfitter_allow_unsafe_http", function(_, _, new)
		if tobool(new) then
			outfitter.RetryHTTPPlayers()
		end
	end, "outfitter")

	function outfitter.SetupHTTPModeCombo(combo)
		combo:SetSortItems(false)
		combo:SetTooltip("#outfitter_http_modetip")

		combo.OnSelect = function(_, _, _, data)
			outfitter_allow_http:SetInt(tonumber(data))

			-- Selecting the current option also acknowledges the warning.
			if not warned then
				outfitter.SetHTTPWarningShown()
				outfitter.RetryHTTPPlayers()
			end
		end

		combo:AddChoice("#outfitter_http_everyone", tostring(EVERYONE), nil, "icon16/world.png")
		combo:AddChoice("#outfitter_http_friends", tostring(FRIENDS), nil, "icon16/group.png")
		combo:AddChoice("#outfitter_http_manual", tostring(MANUAL), nil, "icon16/mouse.png")
		combo:SetConVar("outfitter_allow_http")
	end

	function outfitter.URLDomain(url)
		return string.match(string.match(url, "^%w-://(.+)") or url, "^([^/]+)") or url
	end

	function outfitter.AllowedHTTPURL(url)
		if outfitter_allow_unsafe_http:GetBool() then
			return true
		end

		if gurl and gurl.check_url then
			return gurl.check_url(url)
		end

		return false, "gurl addon missing"
	end

	-- A URL entered by the player is allowed only for their own outfit.
	local own_urls = {}

	function outfitter.AllowHTTPURLForSelf(url)
		own_urls[url] = true
	end

	-- Manual retries still require a trusted site.
	local manual_urls = {}

	function outfitter.AllowHTTPURLManually(url)
		manual_urls[url] = true
	end

	function outfitter.AllowedHTTPURLFor(url, client)
		local is_me = client == LocalPlayer()

		if is_me and own_urls[url] then
			return true
		end

		if not outfitter.AllowedHTTPURL(url) then
			return false, "http-untrusted"
		end

		if manual_urls[url] then
			return true
		end

		local mode = outfitter_allow_http:GetInt()

		if mode == MANUAL then
			return false, "http-manual"
		end

		if mode == FRIENDS and not is_me and not outfitter.IsFriend(client) then
			return false, "http-friends"
		end

		if not warned then
			outfitter.ShowHTTPWarning()

			return false, "http-warning"
		end

		return true
	end

	function outfitter.IsHTTPManualError(err)
		return err == "http-manual" or err == "http-friends" or err == "http-warning"
	end

	function outfitter.RetryHTTPPlayers()
		for _, client in player.Iterator() do
			local last = client.outfitter_last_error

			if last and (outfitter.IsHTTPManualError(last.error) or last.error == "http-untrusted") then
				if client == LocalPlayer() and client:OutfitInfo() then
					outfitter.OnChangeOutfit(client, client:OutfitInfo())
				else
					client.outfitter_nvar = nil
					outfitter.OnPlayerVisible(client)
				end
			end
		end
	end

	-- Warn before using a site that other players may block.
	function outfitter.CheckOwnHTTPURL(url)
		if not outfitter.AllowedHTTPURL(url) then
			chat.AddText(
				Color(255, 100, 0),
				"[Outfitter] ",
				Color(255, 255, 255),
				outfitter.L("outfitter_warnlist_others", outfitter.URLDomain(url), "https://github.com/Metastruct/outfitter/#http-url-feature")
			)
		end

		outfitter.AllowHTTPURLForSelf(url)

		return true
	end
end
