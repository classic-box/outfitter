outfitter._load_info_history = outfitter._load_info_history or {}

function outfitter.Fullupdate()
	timer.Create("outfitterfullupdate", 0.2, 1, function()
		outfitter.UIFullupdate()
		LocalPlayer():ConCommand("record removeme", true)
		RunConsoleCommand("stop")
	end)
end

outfitter.outfitter_enabled = CreateClientConVar("outfitter_enabled", "1", true, true, outfitter.L("outfitter_on_tip"))

cvars.AddChangeCallback("outfitter_enabled", function(_, _, new)
	if new == "0" then
		outfitter.DisableEverything()
	elseif new == "1" then
		outfitter.EnableEverything()
	end
end)

function outfitter.IsEnabled()
	return outfitter.outfitter_enabled:GetBool()
end

do
	local download_notifications = CreateClientConVar("outfitter_download_notifications", "0", true, false, outfitter.L("outfitter_dlnotiftip"))

	function outfitter.CanDownloadNotification()
		return download_notifications:GetBool()
	end
end

hook.Add("InitPostEntity", "outfitter", function()
	timer.Simple(1, function()
		if not OUTFITTER_NO_UI then
			outfitter.co(outfitter.coDoAutowear)
		end
	end)
end)

do
	local play_sounds = CreateClientConVar("outfitter_sounds", "1", true, false, outfitter.L("outfitter_uisfxtip"))

	function outfitter.CanPlaySounds()
		return play_sounds:GetBool() and outfitter.GetElapsedInteractive() >= 30
	end
end

do
	local use_hands = CreateClientConVar("outfitter_hands", "1", true, false, outfitter.L("outfitter_guesschandstip"))

	function outfitter.ShouldHands()
		return use_hands:GetBool()
	end
end

do
	local legacy_animation_fix = CreateClientConVar("outfitter_animfix_oldmethod", "0", true, false, outfitter.L("outfitter_legacy"))

	function outfitter.UseOldAnimFixMethod()
		return legacy_animation_fix:GetBool()
	end

	function outfitter.FixLocalPlayerAnimations(allow_old)
		if allow_old and outfitter.UseOldAnimFixMethod() then
			return outfitter.Fullupdate()
		end

		outfitter.dbgn(8, "FixLocalPlayerAnimations()", allow_old and "allow_old" or "")
		-- Henke's workaround resets the local animation state without a full update.
		local state = LocalPlayer():GetPredictable()
		LocalPlayer():SetPredictable(not state)
		LocalPlayer():SetPredictable(state)
	end
end

do
	local distance_mode = CreateClientConVar("outfitter_distance_mode", "-1", true, false, outfitter.L("outfitter_help_distance"))
	local download_distance = CreateClientConVar("outfitter_distance", "2047", true, false, outfitter.L("outfitter_dldistancetip"))

	function outfitter.ShouldDistance()
		local mode = distance_mode:GetInt()

		if mode == 0 then
			return false
		elseif mode == 1 then
			return true
		end

		return outfitter.ServerSuggestDistance()
	end

	function outfitter.GetDistance()
		local distance = download_distance:GetFloat()

		if outfitter.ShouldDistance() then
			return distance > 0 and distance
		end
	end

	function outfitter.VisibleFilter(viewer, target)
		local distance = outfitter.GetDistance()

		if not distance then
			return false
		end

		return viewer:GetPos():DistToSqr(target:GetPos()) > distance * distance
	end
end

do
	local disable_high_perf = CreateClientConVar("outfitter_nohighperf", "0", false, false, outfitter.L("outfitter_help_performance"))
	local high_perf_requests = 0
	local before_first_frame = true

	function outfitter.IsHighPerf()
		return before_first_frame or (not disable_high_perf:GetBool() and high_perf_requests > 0)
	end

	function outfitter.SetHighPerf(mode, refresh_all)
		local was_active = outfitter.IsHighPerf()
		high_perf_requests = math.max(0, high_perf_requests + (mode and 1 or -1))

		if refresh_all and outfitter.IsHighPerf() ~= was_active then
			outfitter.RefreshPlayers()
		end
	end

	hook.Add("RenderScene", "outfitter_highperf", function()
		before_first_frame = false
		hook.Remove("RenderScene", "outfitter_highperf")
		outfitter.dbgn(2, "Stopping forced highperf mode", outfitter.IsHighPerf())
	end)

	function outfitter.coMinimizeGarbage()
		for i = 1, 2048 do
			if collectgarbage("step", math.ceil(i ^ 2)) then
				local steps_done = (i + 1) ^ 2 - 1

				return steps_done
			end

			outfitter.co.waittick()
		end

		return 2049 ^ 2 - 1
	end
end

