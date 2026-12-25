local MAX_FILES = 16384
local MAX_UNPACKED = 512 * 1024 * 1024
local mounted = {}

function outfitter.IsUGCFilePath(path)
	return string.find(path, "^.:") ~= nil or string.find(path, "^[\\/]") ~= nil or string.find(path, "content[\\/]4000[\\/]") ~= nil
end

function outfitter.LZMASize(path)
	local handle = file.Open(path, "rb", "MOD")

	if not handle then
		return nil, "file"
	end

	local header = handle:Read(14)
	handle:Close()

	if not header or #header < 14 or string.byte(header) >= 225 then
		return nil, "notlzma"
	end

	-- LZMA-alone stores an eight-byte little-endian size after the properties.
	if string.sub(header, 6, 13) == string.rep("\255", 8) then
		return nil, "lzma-nosize"
	end

	if string.sub(header, 10, 13) ~= string.rep("\0", 4) then
		return nil, "oversize"
	end

	local a, b, c, d = string.byte(header, 6, 9)
	local size = a + b * 256 + c * 65536 + d * 16777216

	if size == 0 then
		return nil, "notlzma"
	end

	if size > MAX_UNPACKED then
		return nil, "oversize"
	end

	return size
end

function outfitter.TestLZMA(path)
	local size, err = outfitter.LZMASize(path)

	return size ~= nil, err
end

-- EnumFiles reuses its entry table. Copy only fields needed after each iteration.
local function list_files(archive)
	local files = {}

	for i = 1, MAX_FILES + 1 do
		local entry, err = archive:EnumFiles()

		if err then
			return nil, err
		end

		if not entry then
			return files
		end

		files[i] = { Name = entry.Name, Offset = entry.Offset, Size = entry.Size }
	end

	return nil, "too many files"
end

local function read_archive(handle, inspect)
	local archive, err = gmaparse.Parser(handle)

	if not archive then
		return nil, err
	end

	local ok, reason = archive:ParseHeader()

	if not ok then
		return nil, reason
	end

	local entries, list_error = list_files(archive)

	if not entries then
		return nil, list_error
	end

	return inspect(archive, entries)
end

local function with_archive(path, inspect, supplied)
	local handle = supplied or file.Open(path, "rb", "MOD")

	if not handle then
		return nil, "file"
	end

	local position = handle:Tell()
	local ok, result, detail = pcall(read_archive, handle, inspect)

	if supplied then
		handle:Seek(position)
	else
		handle:Close()
	end

	if not ok then
		outfitter.dbgn(2, "Archive inspection failed", path, result)

		return nil, "gma-parse"
	end

	return result, detail
end

local function check_archive(archive, entries)
	local handle = archive:GetFile()

	for _, entry in ipairs(entries) do
		local path = string.lower(string.Trim(entry.Name))
		path = string.gsub(path, "\\", "/")
		path = string.gsub(path, "/+", "/")
		path = string.gsub(path, "/%./", "/")

		if string.find(path, "lua/includes/", 1, true) then
			return nil, "includes"
		end

		if string.sub(path, -4) == ".vtf" then
			if not archive:SeekToFileOffset(entry) then
				return nil, "seekfail"
			end

			local header = handle:Read(20)

			if entry.Size < 20 or not header or #header < 20 then
				return nil, "invalid vtf"
			end

			local w1, w2, h1, h2 = string.byte(header, 17, 20)

			if w1 + w2 * 256 > 4096 or h1 + h2 * 256 > 4096 then
				return nil, "oversize vtf"
			end
		end
	end

	return true, archive.name
end

function outfitter.GMABlacklist(path)
	local ok, detail = with_archive(path, check_archive)

	if detail == "file" and outfitter.IsUGCFilePath(path) then
		return true
	end

	return ok, detail
end

local function paths_only(_, entries)
	local paths = {}

	for index, entry in ipairs(entries) do
		paths[index] = entry.Name
	end

	return paths
end

function outfitter.GMAFiles(path, handle)
	return with_archive(path, paths_only, handle)
end

function outfitter.AlreadyMounted(path, handle)
	if mounted[path] then
		return mounted[path]
	end

	local paths, err = outfitter.GMAFiles(path, handle)

	if not paths then
		return nil, err
	end

	if #paths == 0 then
		return nil, "empty"
	end

	for _, name in ipairs(paths) do
		if not file.Exists(name, "workshop") then
			return false, name
		end
	end

	mounted[path] = paths

	return paths
end

function outfitter.MountGMA(path, mode)
	if mode ~= "force" then
		local paths = outfitter.AlreadyMounted(path)

		if paths then
			return true, paths
		end
	end

	local ok, files = game.MountGMA(path)

	if ok then
		mounted[path] = files
	end

	return ok, files
end

function outfitter.MountWS(path)
	if outfitter.DidCrash("mountws", path) then
		return nil, "crashed"
	end

	local started = SysTime()
	outfitter.CRITICAL("mountws", path)
	local success, ok, files = pcall(outfitter.MountGMA, path)
	outfitter.CRITICAL(false)

	if not success then
		return nil, ok
	end

	return ok, files, SysTime() - started
end

outfitter.coMountWS = outfitter.co.cached_worker(function(path)
	outfitter.UIMounting(true)
	outfitter.co.sleep(0.3)
	local ok, files, elapsed = outfitter.MountWS(path)
	outfitter.UIMounting(false)
	outfitter.co.sleep(math.Clamp((elapsed or 0) * 2.4, 0.2, 2))

	return ok, files
end)

