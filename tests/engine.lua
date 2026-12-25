-- Minimal engine surface for loading both realms in separate LuaJIT processes.
package.path = "lua/includes/modules/?.lua;" .. package.path
SERVER = arg[1] == "server"
CLIENT = arg[1] == "client"
assert(SERVER or CLIENT, "expected client or server")

local function noop() end

function include(path)
	return dofile("lua/" .. path)
end

function isstring(value)
	return type(value) == "string"
end

function istable(value)
	return type(value) == "table" and not value.is_handle
end

function isnumber(value)
	return type(value) == "number"
end

function string.Trim(value)
	return string.match(value, "^%s*(.-)%s*$")
end

function math.Clamp(value, low, high)
	return math.min(high, math.max(low, value))
end

function table.Copy(source)
	local result = {}

	for key, value in pairs(source) do
		result[key] = value
	end

	return result
end

function table.Empty(source)
	for key in pairs(source) do
		source[key] = nil
	end
end

local function identity(value)
	return value
end

AddCSLuaFile = noop
ErrorNoHalt = error
MsgC = function(_, message)
	error(message)
end

Color = identity
Material = identity
IsValid = identity
RealTime = os.clock
SysTime = os.clock
CurTime = os.clock
baseclass = { Get = noop }
vgui = { controls = {}, RegisterTable = identity }

function vgui.Register(name, class)
	vgui.controls[name] = class
end

cvars = { AddChangeCallback = noop }
resource = { AddWorkshop = noop, AddSingleFile = noop }
concommand = { Add = noop }
language = { GetPhrase = identity }
game = {
	IsDedicated = function()
		return true
	end,
}
file = {
	Read = noop,
	CreateDir = noop,
	Find = function()
		return {}, {}
	end,
	Exists = noop,
}
steamworks = {}

local variables = {}
local ConVar = {}

function ConVar:GetBool()
	return self:GetInt() ~= 0
end

function ConVar:GetInt()
	return tonumber(self.value) or 0
end

ConVar.GetFloat = ConVar.GetInt
ConVar.GetDefault = function(self)
	return self.value
end

function ConVar:GetString()
	return tostring(self.value)
end

function ConVar:SetInt(value)
	self.value = value
end

function CreateConVar(name, default)
	variables[name] = variables[name] or setmetatable({ value = default }, { __index = ConVar })

	return variables[name]
end

CreateClientConVar = CreateConVar

function GetConVar(name)
	return variables[name]
end

local hooks = {}
hook = {}

function hook.Add(event, id, callback)
	hooks[event] = hooks[event] or {}
	hooks[event][id] = callback
end

function hook.Remove(event, id)
	if hooks[event] then
		hooks[event][id] = nil
	end
end

function hook.Run(event, ...)
	for _, callback in pairs(hooks[event] or {}) do
		local accepted, override = callback(...)

		if accepted ~= nil then
			return accepted, override
		end
	end
end

local pending = {}
timer = { Create = noop, Remove = noop }

function timer.Simple(_, callback)
	pending[#pending + 1] = callback
end

function timer.flush()
	for _ = 1, 2000 do
		if not pending[1] then
			return
		end

		local run = table.remove(pending, 1)
		run()
	end
	error("timer loop")
end

local Player = { IsPlayer = identity, ChatPrint = noop }
local me = setmetatable({}, { __index = Player })

function Player:UserID()
	return 12
end

function Player:GetNW2String(key, default)
	return self[key] or default
end

function Player:SetNW2String(key, value)
	self[key] = value
end

function Player:SetSkin(value)
	self.skin = value
end

function LocalPlayer()
	return me
end

function FindMetaTable(name)
	assert(name == "Player")

	return Player
end

player = {}

function player.GetHumans()
	return { me }
end

function player.Iterator()
	return ipairs(player.GetHumans())
end

net = { receivers = {} }

function net.Receive(name, callback)
	net.receivers[name] = callback
end

local saved = {}
util = { AddNetworkString = noop, IsModelLoaded = identity, Base64Decode = identity }

function util.GetPData(_, key, default)
	return saved[key] or default
end

function util.SetPData(_, key, value)
	saved[key] = value
end

function util.RemovePData(_, key)
	saved[key] = nil
end

-- Store positional tables by token. The engine is responsible for JSON syntax.
local records = {}

function util.TableToJSON(value)
	records[#records + 1] = value

	return tostring(#records)
end

function util.JSONToTable(value)
	return records[tonumber(value)]
end

function string.Split(value, separator)
	local result = {}

	for part in string.gmatch(value, "[^" .. separator .. "]+") do
		result[#result + 1] = part
	end

	return result
end

engine = {
	ActiveGamemode = function()
		return "sandbox"
	end,
}
properties = { Add = noop }
Player.IsValid = identity
list = { Set = noop }
language.Add = noop
CreateConVar("r_drawdecals", "1")
