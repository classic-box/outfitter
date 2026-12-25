module("outfitter", package.seeall)

Tag = "outfitter"
NTag = "OF"
NTagSkin = "OFSkin"
this = _M

local function load_client(name)
	local path = "outfitter/" .. name .. ".lua"

	if SERVER then
		AddCSLuaFile(path)
	else
		include(path)
	end
end

local function load_shared(name)
	local path = "outfitter/" .. name .. ".lua"

	if SERVER then
		AddCSLuaFile(path)
	end

	include(path)
end

load_shared("logging")
load_shared("player_data")
load_shared("sh")

if SERVER then
	include("outfitter/sv.lua")
end

for _, name in ipairs({ "gmaparse", "mdlinspect" }) do
	if SERVER then
		AddCSLuaFile("includes/modules/" .. name .. ".lua")
	end

	require(name)
end

load_client("async")
load_client("storage")
load_client("settings")
load_client("http_policy")
load_shared("model")
load_shared("gma")
load_client("archives")
load_client("workshop")
load_client("dependencies")
load_client("http")
load_client("enforcement")
load_client("animations")
load_client("camera")
load_client("cl")
load_client("api")
load_client("notifications")
load_client("ui")
load_client("commands")
load_client("http_warning")
load_client("browser_base")
load_client("gui_browser")
load_client("gui_about")
load_client("gui_ofworkshopicon")
load_client("gui_dependencies")
load_client("gui_models")
load_client("gui_bodygroups")
load_client("gui")
load_shared("net")
load_shared("status")
