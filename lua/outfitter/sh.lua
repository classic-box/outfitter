module("outfitter", package.seeall)

local outfitter_sv_distance = CreateConVar("outfitter_sv_distance", "1", { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY })

function ServerSuggestDistance()
	return outfitter_sv_distance:GetBool()
end

function IsHTTPURL(url)
	return isstring(url) and string.find(url, "^https?://[^/%s]+/[^%s]*$") ~= nil
end

function UrlToWorkshopID(url, allow_number)
	if not isstring(url) then
		return
	end

	local text = string.Trim(url)

	if allow_number and string.match(text, "^%d+$") and tonumber(text) > 1337 then
		return tonumber(text)
	end

	local path = string.match(text, "^https?://steamcommunity%.com/(.+)$")

	if path and (string.match(path, "^sharedfiles/filedetails/?%?") or string.match(path, "^workshop/filedetails/?%?")) then
		return string.match(path, "[?&]id=(%d+)")
	end
end

function HasMDL(model)
	model = string.gsub(model, "%.mdl$", "")

	return file.Exists(model .. ".mdl", "GAME")
end

local DEPENDENCY_MANIFEST_VERSION = 1
MAX_DEPENDENCY_COUNT = 64

function NormalizeDependencyManifest(manifest)
	if manifest == nil then
		return nil
	end

	if not istable(manifest) or tonumber(manifest.version) ~= DEPENDENCY_MANIFEST_VERSION or not istable(manifest.dependencies) then
		return nil, "invalid dependency manifest"
	end

	local dependencies = {}
	local seen = {}

	for k, id in next, manifest.dependencies do
		if not isnumber(k) or k < 1 or k % 1 ~= 0 then
			return nil, "invalid dependency manifest"
		end

		if not (isstring(id) or isnumber(id)) or not string.match(tostring(id), "^%d+$") or tonumber(id) <= 0 then
			return nil, "invalid dependency id"
		end

		id = tostring(id)

		if not seen[id] then
			seen[id] = true
			dependencies[#dependencies + 1] = id

			if #dependencies > MAX_DEPENDENCY_COUNT then
				return nil, "dependency count"
			end
		end
	end

	table.sort(dependencies, function(a, b)
		if #a ~= #b then
			return #a < #b
		end

		return a < b
	end)

	return {
		version = DEPENDENCY_MANIFEST_VERSION,
		dependencies = dependencies,
	}
end

function MakeDependencyManifest(dependencies)
	return NormalizeDependencyManifest({
		version = DEPENDENCY_MANIFEST_VERSION,
		dependencies = dependencies or {},
	})
end

function DependencyManifestID(manifest)
	if not manifest then
		return ""
	end

	local normalized = NormalizeDependencyManifest(manifest)

	if not normalized then
		return "invalid"
	end

	local parts = { tostring(normalized.version), ":" }

	for _, id in next, normalized.dependencies do
		parts[#parts + 1] = tostring(#id)
		parts[#parts + 1] = ":"
		parts[#parts + 1] = id
	end

	return table.concat(parts)
end

local function valid_source(source)
	if not isstring(source) and not isnumber(source) then
		return false
	end

	local value = tostring(source)

	return IsHTTPURL(value) or (string.match(value, "^%d+$") ~= nil and tonumber(value) > 0)
end

function SanityCheckNData(model, source, manifest)
	if not isstring(model) or #model > 4096 or not string.match(string.lower(model), "%.mdl$") then
		return false
	end

	if string.find(model, "  ", 1, true) or string.find(model, "..", 1, true) or string.find(model, "%c") then
		return false
	end

	if not valid_source(source) or (manifest and not tonumber(source)) then
		return false
	end
end

function findpl(user_id)
	for _, client in player.Iterator() do
		if client:UserID() == user_id then
			return client
		end
	end
end

-- Keep the positional JSON payload compatible with existing servers and PAC3.
function EncodeOutfitterPayload(model, source, manifest)
	if SanityCheckNData(model, source, manifest) == false then
		return nil, "invalid"
	end

	local normalized, err = NormalizeDependencyManifest(manifest)

	if err then
		return nil, err
	end

	local encoded = util.TableToJSON({ model, tostring(source), normalized })

	if not encoded or #encoded > 4096 then
		return nil, "payload length"
	end

	return encoded
end

function DecodeOutfitterPayload(encoded)
	if not isstring(encoded) or #encoded == 0 or #encoded > 4096 then
		return nil, "payload length"
	end

	local data = util.JSONToTable(encoded)

	if not istable(data) then
		return nil, "json parsing failed"
	end

	local model, source = data[1], data[2]
	local manifest, err = NormalizeDependencyManifest(data[3])

	if err then
		return nil, err
	end

	if SanityCheckNData(model, source, manifest) == false then
		return nil, "invalid"
	end

	return model, tostring(source), manifest
end

EncodeOW = EncodeOutfitterPayload
DecodeOW = DecodeOutfitterPayload

local Player = FindMetaTable("Player")

function Player.OutfitDependencyManifest(client)
	return client.outfitter_dependency_manifest
end

function Player.OutfitHash(client)
	return client.outfitter_latest
end

function Player.OutfitUpdateHash(client)
	local model, source, skin, groups, manifest = client:OutfitInfo()

	if not model then
		client.outfitter_latest = nil

		return
	end

	client.outfitter_latest = table.concat({ model, tostring(source), tostring(skin), tostring(groups), DependencyManifestID(manifest) }, "|")

	return client.outfitter_latest
end

function Player.OutfitCheckHash(client, nhash)
	local cur = client:OutfitHash()
	cur = cur or false
	nhash = nhash or false

	return cur == nhash
end

function Player.OutfitInfo(client)
	return client.outfitter_mdl,
		client.outfitter_download_path,
		client.outfitter_skin,
		client.outfitter_bodygroups,
		client.outfitter_dependency_manifest
end

function Player.OutfitSetInfo(client, model, download_path, skin, bodygroups, dependency_manifest)
	client.outfitter_mdl = model
	client.outfitter_download_path = download_path
	client.outfitter_skin = skin
	client.outfitter_bodygroups = bodygroups
	client.outfitter_dependency_manifest = NormalizeDependencyManifest(dependency_manifest)
	client:OutfitUpdateHash()
end

SuppressNWVar = "outfitter_suppress"

function Player.GetOutfitSuppress(client)
	local token = client:GetNW2String(SuppressNWVar, "")

	if token ~= "" then
		return true, token
	end

	return false
end

local function hook_result(ok, err, ...)
	if not ok then
		ErrorNoHalt(err .. "\n")

		return nil
	end

	return err, ...
end

function SafeRunHook(...)
	return hook_result(xpcall(hook.Run, debug.traceback, ...))
end

function MakeURLDownloadable(url)
	url = string.Trim(url)

	if _G.gurl and _G.gurl.make_downloadable then
		local result = _G.gurl.make_downloadable(url)

		if result then
			return result
		end
	end

	local host, path = string.match(url, "^https?://([^/]+)(/.*)$")

	if host == "dl.dropboxusercontent.com" then
		return "https://dl.dropboxusercontent.com" .. path
	elseif host == "www.dropbox.com" or host == "dl.dropbox.com" then
		if string.match(path, "^/s/") then
			return "https://dl.dropboxusercontent.com" .. string.gsub(path, "%?dl=[01]$", "")
		end
	elseif host == "drive.google.com" then
		local id = string.match(path, "^/file/d/([%w_%-]+)") or string.match(path, "^/open%?id=([%w_%-]+)")

		if id then
			return "https://drive.google.com/uc?export=download&id=" .. id
		end
	elseif host == "gitlab.com" then
		url = string.gsub(url, "/blob/", "/raw/", 1)
	elseif host == "onedrive.live.com" then
		url = string.gsub(url, "^https?://onedrive%.live%.com/redir%?", "https://onedrive.live.com/download?")
	elseif host == "pastebin.com" then
		url = string.gsub(url, "/(%w+)$", "/raw.php?i=%1")
	elseif host == "github.com" then
		url = string.gsub(url, "/blob/", "/raw/", 1)
	end

	return url
end
