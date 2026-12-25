local selection_commands = { outfit = true, otufit = true, oufit = true, fouti = true }
local browser_commands = { outfitter = true, outfiter = true, oufiter = true, oufitr = true, utfitter = true, utfiter = true }

local submit_commands = { apply = true, aply = true, a = true, send = true, snd = true, s = true }
local cancel_commands = { cancel = true, c = true, canecl = true, d = true, del = true, delete = true, remove = true }

local function command(name, argument)
	if OUTFITTER_NO_UI then
		return
	end

	name = string.lower(name)

	if not selection_commands[name] and not browser_commands[name] then
		return
	end

	local text = string.Trim(argument or "")
	local action = string.lower(text)
	local id = outfitter.UrlToWorkshopID(text, true)

	if id then
		outfitter.UIChoseWorkshop(id, false, true)
	elseif outfitter.IsHTTPURL(text) then
		if outfitter.CheckOwnHTTPURL(text) then
			outfitter.UIChoseHTTPGMA(text, true)
		end
	elseif action == "fullupdate" then
		outfitter.Fullupdate()
	elseif action == "fixanims" then
		outfitter.FixLocalPlayerAnimations(true)
	elseif browser_commands[name] and text ~= "" then
		outfitter.GUIWantChangeModel(text)
	elseif tonumber(text) then
		outfitter.UIChangeModelToID(tonumber(text))
	elseif submit_commands[action] then
		outfitter.UIBroadcastMyOutfit()
	elseif cancel_commands[action] then
		outfitter.UICancelAll()
	elseif action == "autowear" or action == "save" then
		outfitter.SetAutowear()
	else
		outfitter.UIOpenGUI()
	end

	return true
end

local function console_command(_, name, args)
	local text = table.concat(args, " ")

	if string.find(text, "https?:$") then
		MsgN(outfitter.L("outfitter_quoteurl"))

		return
	end

	command(name == "outfitter_cmd" and "outfit" or name, text)
end

concommand.Add("outfitter", console_command, nil, outfitter.L("outfitter_help_open"))
concommand.Add("outfitter_cmd", console_command, nil, outfitter.L("outfitter_help_cmd"))
concommand.Add("outfitter_cancel", outfitter.UICancelAll)
concommand.Add("outfitter_reset", outfitter.UICancelAll)

hook.Add("ChatCommand", "outfitter", command)

local function body_parts(path)
	local model = mdlinspect.Open(path)

	if not model then
		return
	end

	local parts = model:ParseHeader() and model:BodyParts()
	model:Close()

	return parts
end

concommand.Add("outfitter_bodygroups_list", function(_, _, _, path)
	if not path or string.Trim(path) == "" then
		path = LocalPlayer():GetModel()
	end

	local parts = body_parts(path)

	if not parts then
		return outfitter.UIError(outfitter.L("outfitter_err_mdl"))
	end

	MsgN(outfitter.L("outfitter_bodygroups_list", path))

	for _, part in ipairs(parts) do
		MsgN(part.name, "  ", part.nummodels)
	end
end, nil, outfitter.L("outfitter_help_groups"))

concommand.Add("outfitter_skin_set", function(_, _, args)
	outfitter.RequestSkin(tonumber(args[1]) or 0)
end, nil, outfitter.L("outfitter_help_skin"))

concommand.Add("outfitter_bodygroups_set", function(_, _, args)
	local text = table.concat(args, " ")

	if text == "" then
		MsgN(outfitter.L("outfitter_bodygroups_usage", "outfitter_bodygroups_set HeadAttachment=0,Backpack=2,Shorts=1"))

		return
	end

	local client = LocalPlayer()
	local parts = body_parts(client:GetModel())

	if not parts then
		return outfitter.UIError(outfitter.L("outfitter_err_mdl"))
	end

	local builder = mdlinspect.BodyPartBuilder(parts, 0)
	local selected = {}

	for key, value in string.gmatch(text, "([^,=\"]+)=(%d+)") do
		local index = tonumber(value)
		local ok, _, reason = builder:Set(key, index)

		if ok then
			selected[key] = index
		else
			local phrase = reason == "no such model number" and "outfitter_bodygroups_index" or "outfitter_bodygroups_missing"
			MsgN("[Outfitter] ", outfitter.L(phrase, key))
		end
	end

	client.outfitter_bodygroups = selected
	client:SetBodyGroupData(builder:GetValue())
end, nil, outfitter.L("outfitter_help_set_groups", "HeadAttachment=0,Backpack=2"))

