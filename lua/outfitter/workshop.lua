--[=[
-- Requested models that were not accepted as player models. Not enforced (they still get
-- mounted and set), only remembered so outfitter_status / outfitter_dump can say why.
-- [download_info][mdl] = GMAPlayerModels entry, or false when the addon doesn't have it.
outfitter._rejected_requests = outfitter._rejected_requests or {}

function outfitter.RecordRejectedRequest(download_info, model, entry)
	if not download_info or not model then
		return
	end

	download_info = tostring(download_info)
	outfitter._rejected_requests[download_info] = outfitter._rejected_requests[download_info] or {}
	outfitter._rejected_requests[download_info][model] = entry or false
end

function outfitter.GetRejectedRequest(download_info, model)
	local t = download_info and outfitter._rejected_requests[tostring(download_info)]

	if not t then
		return nil
	end

	return t[model]
end
]=]

local lookup, cache = outfitter.co.cached_worker(function(id)
	local done, wait = outfitter.co.newcb()
	steamworks.FileInfo(id, done)

	return wait()
end)

outfitter._ws_cache = cache

function outfitter.co_steamworks_FileInfo(id)
	if not tonumber(id) then
		return
	end

	return lookup(tostring(id))
end

local function download_once(id)
	local done, wait = outfitter.co.newcb()
	local finished = false
	local timer_name = "outfitter_download_" .. id

	timer.Create(timer_name, 180, 1, function()
		if not finished then
			finished = true
			outfitter.UIWarnDownloadFailures(id)
			done(nil, "download")
		end
	end)

	steamworks.DownloadUGC(id, function(path, handle)
		if finished then
			return
		end

		finished = true
		timer.Remove(timer_name)

		outfitter.SafeRunHook("OutfitterDownloadUGCResult", id, path, handle)

		if not path then
			return done(nil, "download")
		end

		if not outfitter.IsUGCFilePath(path) and file.Size(path, "MOD") <= 512 then
			return done(nil, "file-corrupt")
		end

		-- Steam closes its handle when this callback returns. Never yield while using it.
		if handle and outfitter.ShouldStripLuaFromDownloads() then
			local rebuilt = outfitter.RebuildNoLua(handle, id, false)

			if not rebuilt then
				outfitter.dbg("Workshop rebuild failed", id)

				return done(nil, "gmarebuild")
			end

			if isstring(rebuilt) then
				path = rebuilt
			end
		elseif handle then
			pcall(outfitter.AlreadyMounted, path, handle)
		end

		done(path)
	end)

	return wait()
end

outfitter.DownloadUGC = outfitter.co.worker(function(id)
	for attempt = 1, 5 do
		local path, reason = download_once(id)

		if path or reason ~= "download" or attempt == 5 then
			return path, reason
		end

		outfitter.co.sleep(1 + math.random() * 3)
	end
end)

local fetched = {}
local last_error, last_id

function outfitter.ResetWS(id)
	id = tostring(id)
	fetched[id] = nil
	cache[id] = nil
	outfitter._load_info_history[id] = nil

	if outfitter._rejected_requests then
		outfitter._rejected_requests[id] = nil
	end
end

function outfitter.GetLastMountErr(id)
	if id == nil or last_id == tostring(id) then
		return last_error
	end
end

local function check_item(info, id, skip_size)
	if not istable(info) or not info.title then
		return "fileinfo"
	end

	if info.banned then
		return "banned"
	end

	if outfitter.IsParanoidMode() and os.time() - (info.created or 0) < 604800 then
		return "new_addon"
	end

	if outfitter.IsAddonNSFWBlocked(info, id) then
		return "blocked title"
	end

	if info.error and info.error ~= "" then
		return "fileinfo: " .. tostring(info.error)
	end

	local size = tonumber(info.size) or 0
	local limit = outfitter.OutfitMaxSize()

	if size <= 0 then
		return "undownloadable"
	end

	if not skip_size and limit > 0 and size > limit + 1048576 and not outfitter.IsTemporarilyAllowed(id) then
		return "oversize"
	end
end

local fetch = outfitter.co.worker(function(id, skip_size)
	local info = outfitter.co_steamworks_FileInfo(id)
	local reason = check_item(info, id, skip_size)

	if reason then
		return nil, reason
	end

	if fetched[id] then
		return fetched[id]
	end

	local path, err = outfitter.DownloadUGC(id)

	if path then
		fetched[id] = path
	end

	return path, err
end)

function outfitter.coFetchWS(id, skip_size)
	id = tostring(id)

	if not string.match(id, "^%d+$") then
		return nil, "fileinfo"
	end

	local path, err = fetch(id, skip_size)

	if not path then
		last_error, last_id = err, id
	end

	outfitter._load_info_history[id] = { state = path and "ready" or "error", error = err, time = SysTime() }

	return path, err
end

function outfitter.FetchWS(id, callback)
	if outfitter.co.make(outfitter.FetchWS, id, callback) then
		return
	end

	callback(outfitter.coFetchWS(id))
end

-- Selection, autowear and remote players all inspect the same archive.
function outfitter.FetchOutfit(source)
	if outfitter.IsHTTPURL(source) then
		return outfitter.coFetchGMA(source)
	end

	outfitter.SetUIFetching(source, true)
	local path, err = outfitter.coFetchWS(source)
	outfitter.SetUIFetching(source, false, err)

	if not path then
		return nil, err
	end

	local allowed, reason = outfitter.GMABlacklist(path)

	if not allowed and reason == "notgma" and outfitter.TestLZMA(path) then
		path, err = outfitter.coDecompress(path)

		if not path then
			return nil, err
		end

		allowed, reason = outfitter.GMABlacklist(path)
	end

	if not allowed then
		return nil, reason
	end

	local models, extra = outfitter.GMAPlayerModels(path)

	if not models then
		return nil, extra or "mdlparse"
	end

	return { path = path, models = models, extra = extra }
end

function outfitter.MountOutfit(source, client, _, manifest)
	local outfit, err = outfitter.FetchOutfit(source)

	if not outfit then
		return nil, err
	end

	if not outfit.models[1] then
		return nil, "nomdls"
	end

	--[=[
	local model = _
	local extra = outfit.extra

	if model and not extra.playermodels[model] and not extra.hands[model] then
		outfitter.RecordRejectedRequest(source, model, extra.potential[model] or extra.discards[model])
	end
	]=]

	if tonumber(source) and outfitter.ShouldMountChildren() then
		local success, failure, detail = outfitter.coMountWSChildren(source, manifest)

		if not success then
			outfitter.coUIDependencyFailureMsg(client, source, failure, detail)
		end
	end

	local ok, reason = outfitter.coMountWS(outfit.path)

	if not ok then
		return nil, reason or "mount"
	end

	return true
end

function outfitter.NeedWS(id, client, model, manifest)
	if outfitter.co.make(outfitter.NeedWS, id, client, model, manifest) then
		return
	end

	return outfitter.MountOutfit(id, client, model, manifest)
end
