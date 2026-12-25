module("outfitter", package.seeall)

_M._load_info_history = _M._load_info_history or {}

--- Localized phrase for `key` (leading '#' optional), formatted with any extra args.
--- Use this instead of concatenating "#key" with text: GMod only resolves a
--- string that is exactly "#key", so "#key" .. x shows the raw key.
function L(key, ...)
	key = string.gsub(key, "^#", "")
	local phrase = language.GetPhrase(key)
	local n = select("#", ...)

	if n == 0 then
		return phrase
	end

	local args = { ... }

	for i = 1, n do
		local v = args[i]
		args[i] = type(v) == "number" and v or tostring(v)
	end

	if phrase ~= key then
		local ok, str = pcall(string.format, phrase, unpack(args, 1, n))

		if ok then
			return str
		end
	end

	-- missing/broken phrase (e.g. outdated localization files): still show the data
	for i = 1, n do
		args[i] = tostring(args[i])
	end

	return phrase .. " " .. table.concat(args, " ", 1, n)
end

Loc = L

function TranslateError(err, ...)
	if err == "maxverts" then
		err = L("outfitter_err_maxverts")
	elseif err == "nobones" then
		err = L("outfitter_err_nobones")
	elseif err == "noattachments" then
		err = L("outfitter_err_noattachments")
	end

	return err
end

function Fullupdate()
	timer.Create(Tag .. "fullupdate", 0.2, 1, function()
		UIFullupdate()
		LocalPlayer():ConCommand("record removeme", true)
		RunConsoleCommand("stop")
	end)
end

outfitter_enabled = CreateClientConVar("outfitter_enabled", "1", true, true, "Toggle outfitter outfits on/off")
cvars.AddChangeCallback("outfitter_enabled", function(cvar, old, new)
	if new == "0" then
		DisableEverything()
	elseif new == "1" then
		EnableEverything()
	end
end)

do
	function IsEnabled()
		return outfitter_enabled:GetBool()
	end
end

do
	local outfitter_download_notifications =
		CreateClientConVar("outfitter_download_notifications", "0", true, false, "Show download progress notifications")
	function CanDownloadNotification()
		return outfitter_download_notifications:GetBool()
	end
end

hook.Add("InitPostEntity", Tag, function()
	timer.Simple(1, function()
		if not OUTFITTER_NO_UI then
			co(coDoAutowear)
		end
	end)
end)

do
	local outfitter_sounds = CreateClientConVar("outfitter_sounds", "1", true, false, "Play informational sounds")

	function CanPlaySounds()
		return outfitter_sounds:GetBool() and GetElapsedInteractive() >= 30
	end
end

do
	local outfitter_hands = CreateClientConVar("outfitter_hands", "1", true, false, "Guess hands for playermodels")

	function ShouldHands()
		return outfitter_hands:GetBool()
	end
end

do
	local outfitter_animfix_oldmethod =
		CreateClientConVar("outfitter_animfix_oldmethod", "0", true, false, "Use fullupdate for local player animations (legacy fix)")
	function UseOldAnimFixMethod()
		return outfitter_animfix_oldmethod:GetBool()
	end

	function FixLocalPlayerAnimations(allow_old)
		if allow_old and UseOldAnimFixMethod() then
			return Fullupdate()
		end
		dbgn(8, "FixLocalPlayerAnimations()", allow_old and "allow_old" or "")
		-- credits to Henke for finding a possible "fix"
		local state = LocalPlayer():GetPredictable()
		LocalPlayer():SetPredictable(not state)
		LocalPlayer():SetPredictable(state)
	end
end

do
	-- -1: server preference
	-- 0: force disable distance check
	-- 1: force enable distance check
	local outfitter_distance_mode =
		CreateClientConVar("outfitter_distance_mode", "-1", true, false, "Distance mode: -1=server pref, 0=disable, 1=enable")
	local outfitter_distance = CreateClientConVar("outfitter_distance", "2047", true, false, "Max distance in units for outfit downloads")

	function ShouldDistance()
		local mode = outfitter_distance_mode:GetInt()

		if mode == 0 then
			return false
		elseif mode == 1 then
			return true
		end

		return ServerSuggestDistance()
	end

	function GetDistance()
		local d = outfitter_distance:GetFloat()

		if ShouldDistance() then
			return d > 0 and d
		end
	end

	function VisibleFilter(pl1, pl2)
		local dist = GetDistance()

		if not dist then
			return false
		end

		return pl1:GetPos():DistToSqr(pl2:GetPos()) > dist * dist
	end