do
	local auto_block = CreateClientConVar("outfitter_use_autoblacklist", "0", true, false, outfitter.L("outfitter_autoblocktip"))

	function outfitter.AutoblacklistEnabled()
		return auto_block:GetBool()
	end
end

local function refresh_dependencies()
	timer.Create("outfitter_dependency_refresh", 0.5, 1, function()
		if outfitter.RefreshDependencies then
			outfitter.RefreshDependencies()
		end
	end)
end

do
	local allow_dependencies = CreateClientConVar("outfitter_allow_dependencies", "1", true, false, outfitter.L("outfitter_allow_wsdepstip"))

	cvars.AddChangeCallback("outfitter_allow_dependencies", function(_, old, new)
		if tonumber(old) == 0 and tonumber(new) ~= 0 then
			refresh_dependencies()
		end
	end)

	function outfitter.ShouldMountChildren()
		return allow_dependencies:GetBool()
	end

	function outfitter.OutfitMaxSize()
		return outfitter.outfitter_maxsize:GetFloat() * 1000 * 1000
	end

	function outfitter.OutfitDefaultMaxSize()
		return (tonumber(outfitter.outfitter_maxsize:GetDefault()) or 0) * 1000 * 1000
	end

	-- The size slider uses whole decimal megabytes.
	function outfitter.NiceLimitSize(bytes)
		return outfitter.L("outfitter_megabytes", math.Round(bytes / 1000 / 1000))
	end

	function outfitter.OutfitDefaultMaxSizeText()
		return outfitter.L("outfitter_maxdlsizedefault", outfitter.NiceLimitSize(outfitter.OutfitDefaultMaxSize()))
	end
end

do
	local function parse_blocklist(data)
		if istable(data) then
			data = table.concat(data, "\n")
		end

		local terms = {}

		for line in string.gmatch(data, "[^\r\n]+") do
			if #string.Trim(line) > 0 then
				table.insert(terms, string.lower(string.Trim(line)))
			end
		end

		return terms, table.concat(terms, "\n")
	end

	local blocklist = parse_blocklist(file.Read("outfitter_blocklist.txt") or "") or {}

	function outfitter.SetTitleBlocklist(text)
		local terms, data = parse_blocklist(text)
		blocklist = terms
		file.Write("outfitter_blocklist.txt", data)
		outfitter.ClearTemporaryAllows()
	end

	function outfitter.GetTitleBlocklist()
		return blocklist
	end

	-- Session overrides bypass title and size limits. Content ratings still apply.
	local temporary_allows = {}

	function outfitter.TemporarilyAllowWS(workshop_id)
		if not workshop_id then
			return
		end

		temporary_allows[tostring(workshop_id)] = true
	end

	function outfitter.ClearTemporaryAllows()
		temporary_allows = {}
	end

	function outfitter.IsTemporarilyAllowed(workshop_id)
		if not workshop_id then
			return false
		end

		return temporary_allows[tostring(workshop_id)] == true
	end

	function outfitter.IsTitleNSFW(title)
		if not outfitter.AllowNSFW() and (string.find(string.lower(title), "nsfw") or string.find(title, " 18%+ ") or string.find(title, "18%+$")) then
			return true
		end

		return false
	end

	local content_ratings = {
		adult_only = "outfitter_rating_adult",
		general_mature = "outfitter_rating_mature",
		suggestive = "outfitter_rating_suggestive",
		nudity = "outfitter_rating_nudity",
	}

	---Returns a localized reason when the item is blocked, otherwise false.
	function outfitter.IsTitleBlocked(title, content_descriptors, workshop_id)
		if not outfitter.AllowNSFW() then
			if content_descriptors then
				for _, descriptor in ipairs(content_descriptors) do
					local rating = content_ratings[descriptor]

					if rating then
						return outfitter.L("outfitter_err_rating", outfitter.L(rating))
					end
				end
			end

			if outfitter.IsTitleNSFW(title) then
				return outfitter.L("outfitter_err_rating_title")
			end
		end

		if not outfitter.IsTemporarilyAllowed(workshop_id) then
			local lower_title = title and string.lower(title)

			for _, term in pairs(blocklist) do
				if lower_title and string.find(lower_title, term, 1, true) then
					return outfitter.L("outfitter_err_titlefilter_term", term)
				end
			end
		end

		return false
	end

	function outfitter.IsAddonNSFWBlocked(file_info, workshop_id)
		return outfitter.IsTitleBlocked(file_info.title, file_info.content_descriptors, workshop_id)
	end
end

do
	local strict_downloads = CreateClientConVar("outfitter_extra_safe_downloading", "0", true, false, outfitter.L("outfitter_help_strict"))

	function outfitter.IsParanoidMode()
		return strict_downloads:GetBool()
	end