function outfitter.RebuildNoLua(handle, id, can_yield)
	local pending = 0

	local function collect(size)
		pending = pending + (tonumber(size) or 0)

		if isnumber(size) and pending < 8388608 then
			return
		end

		pending = 0
		collectgarbage("step", 1000)

		if can_yield then
			outfitter.co.waittick()
		end
	end

	handle:Seek(0)
	local ok, path, err = pcall(outfitter.gma.rebuild_nolua, handle, id, false, collect)

	if not ok then
		return nil, path
	end

	return path, err
end

outfitter.gma.rebuild_nolua_cache_purge()

local categories = {
	{ "arms", "/c_arms", "/c_hands", "arms.", "hands." },
	{ "viewmodel", "/c_" },
	{ "worldmodel", "/w_" },
	{ "animation", "_animation", "_anims_" },
	{ "prop", "/weapons/", "/prop_", "/props_" },
}

function outfitter.CategorizeBadModelPath(path)
	for _, group in ipairs(categories) do
		for i = 2, #group do
			if string.find(path, group[i], 1, true) then
				return group[1]
			end
		end
	end
end

local function index_models(entries)
	local models, vertices, companions, physics = {}, {}, {}, {}

	for _, entry in ipairs(entries) do
		local path = string.lower(entry.Name)
		local extension = string.sub(path, -4)
		local base = string.sub(path, 1, -5)

		if extension == ".mdl" then
			models[#models + 1] = entry
		elseif extension == ".vvd" then
			vertices[path] = entry.Offset or true
			companions[base] = true
		elseif extension == ".vtx" then
			companions[base] = true
		elseif extension == ".phy" then
			physics[base] = entry.Offset and { entry.Offset, entry.Size } or true
		end
	end

	return models, vertices, companions, physics
end

function outfitter.GMAParseModels(archive)
	local entries, err = list_files(archive)

	if not entries then
		return nil, err
	end

	return index_models(entries)
end

function outfitter.FileListParseModels(files)
	local entries = {}

	for i, path in ipairs(files) do
		entries[i] = { Name = path, path = path, nogma = true }
	end

	return index_models(entries)
end

function outfitter.CheckPHY(archive, physics, base)
	local data = physics[string.lower(base)]

	if not istable(data) then
		return true
	end

	if not archive:SeekToFileOffset(data[1]) then
		return nil, "seekfail"
	end

	return true
end

function outfitter.CheckVVD(archive, vertices, base)
	local path = string.lower(base) .. ".vvd"
	local offset = vertices[path]

	if not offset then
		return false, "missing"
	end

	if archive and not archive:SeekToFileOffset(offset) then
		return nil, "seekfail"
	end

	local ok, err = outfitter.ValidateVVDVerts(archive and archive:GetFile() or path)

	if not ok and err ~= "file missing" and not outfitter.IsUnsafe() and outfitter.DrawingDecals() then
		return false, err
	end

	return true
end

local function inspect_models(archive, entries)
	local models, vertices, _, physics = index_models(entries)
	local list = {}
	local extra = { playermodels = {}, hands = {}, potential = {}, discards = {} }

	for _, entry in ipairs(models) do
		local path = entry.Name
		local base = string.lower(string.sub(path, 1, -5))
		entry.category = outfitter.CategorizeBadModelPath(string.lower(path))

		if archive and not archive:SeekToFileOffset(entry) then
			return nil, "seekfail"
		end

		local handle = archive and archive:GetFile() or file.Open(path, "rb", "GAME")
		local playable, hands

		if handle then
			local ok
			ok, playable, hands, entry.error_player, entry.error_hands = pcall(outfitter.InspectOutfitModel, handle, entry.Size, physics[base])

			if not ok then
				outfitter.dbgn(2, "Invalid model", path, playable)
				playable = false
				entry.discard = "MDLIsPlayermodel"
			end

			if not archive then
				handle:Close()
			end
		else
			entry.discard = "MDLIsPlayermodel"
		end

		if archive and physics[base] then
			entry.phy_ok = outfitter.CheckPHY(archive, physics, base)

			if not entry.phy_ok then
				entry.discard = "phy"
			end
		end

		entry.vvd_ok, entry.error_vvd = outfitter.CheckVVD(archive, vertices, base)

		if not entry.vvd_ok then
			entry.discard = "vvd"
		end

		if entry.discard then
			extra.discards[path] = entry
		elseif playable then
			extra.playermodels[path] = entry
			list[#list + 1] = entry
		elseif hands then
			extra.hands[path] = entry
		elseif entry.category or entry.error_player == "nobones" then
			entry.discard = true
			extra.discards[path] = entry
		elseif outfitter.IsUnsafe() then
			extra.playermodels[path] = entry
			list[#list + 1] = entry
		else
			extra.potential[path] = entry
		end
	end

	return list, extra
end

function outfitter.GetGMAFiles(path)
	local ok, files = outfitter.MountWS(path)

	if ok then
		return files
	end

	return nil, files
end

function outfitter.GMAPlayerModels(path)
	local models, detail = with_archive(path, inspect_models)

	if detail ~= "file" or not outfitter.IsUGCFilePath(path) then
		return models, detail
	end

	-- Absolute Workshop paths can only be read during the Steam callback.
	local files, err = outfitter.GetGMAFiles(path)

	if not files then
		return nil, err
	end

	local entries = {}

	for i, name in ipairs(files) do
		entries[i] = { Name = name, nogma = true }
	end

	return inspect_models(nil, entries)
end
