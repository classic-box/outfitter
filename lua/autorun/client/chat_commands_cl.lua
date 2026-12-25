local prefixes = { ["!"] = true, ["\\"] = true, ["/"] = true, ["."] = true }
local disabled_player_chat, disabled_legacy_hooks

local function parse(_, message)
	if not prefixes[string.sub(message, 1, 1)] then
		return
	end

	local pos = string.find(message, " ", 1, true)
	local command_name, arguments

	if pos then
		command_name, arguments = string.sub(message, 2, pos - 1), string.sub(message, pos + 1, -1)
	else
		command_name = string.sub(message, 2, -1)
		arguments = ""
	end

	local result = hook.Run("ChatCommand", command_name, arguments, message)

	if result == true then
		return result
	end

	if result == false then
		return
	end

	local commands = list and list.GetForEdit("ChatCommands")
	local command = commands[command_name] or commands[string.lower(command_name)]

	if command then
		local ok, command_result = pcall(command, arguments, message)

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

hook.Add("OnPlayerChat", "ChatCommand", function(client, message)
	if client ~= LocalPlayer() then
		return
	end

	return parse(client, message)
end)

hook.Add("PlayerSay", "ChatCommand", function(client, message)
	if client ~= LocalPlayer() then
		return
	end

	if not disabled_player_chat then
		hook.Remove("OnPlayerChat", "ChatCommand")
		disabled_player_chat = true
	end

	return parse(client, message)
end)

-- For custom chatboxes
hook.Add("OnClientChatCommand", "ChatCommand", function(...)
	if not disabled_legacy_hooks then
		hook.Remove("PlayerSay", "ChatCommand")
		hook.Remove("OnPlayerChat", "ChatCommand")
		disabled_legacy_hooks = true
	end

	return parse(...)
end)
