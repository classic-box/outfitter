-- GMod only expands #keys that occupy the entire string. Resolve them before formatting.
function outfitter.L(key, ...)
	key = string.gsub(key, "^#", "")
	local phrase = language.GetPhrase(key)
	local count = select("#", ...)

	if count == 0 then
		return phrase
	end

	local args = { ... }

	for i = 1, count do
		local value = args[i]
		args[i] = type(value) == "number" and value or tostring(value)
	end

	if phrase ~= key then
		local ok, formatted = pcall(string.format, phrase, unpack(args, 1, count))

		if ok then
			return formatted
		end
	end

	-- Keep the supplied values if the client has outdated translations.
	for i = 1, count do
		args[i] = tostring(args[i])
	end

	return phrase .. " " .. table.concat(args, " ", 1, count)
end

outfitter.Loc = outfitter.L

local size_units = {
	B = "outfitter_unit_bytes",
	Bytes = "outfitter_unit_bytes",
	KB = "outfitter_unit_kb",
	MB = "outfitter_unit_mb",
	GB = "outfitter_unit_gb",
}

function outfitter.NiceSize(bytes)
	local size = string.NiceSize(bytes)
	local value, unit = string.match(size, "^(.+) (%a+)$")
	local phrase = size_units[unit]

	if phrase then
		return value .. " " .. outfitter.L(phrase)
	end

	return size
end

local error_phrases = {
	-- Model and archive validation
	maxverts = "outfitter_err_maxverts",
	nobones = "outfitter_err_nobones",
	noattachments = "outfitter_err_noattachments",
	attachments = "outfitter_reject_attachments",
	physics = "outfitter_reject_physics",
	["bad model version"] = "outfitter_reject_version",
	valid = "outfitter_reject_valid",
	arms = "outfitter_reject_arms",
	badinclude = "outfitter_reject_badinclude",
	hdr = "outfitter_reject_header",
	header = "outfitter_reject_header",
	size = "outfitter_reject_header",
	notmdl = "outfitter_reject_valid",
	["not vvd"] = "outfitter_err_vvd",
	["invalid vvd"] = "outfitter_err_vvd",
	["file missing"] = "outfitter_err_vvd",
	missing = "outfitter_err_vvd",
	["no model"] = "outfitter_whatmodel",
	["model not in addon"] = "outfitter_err_missing_model",
	["not downloaded"] = "outfitter_err_not_downloaded",
	["addon file not readable"] = "outfitter_err_file",
	["invalid file"] = "outfitter_err_file",
	["too many files"] = "outfitter_err_many_files",
	["too many required items"] = "outfitter_err_many_deps",
	["invalid vtf"] = "outfitter_err_vtf",
	["oversize vtf"] = "outfitter_err_bigtex",
	["4gbfile"] = "outfitter_err_oversize",
	bigsize = "outfitter_err_oversize",
	includes = "outfitter_err_includes",
	crash = "outfitter_err_crashed",
	crashed = "outfitter_err_crashed",
	empty = "outfitter_err_file_corrupt",
	eof = "outfitter_err_file_corrupt",
	crc = "outfitter_err_file_corrupt",
	nodata = "outfitter_err_file_corrupt",
	nofile = "outfitter_err_file",
	read = "outfitter_err_file",
	seekfail = "outfitter_err_file",
	newformat = "outfitter_err_format",
	mdlparse = "outfitter_err_mdl",
	nomdls = "outfitter_err_nomdlsfound",
	hook = "outfitter_err_canoutfit",

	-- Downloads and dependencies
	["invalid dependency"] = "outfitter_err_dep_invalid",
	["invalid dependency id"] = "outfitter_err_dep_invalid",
	["invalid dependency manifest"] = "outfitter_err_dep_invalid",
	["dependency manifest"] = "outfitter_err_dep_invalid",
	["dependency failed"] = "outfitter_err_dep_failed",
	["dependency count"] = "outfitter_err_many_deps",
	["not found"] = "outfitter_err_not_found",
	["http error"] = "outfitter_err_http",
	["invalid download_info"] = "outfitter_err_source",
	["invalid parameter"] = "outfitter_err_source",
	["missing decompress"] = "outfitter_err_file_missing",
	["no helper"] = "outfitter_err_decompress",
	["new workshop file"] = "outfitter_err_decompress",
	notlzma = "outfitter_err_decompress",
	fileinfo = "outfitter_err_fileinfo",
	filewrite = "outfitter_err_write",
	timeout = "outfitter_n_timeout",
	unavailable = "outfitter_err_unavailable",
	oversize = "outfitter_err_oversize",
	mdl = "outfitter_err_mdl",
	invalid = "outfitter_err_mdl",
	download = "outfitter_err_download",
	["file-corrupt"] = "outfitter_err_file_corrupt",
	["file-missing"] = "outfitter_err_file_missing",
	file = "outfitter_err_file",
	notgma = "outfitter_err_notgma",
	decompress = "outfitter_err_decompress",
	["lzma-nosize"] = "outfitter_err_lzma_nosize",
	["gma-parse"] = "outfitter_err_gma_parse",
	mount = "outfitter_err_mount",
	gmarebuild = "outfitter_err_gmarebuild",
	new_addon = "outfitter_err_new_addon",
	banned = "outfitter_err_banned",
	undownloadable = "outfitter_err_undownloadable",
	noplayer = "outfitter_err_noplayer",
	outdated = "outfitter_err_outdated",
	canoutfit = "outfitter_err_canoutfit",
	disabled = "outfitter_err_disabled",
	["http-manual"] = "outfitter_err_http_manual",
	["http-warning"] = "outfitter_err_http_manual",
	["http-friends"] = "outfitter_err_http_friends",
}

function outfitter.TranslateError(err)
	local phrase = error_phrases[err]

	if phrase then
		return outfitter.L(phrase)
	end

	return err
end

function outfitter.ExplainErrorCode(err, download_path)
	if err == "blocked title" then
		local cached = download_path and outfitter._ws_cache[tostring(download_path)]
		local info = cached and cached[1]
		local reason = istable(info) and outfitter.IsAddonNSFWBlocked(info, download_path)

		return reason or outfitter.L("outfitter_err_titlefilter")
	end

	if err == "http-untrusted" then
		return outfitter.L("outfitter_err_http_untrusted", outfitter.URLDomain(tostring(download_path)))
	end

	if err == "download" and outfitter.IsHTTPURL(download_path) then
		return outfitter.L("outfitter_err_http")
	end

	if isstring(err) then
		local reason = string.match(err, "^fileinfo: (.+)$")

		if reason then
			return outfitter.L("outfitter_err_fileinfo") .. " (" .. reason .. ")"
		end
	end

	return outfitter.TranslateError(err) or outfitter.L("outfitter_err_unknown")
end