end

do
	local outfitter_nohighperf = CreateClientConVar("outfitter_nohighperf", "0", false, false, "Disable high performance mode")
	local highperf = 0
	local before_first_frame = true

	function IsHighPerf()
		return before_first_frame or (not outfitter_nohighperf:GetBool() and highperf > 0)
	end

	function SetHighPerf(mode, refresh_all)
		local was_active = IsHighPerf()
		highperf = math.max(0, highperf + (mode and 1 or -1))

		if refresh_all and IsHighPerf() ~= was_active then
			RefreshPlayers()
		end
	end

	hook.Add("RenderScene", Tag .. "_highperf", function()
		before_first_frame = false
		hook.Remove("RenderScene", Tag .. "_highperf")
		dbgn(2, "Stopping forced highperf mode", IsHighPerf())
	end)

	function coMinimizeGarbage()
		for i = 1, 2048 do
			if collectgarbage("step", math.ceil(i ^ 2)) then
				local steps_done = (i + 1) ^ 2 - 1

				return steps_done
			end
			co.waittick()
		end

		return 2049 ^ 2 - 1
	end
end

do
	local outfitter_use_autoblacklist = CreateClientConVar("outfitter_use_autoblacklist", "0", true, false, "Auto-blacklist outfits that crash you")

	function AutoblacklistEnabled()
		return outfitter_use_autoblacklist:GetBool()
	end
end

local function refresh_dependencies()
	timer.Create(Tag .. "_dependency_refresh", 0.5, 1, function()
		if RefreshDependencies then
			RefreshDependencies()
		end
	end)
end

do
	local outfitter_allow_dependencies =
		CreateClientConVar("outfitter_allow_dependencies", "1", true, false, "Mount selected workshop dependencies with outfits")

	cvars.AddChangeCallback("outfitter_allow_dependencies", function(cvar, old, new)
		if tonumber(old) == 0 and tonumber(new) ~= 0 then
			refresh_dependencies()
		end
	end)

	function ShouldMountChildren()
		return outfitter_allow_dependencies:GetBool()
	end

	function OutfitMaxSize()
		return outfitter_maxsize:GetFloat() * 1000 * 1000
	end

	-- what players who never changed outfitter_maxsize download at most
	function OutfitDefaultMaxSize()
		return (tonumber(outfitter_maxsize:GetDefault()) or 0) * 1000 * 1000
	end

	-- size limits are whole megabytes (outfitter_maxsize), decimals only add noise
	function NiceLimitSize(bytes)
		return string.format("%d MB", math.Round(bytes / 1000 / 1000))
	end

	function OutfitDefaultMaxSizeText()
		return L("outfitter_maxdlsizedefault", NiceLimitSize(OutfitDefaultMaxSize()))
	end
end