end

do
	-- Steam's text filter depends on the selected language.
	local racial_slur_testers = string.Split(
		util.Base64Decode(
			"bmlnZ2VyCmhvbW8KYmliYQpwaWNoa3UKbmVncgpsZXNiYQpwZApqaWQKz4DOv8+Nz4PPhM63CmphcMOzCmNoZWNjCuyVoOyekAptYXJpY2EKY2lwCmZ1ZmEKbXVpc3QKZmF4YQpvw6cK0LPQtdC5CsSRxKk="
		),
		"\n"
	)
	local is_steam_filtering_chat

	function outfitter.IsSteamFilteringChat()
		if is_steam_filtering_chat ~= nil then
			return is_steam_filtering_chat
		end

		-- Steam exposes filtering results, but no flag for the user's filter settings.
		for filter_mode = TEXT_FILTER_UNKNOWN, TEXT_FILTER_NAME do
			for _, racial_slur_test in pairs(racial_slur_testers) do
				local filtered = util.FilterText(racial_slur_test, filter_mode)

				if filtered ~= racial_slur_test then
					is_steam_filtering_chat = true

					return true
				end
			end
		end

		is_steam_filtering_chat = false

		return false
	end

	local nsfw = CreateClientConVar("nsfw", "1", true, true, outfitter.L("outfitter_allownsfwtip"))

	function outfitter.AllowNSFW()
		return not outfitter.IsSteamFilteringChat() and nsfw:GetBool()
	end
end

do
	local strip_lua = CreateClientConVar("outfitter_download_strip_lua", "1", true, false, outfitter.L("outfitter_help_strip"))

	function outfitter.ShouldStripLuaFromDownloads()
		return strip_lua:GetBool()
	end
end

do
	local unsafe_mode = CreateClientConVar("outfitter_unsafe", "0", false, false, outfitter.L("outfitter_removesafetychecks"))

	if file.Exists("cfg/outfitter_force_unsafe.cfg", "GAME") then
		unsafe_mode:SetInt(1)
	end

	local warned = false

	function outfitter.IsUnsafe()
		return unsafe_mode:GetBool()
	end

	local function unsafe_spawn_warn(entity)
		local me = LocalPlayer()

		if entity ~= me then
			return
		end

		if warned then
			return
		end

		if not unsafe_mode:GetBool() then
			return
		end

		if not file.Exists("cfg/outfitter_force_unsafe.cfg", "GAME") then
			return
		end

		warned = true

		local warning = outfitter.L("outfitter_unsafe_forced")
		MsgC(Color(255, 100, 0), "[Outfitter] ", warning, "\n")
		chat.AddText(Color(255, 100, 0), "[Outfitter] ", color_white, warning)
	end

	hook.Add("OnEntityCreated", "outfitter", unsafe_spawn_warn)
end

do
	local friends_only = CreateClientConVar("outfitter_friendsonly", "0", true, false, outfitter.L("outfitter_friendsonlytip"))

	cvars.AddChangeCallback("outfitter_friendsonly", function(_, _, new)
		if new == "0" then
			outfitter.RefreshPlayers()
		end
	end)

	function outfitter.IsFriend(client)
		if LocalPlayer().IsFriend then
			return LocalPlayer():IsFriend(client)
		end

		return client:GetFriendStatus() == "friend"
	end

	function outfitter.IsFriendly(client)
		return client == LocalPlayer() or not friends_only:GetBool() or outfitter.IsFriend(client)
	end
end

local failsafe = CreateClientConVar("outfitter_failsafe", "0", true, false, outfitter.L("outfitter_failsafetip"))

function outfitter.IsFailsafe()
	return failsafe:GetBool()
end

function outfitter.SetFailsafe()
	failsafe:SetBool(true)
end

outfitter.outfitter_maxsize = CreateClientConVar("outfitter_maxsize", "70", true, false, outfitter.L("outfitter_maxdlsizetip"))

if outfitter.outfitter_maxsize:GetFloat() == 60 then
	-- Migrate the previous default.
	outfitter.outfitter_maxsize:SetInt(70)
end

cvars.AddChangeCallback("outfitter_maxsize", function(_, old, new)
	old = tonumber(old) or 0
	new = tonumber(new) or 0

	if outfitter.ShouldMountChildren and outfitter.ShouldMountChildren() and old > 0 and (new <= 0 or new > old) then
		refresh_dependencies()
	end
end)

do
	local player_menu = CreateClientConVar("outfitter_player_menu", "1", true, false, outfitter.L("outfitter_help_player_menu"))

	function outfitter.CanPlayerMenu()
		return player_menu:GetBool()
	end
end

outfitter.InitCrashSys()
