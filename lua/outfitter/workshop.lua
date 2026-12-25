module("outfitter", package.seeall)

-- Requested models that were not accepted as player models. Not enforced (they still get
-- mounted and set), only remembered so outfitter_status / outfitter_dump can say why.
-- [download_info][mdl] = GMAPlayerModels entry, or false when the addon doesn't have it.
_rejected_requests = rawget(_M, "_rejected_requests") or {}

function RecordRejectedRequest(download_info, model, entry)
	if not download_info or not model then
		return
	end

	download_info = tostring(download_info)
	_rejected_requests[download_info] = _rejected_requests[download_info] or {}
	_rejected_requests[download_info][model] = entry or false
end

function GetRejectedRequest(download_info, model)
	local t = download_info and _rejected_requests[tostring(download_info)]

	if not t then
		return nil
	end

	return t[model]
end

local lookup, cache = co.cached_worker(function(id)
	local done, wait = co.newcb()
	steamworks.FileInfo(id, done)

	return wait()
end)

_ws_cache = cache

function co_steamworks_FileInfo(id)
	if not tonumber(id) then
		return
	end

	return lookup(tostring(id))
end

local function download_once(id)
	local done, wait = co.newcb()
	local finished = false
	local timer_name = "outfitter_download_" .. id

	timer.Create(timer_name, 180, 1, function()
		if not finished then
			finished = true
			UIWarnDownloadFailures(id)
			done(nil, "download")
		end
	end)

	steamworks.DownloadUGC(id, function(path, handle)
		if finished then
			return
		end

		finished = true
		timer.Remove(timer_name)

		SafeRunHook("OutfitterDownloadUGCResult", id, path, handle)

		if not path then
			return done(nil, "download")
		end

		if not IsUGCFilePath(path) and file.Size(path, "MOD") <= 512 then
			return done(nil, "file-corrupt")
		end

		-- Steam closes its handle when this callback returns. Never yield while using it.
		if handle and ShouldStripLuaFromDownloads() then
			local rebuilt, err = RebuildNoLua(handle, id, false)

			if not rebuilt then
				dbg("Workshop rebuild failed", id, err)

				return done(nil, "gmarebuild")
			end

			if isstring(rebuilt) then
				path = rebuilt
			end
		elseif handle then
			pcall(AlreadyMounted, path, handle)
		end

		done(path)
	end)

	return wait()
end

DownloadUGC = co.worker(function(id)
	for attempt = 1, 5 do
		local path, reason = download_once(id)

		if path or reason ~= "download" or attempt == 5 then
			return path, reason
		end

		co.sleep(1 + math.random() * 3)
	end
end)

local fetched = {}
local last_error, last_id

function ResetWS(id)
	id = tostring(id)
	fetched[id] = nil
	cache[id] = nil
	_load_info_history[id] = nil
	_rejected_requests[id] = nil
end

function GetLastMountErr(id)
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

	if IsParanoidMode() and os.time() - (info.created or 0) < 604800 then
		return "new_addon"
	end

	if IsAddonNSFWBlocked(info, id) then
		return "blocked title"
	end

	if info.error and info.error ~= "" then
		return "fileinfo: " .. tostring(info.error)
	end

	local size = tonumber(info.size) or 0
	local limit = OutfitMaxSize()

	if size <= 0 then
		return "undownloadable"
	end

	if not skip_size and limit > 0 and size > limit + 1048576 and not IsTemporarilyAllowed(id) then
		return "oversize"
	end
end

local fetch = co.worker(function(id, skip_size)
	local info = co_steamworks_FileInfo(id)
	local reason = check_item(info, id, skip_size)

	if reason then
		return nil, reason
	end

	if fetched[id] then
		return fetched[id]
	end

	local path, err = DownloadUGC(id)

	if path then
		fetched[id] = path
	end

	return path, err
end)

function coFetchWS(id, skip_size)
	id = tostring(id)

	if not string.match(id, "^%d+$") then
		return nil, "fileinfo"
	end

	local path, err = fetch(id, skip_size)

	if not path then
		last_error, last_id = err, id
	end

	_load_info_history[id] = { state = path and "ready" or "error", error = err, time = SysTime() }

	return path, err
end

function FetchWS(id, callback)
	if co.make(id, callback) then
		return
	end
	callback(coFetchWS(id))
end

-- Selection, autowear and remote players all inspect the same archive.
function FetchOutfit(source)
	if IsHTTPURL(source) then
		return coFetchGMA(source)
	end

	SetUIFetching(source, true)
	local path, err = coFetchWS(source)
	SetUIFetching(source, false, err)

	if not path then
		return nil, err
	end

	local allowed, reason = GMABlacklist(path)

	if not allowed and reason == "notgma" and TestLZMA(path) then
		path, err = coDecompress(path)

		if not path then
			return nil, err
		end

		allowed, reason = GMABlacklist(path)
	end

	if not allowed then
		return nil, reason
	end

	local models, extra = GMAPlayerModels(path)

	if not models then
		return nil, extra or "mdlparse"
	end

	return { path = path, models = models, extra = extra }
end

function MountOutfit(source, client, model, manifest)
	local outfit, err = FetchOutfit(source)

	if not outfit then
		return nil, err
	end

	if not outfit.models[1] then
		return nil, "nomdls"
	end

	local extra = outfit.extra

	if model and not extra.playermodels[model] and not extra.hands[model] then
		RecordRejectedRequest(source, model, extra.potential[model] or extra.discards[model])
	end

	if tonumber(source) and ShouldMountChildren() then
		local success, failure, detail = coMountWSChildren(source, manifest)

		if not success then
			coUIDependencyFailureMsg(client, source, failure, detail)
		end
	end

	local ok, reason = coMountWS(outfit.path)

	if not ok then
		return nil, reason or "mount"
	end

	return true
end

function NeedWS(id, client, model, manifest)
	if co.make(id, client, model, manifest) then
		return
	end

	return MountOutfit(id, client, model, manifest)
end
