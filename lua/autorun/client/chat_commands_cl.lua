local cmds = { ["!"] = true, ["\\"] = true, ["/"] = true, ["."] = true }
local disable_legacy, disable_legacy2

local function parse(client, msg)
	if not cmds[string.sub(msg, 1, 1)] then
		return
	end

	local pos = string.find(msg, " ", 1, true)

	local com, paramstr

	if pos then
		com, paramstr = string.sub(msg, 2, pos - 1), string.sub(msg, pos + 1, -1)
	else
		com = string.sub(msg, 2, -1)
		paramstr = ""
	end

	local result = hook.Run("ChatCommand", com, paramstr, msg)

	if result == true then
		return result
	end

	if result == false then
		return
	end

	local commands = list and list.GetForEdit("ChatCommands")
	local command = commands[com] or commands[string.lower(com)]

	if command then
		local ok, command_result = xpcall(command, debug.traceback, paramstr, msg)

		if not ok then
			ErrorNoHalt(string.format("%s\n", command_result))
		end

		if command_result == true then
			return command_result
		end

		if command_result == false then
			return
		end
	end
end

hook.Add("OnPlayerChat", "ChatCommand", function(client, msg)
	if client ~= LocalPlayer() then
		return
	end

	return parse(client, msg)
end)

hook.Add("PlayerSay", "ChatCommand", function(client, msg)
	if client ~= LocalPlayer() then
		return
	end

	if not disable_legacy then
		hook.Remove("OnPlayerChat", "ChatCommand")
		disable_legacy = true
	end

	return parse(client, msg)
end)

-- For custom chatboxes
hook.Add("OnClientChatCommand", "ChatCommand", function(...)
	if not disable_legacy2 then
		hook.Remove("PlayerSay", "ChatCommand")
		hook.Remove("OnPlayerChat", "ChatCommand")
		disable_legacy2 = true
	end

	return parse(...)
end)