local COMPRESS_ERRORS = {
	compressed = "outfitter_err_compressed",
	compress = "outfitter_err_compress",
	filewrite = "outfitter_err_filewrite",
	file = "outfitter_err_openfile",
}

local compressing

-- Accept paths relative to garrysmod/ or garrysmod/data/.
function outfitter.UICompressGMA(path, name)
	if compressing then
		return
	end

	path = string.gsub(string.Trim(path), "\\", "/")

	if file.Exists(path, "DATA") then
		path = "data/" .. path
	end

	name = string.lower(string.match(string.gsub(name or path, "[?#].*$", ""), "([^/]*)$"))
	name = string.gsub(string.gsub(name, "%.gma$", ""), "%.dat$", "")
	local safe_name = string.gsub(name, "[^%w_%-]+", "_")
	-- Sanitizing different names can create collisions.
	if safe_name ~= name or name == "" then
		safe_name = safe_name .. "_" .. util.CRC(name)
	end

	name = safe_name

	compressing = true
	outfitter.co(function()
		outfitter.UIMsg(outfitter.L("outfitter_compress_busy", name .. ".gma"))
		outfitter.co.sleep(0.5) -- let the message show before the freeze

		local ok, output_path, size, compressed_size = pcall(outfitter.coCompressGMA, path, name)
		compressing = false

		if not ok then
			ErrorNoHalt("[Outfitter] ", tostring(output_path), "\n")

			return outfitter.UIError(outfitter.L("outfitter_compress_fail", path, outfitter.L("outfitter_err_compress")))
		end

		if not output_path then
			local phrase = COMPRESS_ERRORS[size]

			return outfitter.UIError(outfitter.L("outfitter_compress_fail", path, phrase and outfitter.L(phrase) or outfitter.ExplainErrorCode(size)))
		end

		outfitter.UIMsg(outfitter.L("outfitter_compress_done", outfitter.NiceSize(size), outfitter.NiceSize(compressed_size), "garrysmod/" .. output_path))

		local limit = outfitter.OutfitDefaultMaxSize()

		if size > limit then
			outfitter.UIMsg(outfitter.L("outfitter_ws_overdefault", outfitter.NiceLimitSize(limit)))
		end
	end)
end

function outfitter.UIOpenCompressMenu()
	local menu = DermaMenu()

	local current = outfitter.api.get_current()
	local url = current and current.download_path
	local downloaded = url and outfitter.GetDownloadedHTTPGMA(url)

	if downloaded then
		menu:AddOption(outfitter.L("outfitter_compress_current", outfitter.URLFilename(url) or url), function()
			outfitter.UICompressGMA(downloaded, url)
		end):SetImage("icon16/user_green.png")
		menu:AddSpacer()
	end

	local files = file.Find("*.gma", "DATA")

	for _, name in ipairs(files or {}) do
		menu:AddOption(string.format("%s (%s)", name, outfitter.NiceSize(file.Size(name, "DATA"))), function()
			outfitter.UICompressGMA(name)
		end):SetImage("icon16/package.png")
	end

	if not files or not files[1] then
		menu:AddOption("#outfitter_compress_nofiles"):SetEnabled(false)
	end

	menu:Open()
end

concommand.Add("outfitter_compress", function(_, _, args, line)
	local path = args[2] and line or args[1]

	if not path or path == "" then
		return outfitter.UIError(outfitter.L("outfitter_compresstip"))
	end

	outfitter.UICompressGMA(path)
end, function(command_name, line)
	local typed = string.lower(string.gsub(string.Trim(line), "\"", ""))
	local options = {}

	for _, name in ipairs(file.Find("*.gma", "DATA") or {}) do
		if string.StartsWith(string.lower(name), typed) then
			options[#options + 1] = string.format("%s \"%s\"", command_name, name)
		end
	end

	return options
end, outfitter.L("outfitter_compresstip"))

if not OUTFITTER_NO_UI then
	concommand.Add("outfitter_open", function()
		outfitter.UIOpenGUI()
	end, nil, outfitter.L("outfitter_openof"))

	local icon = "icon64/outfitter.png"
	icon = file.Exists("materials/" .. icon, "GAME") and icon or "icon64/playermodel.png"

	list.Set("DesktopWindows", "outfitter", {
		title = "Outfitter",
		icon = icon,
		width = 1,
		height = 1,
		onewindow = false,

		init = function(_, window)
			window:GetParent():Close()
			window:Remove()
			outfitter.UIOpenGUI()
		end,
	})
end
