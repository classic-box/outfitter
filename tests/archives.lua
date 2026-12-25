local addon = outfitter
local Handle = { is_handle = true }
local files = {}

function file.Open(name, mode, realm)
	local key = realm == "DATA" and "data/" .. name or name

	if mode == "wb" then
		files[key] = ""
	end

	if files[key] then
		return setmetatable({ name = key, position = 0 }, { __index = Handle })
	end
end

function Handle:Tell()
	assert(not self.closed)

	return self.position
end

function Handle:Seek(offset)
	assert(not self.closed)
	self.position = offset
end

function Handle:Read(length)
	local start = self:Tell()
	local data = string.sub(files[self.name], start + 1, start + length)
	self:Seek(start + #data)

	return data
end

function Handle:Write(data)
	assert(not self.closed)
	files[self.name] = files[self.name] .. data
	self.position = self.position + #data
end

function Handle:Size()
	return #files[self.name]
end

function Handle:Close()
	assert(not self.closed)
	self.closed = true
end

local function u32(value)
	return string.char(value % 256, math.floor(value / 256) % 256, math.floor(value / 65536) % 256, math.floor(value / 16777216) % 256)
end

local function archive(entries)
	local listing = { "GMAD\3", string.rep("\0", 17), "test\0{}\0author\0", u32(1) }
	local contents = {}

	for index, entry in ipairs(entries) do
		listing[#listing + 1] = u32(index) .. entry[1] .. "\0" .. u32(#entry[2]) .. u32(0) .. u32(0)
		contents[index] = entry[2]
	end

	return table.concat(listing) .. u32(0) .. table.concat(contents)
end

local name = "fixture.gma"
files[name] = archive({ { "lua/includes/test.lua", "test" } })
assert(select(2, addon.GMABlacklist(name)) == "includes")
files[name] = archive({ { "materials/large.vtf", string.rep("\0", 16) .. u32(8192) } })
assert(select(2, addon.GMABlacklist(name)) == "oversize vtf")
files[name] = string.sub(files[name], 1, -2)
assert(not addon.GMABlacklist(name))
files[name] = archive({ { "models/test.mdl", "sample" }, { "lua/test.LUA", "ignored" }, { "models/test.vvd", "vertices" } })
assert(addon.GMABlacklist(name))
local source = file.Open(name, "rb")
local rebuilt = assert(addon.RebuildNoLua(source, "test", false))
source:Close()
assert(table.concat(addon.GMAFiles(rebuilt), ",") == "models/test.mdl,models/test.vvd")
local parser = assert(gmaparse.Parser(rebuilt))
assert(parser:ParseHeader())
local first = table.Copy(parser:EnumFiles())
local second = table.Copy(parser:EnumFiles())
assert(parser:EnumFiles() == false)
assert(parser:ReadEntry(first, true) == "sample")
assert(parser:ReadEntry(second, true) == "vertices")
parser:Close()

local function lzma_header(size)
	files[name] = "\93\0\0\128\0" .. size .. "x"

	return addon.LZMASize(name)
end

assert(lzma_header(u32(131072) .. u32(0)) == 131072)
assert(select(2, lzma_header(string.rep("\255", 8))) == "lzma-nosize")
assert(select(2, lzma_header(u32(536870913) .. u32(0))) == "oversize")
assert(select(2, lzma_header(u32(1) .. u32(1))) == "oversize")

-- Steam invalidates the handle as soon as the callback returns.
files[name] = archive({ { "models/test.mdl", "sample" }, { "lua/test.lua", "ignored" } })

for _, deferred in ipairs({ false, true }) do
	steamworks.DownloadUGC = function(_, callback)
		local function complete()
			local handle = file.Open(name, "rb")
			callback("/content/4000/123/test.gma", handle)
			handle:Close()
		end

		if deferred then
			timer.Simple(0, complete)
		else
			complete()
		end
	end

	local result
	addon.co(function()
		result = assert(addon.DownloadUGC("123"))
	end)
	timer.flush()
	assert(result and #addon.GMAFiles(result) == 1)
end

function Handle:ReadLong()
	local data = self:Read(4)

	if #data == 4 then
		local a, b, c, d = string.byte(data, 1, 4)

		return a + b * 256 + c * 65536 + d * 16777216
	end
end

-- An MDL with three bones and one shared player animation include.
local function set_word(data, offset, value)
	return string.sub(data, 1, offset) .. u32(value) .. string.sub(data, offset + 5)
end

local mdl = "IDST" .. u32(48) .. u32(0) .. "test" .. string.rep("\0", 380) .. u32(8) .. u32(8) .. "models/m_anm.mdl\0"
mdl = set_word(mdl, 76, #mdl)
mdl = set_word(mdl, 156, 3)
mdl = set_word(mdl, 336, 1)
mdl = set_word(mdl, 340, 396)

local vvd = "IDSV" .. u32(4) .. u32(0) .. u32(1) .. u32(500) .. string.rep("\0", 44)
local model = "models/test.mdl"
files[name] = archive({ { model, mdl }, { "models/test.vvd", vvd }, { "models/prop_bad.mdl", "bad" } })
local models, extra = addon.GMAPlayerModels(name)
assert(#models == 1 and models[1].Name == model)
assert(extra.discards["models/prop_bad.mdl"])
local info = assert(addon.UIGetModelInfo(model, name))
assert(info.bones == 3 and info.version == 48 and info.includes == 1 and info.name == "test")

files[name] = archive({ { model, mdl }, { "models/test.vvd", set_word(vvd, 16, 200000) } })
local rejected, details = addon.GMAPlayerModels(name)
assert(#rejected == 0 and details.discards[model].error_vvd == "maxverts")

-- Exercise the complete HTTP path with an in-memory archive and simulated transport.
files[name] = archive({ { model, mdl }, { "models/test.vvd", vvd }, { "lua/test.lua", "ignored" } })

function file.Write(path, data)
	files["data/" .. path] = data
end

function file.Read(path)
	return files[path]
end

function file.Size(path, realm)
	local contents = files[realm == "DATA" and "data/" .. path or path]

	return contents and #contents or -1
end

function string.GetPathFromFilename(path)
	return string.match(path, "^(.*/)")
end

local function noop() end
notification = { AddProgress = noop, Kill = noop }
util.SHA1 = function()
	return "test_digest"
end

TEXT_FILTER_UNKNOWN = 0
TEXT_FILTER_NAME = 1
util.FilterText = function(text)
	return text
end

local packed = "\93\0\0\128\0" .. u32(#files[name]) .. u32(0) .. "payload"
util.Decompress = function(data, maximum)
	assert(data == packed and maximum == #files[name])

	return files[name]
end

local url = "https://example.org/compressed.gma"
local requests = 0
HTTP = function(request)
	requests = requests + 1

	if request.method == "HEAD" then
		request.success(405, "", {})
	else
		request.success(200, packed, {})
	end

	return true
end

local result
addon.co(function()
	result = assert(addon.coFetchGMA(url))
end)
timer.flush()
assert(result.models[1].Name == model and requests == 2)
assert(#addon.GMAFiles(result.path) == 2)
assert(addon.GetDownloadedHTTPGMA(url) == result.downloaded_path)
assert(files[result.downloaded_path] == packed)

HTTP = function(request)
	assert(request.method == "HEAD")
	request.success(200, "", { ["content-length"] = "90000000" })

	return true
end

local error_code
addon.co(function()
	local _, reason = addon.coFetchGMA("https://example.org/large.gma")
	error_code = reason
end)
timer.flush()
assert(error_code == "oversize")
