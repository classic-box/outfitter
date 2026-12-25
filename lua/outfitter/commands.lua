module("outfitter", package.seeall)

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
	local id = UrlToWorkshopID(text, true)

	if id then
		UIChoseWorkshop(id, false, true)
	elseif IsHTTPURL(text) then
		if CheckOwnHTTPURL(text) then
			UIChoseHTTPGMA(text, true)
		end
	elseif action == "fullupdate" then
		Fullupdate()
	elseif action == "fixanims" then
		FixLocalPlayerAnimations(true)
	elseif browser_commands[name] and text ~= "" then
		GUIWantChangeModel(text)
	elseif tonumber(text) then
		UIChangeModelToID(tonumber(text))
	elseif submit_commands[action] then
		UIBroadcastMyOutfit()
	elseif cancel_commands[action] then
		UICancelAll()
	elseif action == "autowear" or action == "save" then
		SetAutowear()
	else
		UIOpenGUI()
	end

	return true
end

local function console_command(_, name, args)
	local text = table.concat(args, " ")

	if string.find(text, "https?:$") then
		MsgN(L("outfitter_quoteurl"))

		return
	end

	command(name == Tag and Tag or "outfit", text)
end

concommand.Add(Tag, console_command, nil, "Open the window or choose an outfit by ID or URL")
concommand.Add(Tag .. "_cmd", console_command, nil, "Select a model, apply, cancel or save an outfit")
concommand.Add(Tag .. "_cancel", UICancelAll)
concommand.Add(Tag .. "_reset", UICancelAll)

hook.Add("ChatCommand", Tag, command)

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
		return UIError(L("outfitter_err_mdl"))
	end

	MsgN("Listing bodygroups of ", path)

	for _, part in ipairs(parts) do
		MsgN(part.name, "  ", part.nummodels)
	end
end, nil, "List bodygroups of the current or specified model")

concommand.Add("outfitter_skin_set", function(_, _, args)
	RequestSkin(tonumber(args[1]) or 0)
end, nil, "Set the skin number for the current outfit")

concommand.Add("outfitter_bodygroups_set", function(_, _, args)
	local text = table.concat(args, " ")

	if text == "" then
		MsgN("Usage: outfitter_bodygroups_set HeadAttachment=0,Backpack=2,Shorts=1")

		return
	end

	local client = LocalPlayer()
	local parts = body_parts(client:GetModel())

	if not parts then
		return UIError(L("outfitter_err_mdl"))
	end

	local builder = mdlinspect.BodyPartBuilder(parts, 0)
	local selected = {}

	for key, value in string.gmatch(text, "([^,=\"]+)=(%d+)") do
		local index = tonumber(value)
		local ok, _, reason = builder:Set(key, index)

		if ok then
			selected[key] = index
		else
			MsgN("[Outfitter] Cannot set ", key, " ", reason)
		end
	end

	client.outfitter_bodygroups = selected
	client:SetBodyGroupData(builder:GetValue())
end, nil, "Set bodygroups (e.g. HeadAttachment=0,Backpack=2)")

local COMPRESS_ERRORS = {
	compressed = "outfitter_err_compressed",
	compress = "outfitter_err_compress",
	filewrite = "outfitter_err_filewrite",
	file = "outfitter_err_openfile",
}

local compressing

-- path: a .gma in garrysmod/ or garrysmod/data/, name: file name for the copy, taken from path if missing
function UICompressGMA(path, name)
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
	-- different names can end up the same, don't let their copies overwrite each other
	if safe_name ~= name or name == "" then
		safe_name = safe_name .. "_" .. util.CRC(name)
	end

	name = safe_name

	compressing = true
	co(function()
		UIMsg(L("outfitter_compress_busy", name .. ".gma"))
		co.sleep(0.5) -- let the message show before the freeze

		local ok, out, size, compressed_size = pcall(coCompressGMA, path, name)
		compressing = false

		if not ok then
			ErrorNoHalt("[Outfitter] ", tostring(out), "\n")

			return UIError(L("outfitter_compress_fail", path, L("outfitter_err_compress")))
		end

		if not out then
			local phrase = COMPRESS_ERRORS[size]

			return UIError(L("outfitter_compress_fail", path, phrase and L(phrase) or ExplainErrorCode(size)))
		end

		UIMsg(L("outfitter_compress_done", string.NiceSize(size), string.NiceSize(compressed_size), "garrysmod/" .. out))

		local limit = OutfitDefaultMaxSize()

		if size > limit then
			UIMsg(L("outfitter_ws_overdefault", NiceLimitSize(limit)))
		end
	end)
end

-- Lists what can be compressed: the HTTP outfit being worn and every .gma in garrysmod/data/
function UIOpenCompressMenu()
	local menu = DermaMenu()

	local current = api.get_current()
	local url = current and current.download_path
	local downloaded = url and GetDownloadedHTTPGMA(url)

	if downloaded then
		menu:AddOption(L("outfitter_compress_current", URLFilename(url) or url), function()
			UICompressGMA(downloaded, url)
		end):SetImage("icon16/user_green.png")
		menu:AddSpacer()
	end

	local files = file.Find("*.gma", "DATA")

	for _, name in ipairs(files or {}) do
		menu:AddOption(string.format("%s (%s)", name, string.NiceSize(file.Size(name, "DATA"))), function()
			UICompressGMA(name)
		end):SetImage("icon16/package.png")
	end

	if not files or not files[1] then
		menu:AddOption("#outfitter_compress_nofiles"):SetEnabled(false)
	end

	menu:Open()
end

concommand.Add(Tag .. "_compress", function(_, _, args, line)
	local path = args[2] and line or args[1]

	if not path or path == "" then
		return UIError(L("outfitter_compresstip"))
	end
	UICompressGMA(path)
end, function(cmd, line)
	local typed = string.lower(string.gsub(string.Trim(line), "\"", ""))
	local options = {}

	for _, name in ipairs(file.Find("*.gma", "DATA") or {}) do
		if string.StartsWith(string.lower(name), typed) then
			options[#options + 1] = string.format("%s \"%s\"", cmd, name)
		end
	end

	return options
end, "Make a compressed copy of a .gma in garrysmod/data for sharing it by URL")

if not OUTFITTER_NO_UI then
	concommand.Add(Tag .. "_open", function()
		UIOpenGUI()
	end, nil, "Open the outfit selection GUI")

	local icon = "icon64/outfitter.png"
	icon = file.Exists("materials/" .. icon, "GAME") and icon or "icon64/playermodel.png"

	list.Set("DesktopWindows", Tag, {
		title = "Outfitter",
		icon = icon,
		width = 1,
		height = 1,
		onewindow = false,
		init = function(_, window)
			window:GetParent():Close()
			window:Remove()
			UIOpenGUI()
		end,
	})
end
