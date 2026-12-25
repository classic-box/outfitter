local outfitter_disable_decompress_helper = CreateClientConVar("outfitter_disable_decompress_helper", "1", true, false, outfitter.L("outfitter_help_decompress"))

if not outfitter_disable_decompress_helper:GetBool() then
	file.Write("decomp_in_steamworks.dat", "INIT")
end

function outfitter.HasDecompressHelper()
	if outfitter_disable_decompress_helper:GetBool() then
		return false
	end

	return os.time() - (file.Time("of_dchelper.dat", "DATA") or 0) < 120
end

function outfitter._coDecompressExt(path)
	if not outfitter.HasDecompressHelper() then
		return nil, "no helper"
	end

	if not path then
		return nil, "invalid parameter"
	end
	outfitter.dbgn(2, "coDecompressExt", path)

	local done, wait = outfitter.co.newcb()
	http.Post("http://localhost:27099/decompress", { file = path }, function(_, _, _, code)
		done(code == 200)
	end, function()
		done(false)
	end)

	if not wait() then
		return nil, "decompress"
	end

	local result_path = path .. ".decompressed"
	local exists = file.Exists(result_path, "GAME")

	if not exists then
		outfitter.dbge("coDecompress", "File not found", path, "->", result_path)

		return nil, "missing decompress"
	end

	return result_path
end

function outfitter.coDecompress(path)
	if not path then
		return nil, "invalid parameter"
	end

	if outfitter.IsUGCFilePath(path) then
		return nil, "new workshop file"
	end

	outfitter.dbgn(2, "coDecompress", path)

	local size, err = outfitter.LZMASize(path)

	if not size then
		outfitter.dbge("coDecompress", "LZMA header", path, err)

		return nil, err == "lzma-nosize" and err or "decompress"
	end

	local external = outfitter._coDecompressExt(path)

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
		outfitter.coMinimizeGarbage()
		outfitter.dbgn(2, "coDecompress", "finished collecting 1")

		do
			local data = file.Read(path, "GAME")

			if not data then
				return nil, "read"
			end

			outfitter.co.sleep(0.3)
			local unpacked = util.Decompress(data, size)

			if not unpacked or #unpacked ~= size then
				return nil, "decompress"
			end

			file.Write(safe_path, unpacked)
		end

		outfitter.co.sleep(0.3)

		outfitter.coMinimizeGarbage()
		outfitter.dbgn(2, "coDecompress", "finished collecting 2")

		if file.Size(safe_path, "DATA") ~= size then
			return nil, "decompress"
		end

		outfitter.co.sleep(0.2)
	end

	return "data/" .. safe_path
end

local COMPRESSED_DIR = "outfitter_compressed"

-- file.Write rejects .lzma files. Keep the .gma suffix and detect compression from the header.
---@return string|nil path relative to garrysmod/, or nil and an error code
---@return number|string original size or error code
---@return number|nil compressed size
function outfitter.coCompressGMA(path, name)
	local handle = file.Open(path, "rb", "GAME")

	if not handle then
		return nil, "file"
	end

	local size, signature = handle:Size(), handle:Read(4)
	handle:Close()

	if signature ~= "GMAD" then
		return nil, outfitter.LZMASize(path) and "compressed" or "notgma"
	end

	local output_path = COMPRESSED_DIR .. "/" .. name .. ".gma"

	if string.lower("data/" .. output_path) == string.lower(path) then
		return nil, "filewrite"
	end

	-- Leave room for both the original and the compressed copy.
	outfitter.coMinimizeGarbage()
	outfitter.dbgn(2, "coCompressGMA", "finished collecting 1")

	local compressed_size

	do
		local data = file.Read(path, "GAME")

		if not data or #data ~= size then
			return nil, "file"
		end

		outfitter.co.sleep(0.3)
		local compressed = util.Compress(data)

		if not compressed or compressed == "" then
			return nil, "compress"
		end

		compressed_size = #compressed
		file.CreateDir(COMPRESSED_DIR)
		file.Write(output_path, compressed)
	end

	outfitter.co.sleep(0.3)

	outfitter.coMinimizeGarbage()
	outfitter.dbgn(2, "coCompressGMA", "finished collecting 2")

	if file.Size(output_path, "DATA") ~= compressed_size then
		return nil, "filewrite"
	end

	return "data/" .. output_path, size, compressed_size
end

local function request(url, method)
	local done, wait = outfitter.co.newcb()
	local started = HTTP({
		url = url,
		method = method,

		success = function(code, body, headers)
			done(body or "", headers or {}, code)
		end,

		failed = function()
			done(nil, "http error")
		end,
	})

	if started == false then
		return nil, "http error"
	end

	return wait()
end

local function over_limit(size)
	local limit = outfitter.OutfitMaxSize()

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

function outfitter.URLFilename(url)
	return string.match(string.gsub(url, "[?#].*$", ""), "([^/]+)$")
end

local fetch, downloads = outfitter.co.cached_worker(function(url)
	local id = outfitter.URLFilename(url) or "httpgma:" .. util.CRC(url)
	outfitter.SetUIFetching(id, true, nil, true)
	local original, digest = download(outfitter.MakeURLDownloadable(url))
	outfitter.SetUIFetching(id, false, not original and digest or nil, true)

	if not original then
		return nil, digest
	end

	local path = original
	local ok, title = outfitter.GMABlacklist(path)

	if not ok and title == "notgma" then
		local size, reason = outfitter.LZMASize(path)

		if not size then
			return nil, reason == "notlzma" and "notgma" or reason
		end

		if over_limit(size) then
			return nil, "oversize"
		end

		path, reason = outfitter.coDecompress(path)

		if not path then
			return nil, reason
		end

		ok, title = outfitter.GMABlacklist(path)
	end

	if not ok then
		return nil, title
	end

	if outfitter.IsTitleNSFW(title or "") then
		return nil, "blocked title"
	end

	if outfitter.ShouldStripLuaFromDownloads() then
		local handle = file.Open(path, "rb", "MOD")

		if not handle then
			return nil, "file"
		end

		local rebuilt = outfitter.RebuildNoLua(handle, string.sub(digest, 1, 32), true)
		handle:Close()

		if not rebuilt then
			return nil, "gmarebuild"
		end

		if isstring(rebuilt) then
			path = rebuilt
		end
	end

	local models, extra = outfitter.GMAPlayerModels(path)

	if not models then
		return nil, extra or "mdlparse"
	end

	return { path = path, downloaded_path = original, sha1 = digest, title = title, models = models, extra = extra }
end)

function outfitter.coFetchGMA(url)
	local data, err = fetch(url)

	if data and outfitter.IsTitleNSFW(data.title or "") then
		return nil, "blocked title"
	end

	return data, err
end

function outfitter.GetDownloadedHTTPGMA(url)
	local result = downloads[url]

	return result and result[1].downloaded_path
end

function outfitter.NeedHTTPGMA(url, client, model)
	if outfitter.co.make(outfitter.NeedHTTPGMA, url, client, model) then
		return
	end

	return outfitter.MountOutfit(url, client, model)
end
