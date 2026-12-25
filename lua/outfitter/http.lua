module("outfitter", package.seeall)

local outfitter_disable_decompress_helper =
	CreateClientConVar("outfitter_disable_decompress_helper", "1", true, false, "Disable external decompression helper")
if not outfitter_disable_decompress_helper:GetBool() then
	file.Write("decomp_in_steamworks.dat", "INIT")
end

function HasDecompressHelper()
	if outfitter_disable_decompress_helper:GetBool() then
		return false
	end

	return os.time() - (file.Time("of_dchelper.dat", "DATA") or 0) < 120
end

function _coDecompressExt(path)
	if not HasDecompressHelper() then
		return nil, "no helper"
	end

	if not path then
		return nil, "invalid parameter"
	end
	dbgn(2, "coDecompressExt", path)

	local done, wait = co.newcb()
	http.Post("http://localhost:27099/decompress", { file = path }, function(_, _, _, code)
		done(code == 200)
	end, function()
		done(false)
	end)

	if not wait() then
		return nil, "decompress"
	end

	local result_path = path .. ".decompressed"
	local ex = file.Exists(result_path, "GAME")

	if not ex then
		dbge("coDecompress", "File not found", path, "->", result_path)

		return nil, "missing decompress"
	end

	return result_path
end

function coDecompress(path)
	if not path then
		return nil, "invalid parameter"
	end

	if IsUGCFilePath(path) then
		return nil, "new workshop file"
	end

	dbgn(2, "coDecompress", path)

	local size, err = LZMASize(path)

	if not size then
		dbge("coDecompress", "LZMA header", path, err)

		return nil, err == "lzma-nosize" and err or "decompress"
	end

	local external = _coDecompressExt(path)

	if external and file.Size(external, "GAME") == size then
		return external
	end

	-- The input is relative to garrysmod, the output to garrysmod/data.
	local safe_path = string.gsub(string.gsub(path, "^data/", ""), "%.cache$", ".dat")

	if "data/" .. safe_path == path then
		safe_path = safe_path .. ".d.dat"
	end

	-- Also unpack again if an earlier attempt was cut short
	if file.Size(safe_path, "DATA") ~= size then
		file.CreateDir(string.GetPathFromFilename(safe_path))

		-- Both the packed and the unpacked addon have to fit in Lua memory at once
		dbgn(2, "coDecompress", "finished collecting 1", coMinimizeGarbage())

		do
			local data = file.Read(path, "GAME")

			if not data then
				return nil, "read"
			end

			co.sleep(0.3)
			local unpacked = util.Decompress(data, size)

			if not unpacked or #unpacked ~= size then
				return nil, "decompress"
			end

			file.Write(safe_path, unpacked)
		end

		co.sleep(0.3)

		dbgn(2, "coDecompress", "finished collecting 2", coMinimizeGarbage())

		if file.Size(safe_path, "DATA") ~= size then
			return nil, "decompress"
		end

		co.sleep(0.2)
	end

	return "data/" .. safe_path
end

local COMPRESSED_DIR = "outfitter_compressed"

-- Makes a compressed copy of a .gma, which coFetchGMA unpacks after downloading.
-- path is relative to garrysmod/, name is what to call the copy.
-- The copy is also named .gma: file.Write doesn't allow .lzma, and Outfitter looks at the contents anyway.
---@return string|nil path relative to garrysmod/, or nil and an error code
---@return number|string original size or error code
---@return number|nil compressed size
function coCompressGMA(path, name)
	local f = file.Open(path, "rb", "GAME")

	if not f then
		return nil, "file"
	end

	local size, ident = f:Size(), f:Read(4)
	f:Close()

	if ident ~= "GMAD" then
		return nil, LZMASize(path) and "compressed" or "notgma"
	end

	local out_path = COMPRESSED_DIR .. "/" .. name .. ".gma"

	if string.lower("data/" .. out_path) == string.lower(path) then
		return nil, "filewrite"
	end

	-- Same as in coDecompress: make room for both copies
	dbgn(2, "coCompressGMA", "finished collecting 1", coMinimizeGarbage())

	local compressed_size
	do
		local data = file.Read(path, "GAME")

		if not data or #data ~= size then
			return nil, "file"
		end

		co.sleep(0.3)
		local compressed = util.Compress(data)

		if not compressed or compressed == "" then
			return nil, "compress"
		end

		compressed_size = #compressed
		file.CreateDir(COMPRESSED_DIR)
		file.Write(out_path, compressed)
	end

	co.sleep(0.3)

	dbgn(2, "coCompressGMA", "finished collecting 2", coMinimizeGarbage())

	if file.Size(out_path, "DATA") ~= compressed_size then
		return nil, "filewrite"
	end

	return "data/" .. out_path, size, compressed_size