do
	local function parse_blocklist(data)
		if istable(data) then
			data = table.concat(data, "\n")
		end

		local t = {}

		for l in string.gmatch(data, "[^\r\n]+") do
			if #string.Trim(l) > 0 then
				table.insert(t, string.lower(string.Trim(l)))
			end
		end

		return t, table.concat(t, "\n")
	end

	local blocklist = parse_blocklist(file.Read("outfitter_blocklist.txt") or "") or {}

	function SetTitleBlocklist(str)
		local thelist, data = parse_blocklist(str)
		blocklist = thelist
		file.Write("outfitter_blocklist.txt", data)
		ClearTemporaryAllows()
	end

	function GetTitleBlocklist()
		return blocklist
	end

	-- Session-only bypasses for specific workshop items ("temporarily unblock").
	-- These skip the local title blocklist and the outfitter_maxsize limit; the NSFW/content rating filter still applies.
	local temporary_allows = {}

	function TemporarilyAllowWS(workshop_id)
		if not workshop_id then
			return
		end

		temporary_allows[tostring(workshop_id)] = true
	end

	function ClearTemporaryAllows()
		temporary_allows = {}
	end

	function IsTemporarilyAllowed(workshop_id)
		if not workshop_id then
			return false
		end

		return temporary_allows[tostring(workshop_id)] == true
	end

	function IsTitleNSFW(title)
		if not AllowNSFW() and (string.find(string.lower(title), "nsfw") or string.find(title, " 18%+ ") or string.find(title, "18%+$")) then
			return true
		end

		return false
	end

	-- Returns false when not blocked, or a human-readable reason when blocked.
	-- wsid, when given, is honoured by the temporary-unblock feature (session-only).
	function IsTitleBlocked(title, content_descriptors, workshop_id)
		if not AllowNSFW() then
			if content_descriptors then
				for _, desc in ipairs(content_descriptors) do
					if desc == "adult_only" or desc == "general_mature" or desc == "suggestive" or desc == "nudity" then
						return L("outfitter_err_rating", desc)
					end
				end
			end

			if IsTitleNSFW(title) then
				return L("outfitter_err_rating_title")
			end
		end

		if not IsTemporarilyAllowed(workshop_id) then
			local t = title and string.lower(title)

			for _, l in pairs(blocklist) do
				if t and string.find(t, l, 1, true) then
					return L("outfitter_err_titlefilter_term", l)
				end
			end
		end

		return false
	end

	function IsAddonNSFWBlocked(file_info, workshop_id)
		return IsTitleBlocked(file_info.title, file_info.content_descriptors, workshop_id)
	end

	local error_phrases = {
		["oversize"] = "outfitter_err_oversize",
		["mdl"] = "outfitter_err_mdl",
		["invalid"] = "outfitter_err_mdl",
		["download"] = "outfitter_err_download",
		["file-corrupt"] = "outfitter_err_file_corrupt",
		["file-missing"] = "outfitter_err_file_missing",
		["file"] = "outfitter_err_file",
		["notgma"] = "outfitter_err_notgma",
		["decompress"] = "outfitter_err_decompress",
		["lzma-nosize"] = "outfitter_err_lzma_nosize",
		["gma-parse"] = "outfitter_err_gma_parse",
		["mount"] = "outfitter_err_mount",
		["gmarebuild"] = "outfitter_err_gmarebuild",
		["new_addon"] = "outfitter_err_new_addon",
		["banned"] = "outfitter_err_banned",
		["undownloadable"] = "outfitter_err_undownloadable",
		["noplayer"] = "outfitter_err_noplayer",
		["outdated"] = "outfitter_err_outdated",
		["canoutfit"] = "outfitter_err_canoutfit",
		["disabled"] = "outfitter_err_disabled",
		["http-manual"] = "outfitter_err_http_manual",
		["http-warning"] = "outfitter_err_http_manual",
		["http-friends"] = "outfitter_err_http_friends",
	}

	function ExplainErrorCode(err, download_path)
		if err == "blocked title" then
			local cached = download_path and _ws_cache[tostring(download_path)]
			local info = cached and cached[1]
			local reason = istable(info) and IsAddonNSFWBlocked(info, download_path)

			return reason or L("outfitter_err_titlefilter")
		end

		local phrase = error_phrases[err]

		if phrase then
			return L(phrase)
		end

		if err == "http-untrusted" then
			return L("outfitter_err_http_untrusted", URLDomain(tostring(download_path)))
		end

		return err
	end
end

do
	local outfitter_extra_safe_downloading =
		CreateClientConVar("outfitter_extra_safe_downloading", "0", true, false, "Extra safe / paranoid download mode")
	function IsParanoidMode()
		return outfitter_extra_safe_downloading:GetBool()
	end
end

