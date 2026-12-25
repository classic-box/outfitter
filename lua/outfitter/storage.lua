module("outfitter", package.seeall)

function ReadOutfitData(key)
	local data = util.GetPData("0", key)

	if not data or data == "" or data == "nil" then
		return
	end

	local ok, value = pcall(util.JSONToTable, data)

	if ok and istable(value) then
		return value
	end
end

function SaveOutfitData(key, value)
	util.SetPData("0", key, util.TableToJSON(value))
end

local blacklist_key = Tag .. "_blacklist"
local crash_key = blacklist_key .. "ing2k"
local crash_value = blacklist_key .. "ing2v"
local crash_list = ReadOutfitData(blacklist_key) or {}

function GetCrashList()
	return crash_list
end

function DidCrash(key, value)
	if IsUnsafe() or not AutoblacklistEnabled() then
		return false
	end

	local entries = crash_list[key]

	return entries and entries[value]
end

-- A crash leaves a marker on disk. Consume it once on the next launch.
function CRITICAL(key, value)
	util.SetPData("0", crash_key, key or "")

	if key and key ~= "" then
		util.SetPData("0", crash_value, value)
	end
end

function InitCrashSys()
	local key = util.GetPData("0", crash_key)

	if not key or key == "" then
		return
	end

	local value = util.GetPData("0", crash_value, "")
	CRITICAL(false)
	local entries = crash_list[key] or {}
	entries[value] = (tonumber(entries[value]) or 0) + 1
	crash_list[key] = entries
	SaveOutfitData(blacklist_key, crash_list)
	SetFailsafe()
	ErrorNoHalt(string.format("[Outfitter] Previous crash during %s on %q\n", key, value))
end

concommand.Add(blacklist_key .. "_clear", function()
	local count = table.Count(crash_list)
	table.Empty(crash_list)
	SaveOutfitData(blacklist_key, crash_list)
	chat.AddText(L("outfitter_clearedblacklist", count))
end, nil, "Clear the crash blacklist")

concommand.Add(blacklist_key .. "_dump", function()
	PrintTable(crash_list)
end, nil, "Dump the crash blacklist")
