--[=[
-- outfitter_status: per-player outfit state, in both realms.
-- Server: what each player has networked, players with an outfit first, then by userid.
-- Client: what this client did with it, visible (non-dormant) players first, then by distance.

local COL_HEAD = Color(130, 200, 255)
local COL_DIM = Color(140, 140, 140)
local COL_TEXT = Color(220, 220, 220)
local COL_OK = Color(120, 230, 120)
local COL_BUSY = Color(240, 200, 80)
local COL_BAD = Color(240, 110, 90)

-- pads to n columns, always leaving at least one space before the next column
local function fit(s, n)
	s = tostring(s or "")
	local len = utf8.len(s) or #s

	if len > n - 1 then
		return utf8.sub(s, 1, n - 2) .. "~ "
	end

	return s .. string.rep(" ", n - len)
end

-- column width that fits the longest value (plus a gap), within limits
local function width(rows, key, title, min, max)
	local w = #title

	for _, r in ipairs(rows) do
		local v = r[key]

		if v then
			w = math.max(w, utf8.len(v) or #v)
		end
	end

	return math.Clamp(w + 2, min, max)
end

local function networked(client)
	local encoded = client:GetNetData("OF")

	if not encoded then
		return
	end

	local model, download_info, dependency_manifest = outfitter.DecodeOutfitterPayload(encoded)

	if not model then
		return
	end

	local deps = istable(dependency_manifest) and istable(dependency_manifest.dependencies) and #dependency_manifest.dependencies or 0

	return model, download_info, deps
end

local function source(download_info, deps)
	local s = tostring(download_info or "-")

	if deps > 0 then
		s = s .. string.format(" +%d dep%s", deps, deps == 1 and "" or "s")
	end

	return s
end

if SERVER then
	concommand.Add("outfitter_status", function(client)
		if IsValid(client) and not client:IsAdmin() then
			return
		end

		local rows = {}

		for _, p in ipairs(player.GetAll()) do
			local model, download_info, deps = networked(p)
			rows[#rows + 1] = { pl = p, mdl = model, download_info = download_info, deps = deps or 0 }
			rows[#rows].source = model and source(download_info, deps or 0)
		end
		table.sort(rows, function(a, b)
			if (a.mdl ~= nil) ~= (b.mdl ~= nil) then
				return a.mdl ~= nil
			end

			return a.pl:UserID() < b.pl:UserID()
		end)

		local worn = 0

		for _, r in ipairs(rows) do
			if r.mdl then
				worn = worn + 1
			end
		end

		local wm = width(rows, "mdl", "networked model", 18, 90)
		local ws = width(rows, "source", "source", 8, 70)
		MsgC(COL_HEAD, string.format("\n=== Outfitter status (server) - %d players, %d with an outfit ===\n", #rows, worn))
		MsgC(COL_DIM, fit("uid", 6), fit("player", 22), fit("networked model", wm), fit("source", ws), "server model\n")

		for _, r in ipairs(rows) do
			local p = r.pl
			MsgC(COL_TEXT, fit(p:UserID(), 6), fit(p:Nick(), 22))

			if r.mdl then
				MsgC(COL_OK, fit(r.mdl, wm))
				MsgC(COL_TEXT, fit(r.source, ws))
			else
				MsgC(COL_DIM, fit("-", wm), fit("", ws))
			end
			MsgC(COL_DIM, p:GetModel(), "\n")
		end
	end, nil, "(Admin) List each player's networked outfit")

	return
end

-- state (short, for the column), its colour, and an optional longer explanation
local function client_state(client, me, model, download_info)
	if not model then
		return "none", COL_DIM
	end

	local rej = outfitter.GetRejectedRequest(download_info, model)
	local rejnote

	if rej ~= nil then
		rejnote = rej and "rejected: " .. table.concat(outfitter.UIGetRejectReasons(rej), "; ") or "rejected: model is not in the addon"
	end

	if client:GetModel() == model then
		return rejnote and "worn (rejected model)" or "worn", rejnote and COL_BUSY or COL_OK, rejnote
	end

	if client ~= me and not outfitter.IsEnabled() then
		return "off (outfitter_enabled 0)", COL_DIM
	end

	if client.outfitter_changing then
		return "loading", COL_BUSY
	end

	local err = client.outfitter_last_error and outfitter.api.describe_outfit_error(client)

	if err then
		return "error", COL_BAD, err .. (rejnote and " / " .. rejnote or "")
	end

	if outfitter.api.is_blocked(model) then
		return "blocked", COL_BAD, outfitter.L("outfitter_err_blocklisted")
	end

	if rejnote then
		return "rejected", COL_BAD, rejnote
	end

	if client:IsDormant() then
		return "dormant", COL_DIM, "applies when the player is visible to you"
	end

	if client ~= me and outfitter.VisibleFilter(me, client) then
		return "too far", COL_DIM, "beyond outfitter_distance"
	end

	local hist = download_info and outfitter._load_info_history[download_info]

	if hist and hist.state then
		return "pending (" .. tostring(hist.state) .. ")", COL_BUSY
	end

	return "not applied", COL_BUSY
end

-- Prints every player, visible (non-dormant) ones first, then by distance.
-- verbose adds original model, skin/bodygroups and load history per player.
function outfitter.PrintPlayerStatus(verbose)
	local me = LocalPlayer()

	if not IsValid(me) then
		return
	end

	local mypos = me:GetPos()

	local rows = {}

	for _, p in ipairs(player.GetAll()) do
		local model, download_info, deps = networked(p)
		local state, col, detail = client_state(p, me, model, download_info)
		rows[#rows + 1] = {
			pl = p,
			mdl = model,
			download_info = download_info,
			deps = deps or 0,
			dist = p:GetPos():Distance(mypos),
			dormant = p ~= me and p:IsDormant(),
			state = state,
			col = col,
			detail = detail,
		}
	end
	table.sort(rows, function(a, b)
		if a.dormant ~= b.dormant then
			return not a.dormant
		end

		return a.dist < b.dist
	end)

	local counts = {}

	for _, r in ipairs(rows) do
		local k = string.match(r.state, "^(%a+)")
		counts[k] = (counts[k] or 0) + 1
	end

	local summary = {}

	for k, n in SortedPairs(counts) do
		summary[#summary + 1] = string.format("%s %d", k, n)
	end

	MsgC(COL_HEAD, string.format("\n=== Outfitter status (client) - %d players: %s ===\n", #rows, table.concat(summary, ", ")))
	MsgC(
		COL_DIM,
		string.format(
			"enabled=%s  maxsize=%s  distance=%s\n",
			tostring(outfitter.IsEnabled()),
			outfitter.NiceLimitSize(outfitter.OutfitMaxSize()),
			outfitter.GetDistance() and tostring(math.floor(outfitter.GetDistance())) or "off"
		)
	)
	local wm = width(rows, "mdl", "model", 10, 90)
	MsgC(COL_DIM, fit("uid", 6), fit("player", 22), fit("dist", 7), fit("state", 24), fit("model", wm), "source\n")

	for _, r in ipairs(rows) do
		local p = r.pl
		local dist = p == me and "you" or r.dormant and "dorm." or tostring(math.floor(r.dist))
		MsgC(COL_TEXT, fit(p:UserID(), 6), fit(p:Nick(), 22))
		MsgC(r.dormant and COL_DIM or COL_TEXT, fit(dist, 7))
		MsgC(r.col, fit(r.state, 24))

		if r.mdl then
			MsgC(COL_TEXT, fit(r.mdl, wm), source(r.download_info, r.deps), "\n")
		else
			MsgC(COL_DIM, "-\n")
		end

		if r.detail then
			MsgC(r.col, "      -> ", r.detail, "\n")
		end

		if verbose then
			local _, _, skin, bodygroups = p:OutfitInfo()
			local hist = r.download_info and outfitter._load_info_history[r.download_info]
			MsgC(
				COL_DIM,
				string.format(
					"      current=%s original=%s skin=%s bodygroups=%s load=%s\n",
					p:GetModel(),
					tostring(p.original_model),
					tostring(skin),
					istable(bodygroups) and util.TableToJSON(bodygroups) or tostring(bodygroups),
					hist and tostring(hist.state) .. (hist.error and " (" .. tostring(hist.error) .. ")" or "") or "-"
				)
			)
		end
	end
end

concommand.Add("outfitter_status", function()
	outfitter.PrintPlayerStatus(false)
end, nil, "List each player's outfit and what this client did with it")

concommand.Add("outfitter_dump", function()
	local COL_INFO = Color(180, 180, 180)
	local COL_SECTION = Color(130, 200, 255)
	local COL_VALUE = Color(200, 255, 200)
	local COL_NONE = Color(140, 140, 140)
	local COL_KEY = Color(200, 200, 200)

	outfitter.PrintPlayerStatus(true)

	MsgC(COL_SECTION, "\n=== Crash blacklist ===\n")
	local crashlist = outfitter.GetCrashList()

	if crashlist and next(crashlist) then
		for key, vals in pairs(crashlist) do
			for val in pairs(istable(vals) and vals or {}) do
				MsgC(COL_INFO, tostring(key), " ", tostring(val), "\n")
			end
		end
	else
		MsgC(COL_NONE, "none\n")
	end

	MsgC(COL_SECTION, "\n=== Autoload ===\n")
	local autoload = util.GetPData("0", "outfitter_autowear")

	if autoload and autoload ~= "" and autoload ~= "nil" then
		MsgC(COL_VALUE, autoload .. "\n")
	else
		MsgC(COL_NONE, "none\n")
	end

	MsgC(COL_SECTION, "\n=== Blocklist ===\n")
	local blocklist = outfitter.api.get_blocklist()

	if blocklist and next(blocklist) then
		for model in pairs(blocklist) do
			MsgC(COL_INFO, model .. "\n")
		end
	else
		MsgC(COL_NONE, "none\n")
	end

	MsgC(COL_SECTION, "\n=== History (played models) ===\n")
	local hist = outfitter.UIGetHistory()

	if hist and next(hist) then
		for i, v in ipairs(hist) do
			MsgC(COL_INFO, string.format("[%d] %s\n", i, tostring(v[3])))
			MsgC(COL_KEY, "  wsid = ")
			MsgC(COL_INFO, tostring(v[1]) .. "\n")
			MsgC(COL_KEY, "  mdl  = ")
			MsgC(COL_INFO, tostring(v[2]) .. "\n")
		end
	else
		MsgC(COL_NONE, "none\n")
	end
end, nil, "Dump players, autoload config, blocklist, and played models history")
]=]
