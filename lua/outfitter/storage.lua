function outfitter.ReadOutfitData(key)
	local data = util.GetPData("0", key)

	if not data or data == "" or data == "nil" then
		return
	end

	local ok, value = pcall(util.JSONToTable, data)

	if ok and istable(value) then
		return value
	end
end

function outfitter.SaveOutfitData(key, value)
	util.SetPData("0", key, util.TableToJSON(value))
end

local crash_list = outfitter.ReadOutfitData("outfitter_blacklist") or {}

function outfitter.GetCrashList()
	return crash_list
end

function outfitter.DidCrash(key, value)
	if outfitter.IsUnsafe() or not outfitter.AutoblacklistEnabled() then
		return false
	end

	local entries = crash_list[key]

	return entries and entries[value]
end

-- A crash leaves a marker on disk. Consume it once on the next launch.
function outfitter.CRITICAL(key, value)
	util.SetPData("0", "outfitter_blacklisting2k", key or "")

	if key and key ~= "" then
		util.SetPData("0", "outfitter_blacklisting2v", value)
	end
end

function outfitter.InitCrashSys()
	local key = util.GetPData("0", "outfitter_blacklisting2k")

	if not key or key == "" then
		return
	end

	local value = util.GetPData("0", "outfitter_blacklisting2v", "")
	outfitter.CRITICAL(false)
	local entries = crash_list[key] or {}
	entries[value] = (tonumber(entries[value]) or 0) + 1
	crash_list[key] = entries
	outfitter.SaveOutfitData("outfitter_blacklist", crash_list)
	outfitter.SetFailsafe()
	ErrorNoHalt("[Outfitter] " .. outfitter.L("outfitter_previous_crash", key, value) .. "\n")
end

concommand.Add("outfitter_blacklist_clear", function()
	local count = table.Count(crash_list)
	table.Empty(crash_list)
	outfitter.SaveOutfitData("outfitter_blacklist", crash_list)
	chat.AddText(outfitter.L("outfitter_clearedblacklist", count))
end, nil, outfitter.L("outfitter_clrmdlblacklist"))

--[=[
concommand.Add("outfitter_blacklist_dump", function()
	PrintTable(crash_list)
end, nil, "Dump the crash blacklist")
]=]
