local Tag = "outfitter"
for _, name in ipairs({"hookextras", "co", "coext", "gmaparse", "imgparse", "isdormant", "mdlinspect", "netqueue", "playerextras"}) do
    if SERVER then AddCSLuaFile("includes/modules/" .. name .. ".lua") end
    require(name)
end
module(Tag,package.seeall)

_M.this = setmetatable({},{__index = function(self,k) return rawget(_M,k) end,__newindex=_M})
this.Tag =Tag
this.NTag = 'OF'

local outfitter_dbg_tosv = SERVER and CreateConVar("outfitter_dbg_tosv","0", FCVAR_NONE, "Send debug messages to server console") or CreateClientConVar("outfitter_dbg_tosv","0",false,false, "Send debug messages to server console")
local outfitter_dbg = SERVER and CreateConVar("outfitter_dbg","1", FCVAR_NONE, "Print debug info to console") or CreateClientConVar("outfitter_dbg","0",true,false, "Print debug info to console")
_M.outfitter_dbg = outfitter_dbg

function isdbg(n)
	return outfitter_dbg:GetInt()>(n or 0)
end

function dbg(...)
	if isdbg() then
		Msg"[Outfitter] "
		if outfitter_dbg_tosv:GetBool() then
			if easylua then
				easylua.Print(...)
			else
				ErrorNoHalt(...)
			end
		else
			print(...)
		end
	end
end

function dbgn(n,...)
	if isdbg(n) then
		return dbg(...)
	end
end

function dbge(...)
	return dbgelvl(2,...)
end

local redcolor = Color(255, 0, 0)
function dbgelvl(lvl,...)
	--if not outfitter_dbg:GetBool() then return end
	local caller = debug.getinfo((lvl or 1)) or {}
	local src = caller.source or "?"
	src=src:gsub(".*/lua/","/")
	local t = {'[OF ERROR]',src..':'..(caller.currentline or -1)..':' }
	for i=1,select('#',...) do
		local v=select(i,...)
		v=tostring(v) or "no value"
		t[#t+1]=v
	end
	local traceback = debug.traceback
	if outfitter_dbg_tosv:GetBool() or OUTFITTER_DEBUG_VERBOSE then
		ErrorNoHalt(traceback(table.concat(t,' '), (lvl or 1))..'\n')
	else
		MsgC(redcolor, traceback(table.concat(t,' '), (lvl or 1))..'\n')
	end
end


local S=SERVER
local C=CLIENT
local function inc(str)
	return function(m)
		local path = Tag..'/'..str..'.lua'

		if S and (m=='sh' or m=='cl') then
			AddCSLuaFile(path)
		end

		if m == 'sh'
			or (S and m=='sv')
			or (C and m=='cl')
		then
			return include(path)
		end
	end
end

inc 'cl_util'	'cl'
inc 'gma'		'sh'
inc 'cl_hacks'	'cl'
inc 'sh'		'sh'
inc 'sv'		'sv'
inc 'cows'		'cl'
inc 'cl'		'cl'
inc 'ui'		'cl'

inc 'gui_about'	'cl'
inc 'gui_ofworkshopicon'	'cl'
inc 'gui_bodygroups'		'cl'
inc 'http_warning' 'cl'
inc 'gui_browser' 'cl'
inc 'gui_dependencies' 'cl'
inc 'gui_models' 'cl'
inc 'gui'		'cl'

inc 'net'		'sh'

inc 'api'		'cl'
inc 'status' 'sh'

gma.rebuild_nolua_cache_purge(function(path)
	dbgn(4,"Attempting cleaning cache: "..tostring(path))
end)