do
	-- Censorship depends on steam language
	-- shortest racial slur from every language from steam api in 2021
	local racial_slur_testers = string.Split(
		util.Base64Decode(
			"bmlnZ2VyCmhvbW8KYmliYQpwaWNoa3UKbmVncgpsZXNiYQpwZApqaWQKz4DOv8+Nz4PPhM63CmphcMOzCmNoZWNjCuyVoOyekAptYXJpY2EKY2lwCmZ1ZmEKbXVpc3QKZmF4YQpvw6cK0LPQtdC5CsSRxKk="
		),
		"\n"
	)
	local is_steam_filtering_chat

	function IsSteamFilteringChat()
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

	local nsfw = CreateClientConVar("nsfw", "1", true, true, "Allow NSFW content (Steam can still block with text filter)")

	function AllowNSFW()
		return not IsSteamFilteringChat() and nsfw:GetBool()
	end
end

do
	local outfitter_download_strip_lua =
		CreateClientConVar("outfitter_download_strip_lua", "1", true, false, "Strip Lua files from downloaded GMAs (exploit protection)")
	function ShouldStripLuaFromDownloads()
		return outfitter_download_strip_lua:GetBool()
	end
end
do
	local outfitter_unsafe = CreateClientConVar(
		"outfitter_unsafe",
		"0",
		false,
		false,
		"Remove some outfit checks (for self only). Create cfg/outfitter_force_unsafe.cfg to force enable (will print a warning)."
	)

	if file.Exists("cfg/outfitter_force_unsafe.cfg", "GAME") then
		outfitter_unsafe:SetInt(1)
	end

	local warned = false

	function IsUnsafe()
		return outfitter_unsafe:GetBool()
	end

	local function unsafe_spawn_warn(ent)
		local me = LocalPlayer()

		if ent ~= me then
			return
		end

		if warned then
			return
		end

		if not outfitter_unsafe:GetBool() then
			return
		end

		if not file.Exists("cfg/outfitter_force_unsafe.cfg", "GAME") then
			return
		end

		warned = true

		MsgC(Color(255, 100, 0), "[Outfitter] WARNING: Unsafe mode force-enabled by cfg/outfitter_force_unsafe.cfg\n")
		chat.AddText(Color(255, 100, 0), "[Outfitter] ", Color(255, 255, 255), "WARNING: Unsafe mode force-enabled by cfg/outfitter_force_unsafe.cfg")
	end

	hook.Add("OnEntityCreated", Tag, unsafe_spawn_warn)
end

do
	local outfitter_friendsonly = CreateClientConVar("outfitter_friendsonly", "0", true, false, "Block outfits from non-friends")

	cvars.AddChangeCallback("outfitter_friendsonly", function(cvar, old, new)
		if new == "0" then
			RefreshPlayers()
		end
	end)

	function IsFriend(client)
		if LocalPlayer().IsFriend then
			return LocalPlayer():IsFriend(client)
		end

		return client:GetFriendStatus() == "friend"
	end

	function IsFriendly(client)
		return client == LocalPlayer() or not outfitter_friendsonly:GetBool() or IsFriend(client)
	end
end

local outfitter_failsafe = CreateClientConVar("outfitter_failsafe", "0", true, false, "Ticked automatically after crash detected from outfit apply")

function IsFailsafe()
	return outfitter_failsafe:GetBool()
end

function SetFailsafe()
	outfitter_failsafe:SetBool(true)
end

outfitter_maxsize = CreateClientConVar("outfitter_maxsize", "70", true, false, "Max download size (MB) for an outfit + dependencies")

if outfitter_maxsize:GetFloat() == 60 then
	-- Override old default
	outfitter_maxsize:SetInt(70)
end

cvars.AddChangeCallback("outfitter_maxsize", function(cvar, old, new)
	old = tonumber(old) or 0
	new = tonumber(new) or 0

	if ShouldMountChildren and ShouldMountChildren() and old > 0 and (new <= 0 or new > old) then
		refresh_dependencies()
	end
end)

do
	local outfitter_player_menu =
		CreateClientConVar("outfitter_player_menu", "1", true, false, "Show a menu item on each player to open their outfit workshop page")
	function CanPlayerMenu()
		return outfitter_player_menu:GetBool()
	end
end

InitCrashSys()
