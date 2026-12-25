dofile("tests/engine.lua")
include("autorun/outfitter.lua")
include("autorun/setbodygroupdata.lua")

if CLIENT then
	include("autorun/client/chat_commands_cl.lua")
end

local addon = outfitter
local me = LocalPlayer()
local model = "models/player/test.mdl"
local source = "1234567890"
local url = "https://example.org/outfit.gma"
local manifest = assert(addon.MakeDependencyManifest({ 20, "3", "20" }))
assert(table.concat(manifest.dependencies, ",") == "3,20")
assert(not addon.MakeDependencyManifest({ "1", "abc" }))
assert(not addon.NormalizeDependencyManifest({ version = 2, dependencies = {} }))

local ids = {}

for i = 1, addon.MAX_DEPENDENCY_COUNT + 1 do
	ids[i] = i
end
assert(not addon.MakeDependencyManifest(ids))

local encoded = assert(addon.EncodeOW(model, source, manifest))
local path, id, decoded = addon.DecodeOW(encoded)
assert(path == model and id == source)
assert(addon.DependencyManifestID(decoded) == addon.DependencyManifestID(manifest))
assert(not addon.DecodeOW("invalid"))
assert(not addon.DecodeOW(string.rep("x", 4097)))
assert(not addon.EncodeOW("../test.mdl", source))
assert(not addon.EncodeOW(model, url, manifest))
assert(not addon.EncodeOW(model, "file:///test"))
assert(addon.UrlToWorkshopID("https://steamcommunity.com/sharedfiles/filedetails/?id=123456") == "123456")

assert(addon.MakeURLDownloadable("https://github.com/test-org/a/blob/main/file.gma") == "https://github.com/test-org/a/raw/main/file.gma")
assert(addon.MakeURLDownloadable("https://example.org/github.com/a/b/blob/test") == "https://example.org/github.com/a/b/blob/test")

if SERVER then
	local incoming = encoded
	TYPE_STRING = 4
	net.ReadString = function()
		return "OF"
	end

	net.ReadUInt = function()
		return TYPE_STRING
	end

	net.ReadData = function(size)
		assert(size == #incoming)

		return incoming
	end

	local function receive(value)
		incoming = value
		net.receivers.NetData(8 * (#incoming + 4), me)
	end

	receive(encoded)
	assert(me:OutfitInfo() == model and me:GetNetData("OF") == encoded)
	receive("invalid")
	receive(assert(addon.EncodeOW("models/player/other.mdl", source)))
	assert(me:OutfitInfo() == model and me:GetNetData("OF") == encoded)

	assert(me:OutfitSuppress(true, "first"))
	assert(me:OutfitSuppress(true, "second"))
	assert(not me:GetNetData("OF"))
	receive(encoded)
	assert(not me:GetNetData("OF"))
	assert(me:OutfitSuppress(false, "first"))
	assert(me:GetOutfitSuppress())
	assert(me:OutfitSuppress(false, "second"))
	assert(me:OutfitInfo() == model and me:GetNetData("OF") == encoded)
	net.ReadUInt = function()
		return 7
	end
	net.receivers.OFSkin(10, me)
	assert(me.skin == 7)

	local ids_sent = {}
	local function noop() end
	net.Start = noop
	net.WriteString = noop
	net.WriteType = noop
	net.WriteData = noop
	net.Send = noop
	me.IsTimingOut = noop
	net.WriteUInt = function(value, bits)
		if bits == 16 then
			ids_sent[#ids_sent + 1] = value
		end
	end

	hook.Run("Tick")
	hook.Run("Tick")
	assert(table.concat(ids_sent, ",") == "14,14,14")
	ids_sent = {}
	hook.Run("PlayerInitialSpawn", me)
	hook.Run("Tick")
	assert(table.concat(ids_sent, ",") == "1,14")
	hook.Run("Tick")
	assert(table.concat(ids_sent, ",") == "1,14,0")
	hook.Run("PlayerDisconnected", me)
	assert(not me:GetNetData("OF"))
else
	dofile("tests/client.lua")
end

print(arg[1] .. " regression checks passed")
