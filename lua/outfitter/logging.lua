module("outfitter", package.seeall)

local function debug_setting(name, default, description)
	if SERVER then
		return CreateConVar(name, default, FCVAR_NONE, description)
	end

	return CreateClientConVar(name, "0", name == "outfitter_dbg", false, description)
end

outfitter_dbg = debug_setting("outfitter_dbg", "1", "Print debug info to console")
local send_to_server = debug_setting("outfitter_dbg_tosv", "0", "Send debug messages to server console")

function isdbg(level)
	return outfitter_dbg:GetInt() > (level or 0)
end

function dbg(...)
	if not isdbg() then
		return
	end

	Msg("[Outfitter] ")

	if send_to_server:GetBool() then
		local output = easylua and easylua.Print or ErrorNoHalt
		output(...)
	else
		print(...)
	end
end

function dbgn(level, ...)
	if isdbg(level) then
		dbg(...)
	end
end

local red = Color(255, 0, 0)

function dbgelvl(level, ...)
	local parts = { "[Outfitter error]" }

	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring(select(i, ...))
	end

	local message = debug.traceback(table.concat(parts, " "), level or 2) .. "\n"

	if send_to_server:GetBool() or OUTFITTER_DEBUG_VERBOSE then
		ErrorNoHalt(message)
	else
		MsgC(red, message)
	end
end

function dbge(...)
	dbgelvl(3, ...)
end
