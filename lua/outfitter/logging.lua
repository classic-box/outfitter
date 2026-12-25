--[=[
local function debug_setting(name, default, description)
	if SERVER then
		return CreateConVar(name, default, FCVAR_NONE, description)
	end

	return CreateClientConVar(name, "0", name == "outfitter_dbg", false, description)
end

outfitter.outfitter_dbg = debug_setting("outfitter_dbg", "1", "Print debug info to console")
local send_to_server = debug_setting("outfitter_dbg_tosv", "0", "Send debug messages to server console")

function outfitter.isdbg(level)
	return outfitter.outfitter_dbg:GetInt() > (level or 0)
end

function outfitter.dbg(...)
	if not outfitter.isdbg() then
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

function outfitter.dbgn(level, ...)
	if outfitter.isdbg(level) then
		outfitter.dbg(...)
	end
end

local red = Color(255, 0, 0)

function outfitter.dbgelvl(level, ...)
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

function outfitter.dbge(...)
	outfitter.dbgelvl(3, ...)
end
]=]

local debug_level

if SERVER then
	debug_level = CreateConVar("outfitter_dbg", "0", FCVAR_NONE, "Outfitter debug level")
else
	debug_level = CreateClientConVar("outfitter_dbg", "0", true, false, "Outfitter debug level")
end

function outfitter.dbgn(level, ...)
	if debug_level:GetInt() <= level then
		return
	end

	Msg("[Outfitter] ")
	print(...)
end

function outfitter.dbg(...)
	outfitter.dbgn(0, ...)
end

function outfitter.dbgelvl(level, ...)
	if debug_level:GetInt() <= 0 then
		return
	end

	local parts = { "[Outfitter error]" }

	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring(select(i, ...))
	end

	ErrorNoHalt(debug.traceback(table.concat(parts, " "), level) .. "\n")
end

function outfitter.dbge(...)
	outfitter.dbgelvl(3, ...)
end