end

local function request(url, method)
	local done, wait = co.newcb()
	local started = HTTP({
		url = url,
		method = method,
		success = function(code, body, headers)
			done(body or "", headers or {}, code)
		end,
		failed = function(reason)
			done(nil, reason)
		end,
	})

	if started == false then
		return nil, "download"
	end

	return wait()
end

local function over_limit(size)
	local limit = OutfitMaxSize()

	return size > 1073741824 or (limit > 0 and size > limit)
end

local function download(url)
	local _, headers, code = request(url, "HEAD")

	if code == 404 then
		return nil, "not found"
	end

	-- Some hosts do not implement HEAD. Always verify the actual GET as well.
	if code == 200 and over_limit(tonumber(headers["Content-Length"] or headers["content-length"]) or 0) then
		return nil, "oversize"
	end

	local data, detail, status = request(url, "GET")

	if not data then
		return nil, detail or "download"
	end

	if status ~= 200 then
		return nil, status == 404 and "not found" or "http error"
	end

	if over_limit(#data) then
		return nil, "oversize"
	end

	local digest = util.SHA1(data)
	local name = "cache/httpgma/" .. digest .. ".dat"
	file.CreateDir("cache/httpgma")
	file.Write(name, data)

	if file.Size(name, "DATA") ~= #data then
		return nil, "filewrite"
	end

	return "data/" .. name, digest
end

function URLFilename(url)
	return string.match(string.gsub(url, "[?#].*$", ""), "([^/]+)$")
end

local fetch, downloads = co.cached_worker(function(url)
	local id = URLFilename(url) or "httpgma:" .. util.CRC(url)
	SetUIFetching(id, true, nil, true)
	local original, digest = download(MakeURLDownloadable(url))
	SetUIFetching(id, false, not original and digest or nil, true)

	if not original then
		return nil, digest
	end

	local path = original
	local ok, title = GMABlacklist(path)

	if not ok and title == "notgma" then
		local size, reason = LZMASize(path)

		if not size then
			return nil, reason == "notlzma" and "notgma" or reason
		end

		if over_limit(size) then
			return nil, "oversize"
		end

		path, reason = coDecompress(path)

		if not path then
			return nil, reason
		end

		ok, title = GMABlacklist(path)
	end

	if not ok then
		return nil, title
	end

	if IsTitleNSFW(title or "") then
		return nil, "blocked title"
	end

	if ShouldStripLuaFromDownloads() then
		local handle = file.Open(path, "rb", "MOD")

		if not handle then
			return nil, "file"
		end

		local rebuilt = RebuildNoLua(handle, string.sub(digest, 1, 32), true)
		handle:Close()

		if not rebuilt then
			return nil, "gmarebuild"
		end

		if isstring(rebuilt) then
			path = rebuilt
		end
	end

	local models, extra = GMAPlayerModels(path)

	if not models then
		return nil, extra or "mdlparse"
	end

	return { path = path, downloaded_path = original, sha1 = digest, title = title, models = models, extra = extra }
end)

function coFetchGMA(url)
	local data, err = fetch(url)

	if data and IsTitleNSFW(data.title or "") then
		return nil, "blocked title"
	end

	return data, err
end

function GetDownloadedHTTPGMA(url)
	local result = downloads[url]

	return result and result[1].downloaded_path
end

function NeedHTTPGMA(url, client, model)
	if co.make(url, client, model) then
		return
	end

	return MountOutfit(url, client, model)
end
