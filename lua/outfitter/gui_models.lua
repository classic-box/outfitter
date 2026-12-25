function outfitter.GUIModelMenu(entry, rejected)
	local path = entry and entry.Name

	if not path then
		return
	end

	local menu = DermaMenu()
	local summary = { path }

	if rejected then
		local header = menu:AddOption("#outfitter_reject_title")
		header:SetIcon("icon16/exclamation.png")
		header:SetEnabled(false)
		summary[#summary + 1] = outfitter.L("outfitter_reject_title")

		for _, reason in ipairs(outfitter.UIGetRejectReasons(entry)) do
			summary[#summary + 1] = "  " .. reason
			menu:AddOption(reason, function()
				SetClipboardText(reason)
			end):SetIcon("icon16/error.png")
		end

		menu:AddSpacer()
	end

	local function line(text, icon)
		summary[#summary + 1] = text
		local option = menu:AddOption(text, function()
			SetClipboardText(text)
		end)

		option:SetIcon(icon)

		return option
	end

	menu:AddOption(path, function()
		SetClipboardText(path)
	end):SetIcon("icon16/page_copy.png")

	local workshop_id = outfitter.UIGetWSID()

	if workshop_id then
		summary[#summary + 1] = outfitter.L("outfitter_deps_workshop", workshop_id)
		menu:AddOption(outfitter.L("outfitter_mdlinfo_copywsid", workshop_id), function()
			SetClipboardText(tostring(workshop_id))
		end):SetIcon("icon16/world_link.png")
	end

	menu:AddSpacer()

	local info, err = outfitter.UIGetModelInfo(path)

	if not info then
		menu:AddOption(outfitter.L("outfitter_mdlinfo_failed", outfitter.ExplainErrorCode(err))):SetIcon("icon16/error.png")
		menu:Open()

		return menu
	end

	local missing = table.Count(info.missing)
	local texture_menu, texture_option = menu:AddSubMenu(outfitter.L("outfitter_mdlinfo_textures", #info.textures, missing))
	texture_option:SetIcon(missing > 0 and "icon16/picture_error.png" or "icon16/picture.png")
	summary[#summary + 1] = outfitter.L("outfitter_mdlinfo_textures", #info.textures, missing)

	for _, name in ipairs(info.textures) do
		local text = info.missing[name] and outfitter.L("outfitter_mdlinfo_missing", name) or name
		summary[#summary + 1] = "  " .. text
		texture_menu
			:AddOption(text, function()
				SetClipboardText(name)
			end)
			:SetIcon(info.missing[name] and "icon16/error.png" or "icon16/picture.png")
	end

	local directory_menu, directory_option = menu:AddSubMenu(outfitter.L("outfitter_mdlinfo_texturedirs", #info.texturedirs))
	directory_option:SetIcon("icon16/folder_picture.png")
	summary[#summary + 1] = outfitter.L("outfitter_mdlinfo_texturedirs", #info.texturedirs)

	for _, dir in ipairs(info.texturedirs) do
		summary[#summary + 1] = "  materials/" .. dir
		directory_menu
			:AddOption("materials/" .. dir, function()
				SetClipboardText("materials/" .. dir)
			end)
			:SetIcon("icon16/folder.png")
	end

	line(outfitter.L("outfitter_mdlinfo_skins", info.skins or 0), "icon16/palette.png")
	line(outfitter.L("outfitter_mdlinfo_bodygroups", info.bodygroups or 0), "icon16/group.png")
	line(outfitter.L("outfitter_mdlinfo_bones", info.bones or 0), "icon16/chart_organisation.png")
	line(outfitter.L("outfitter_mdlinfo_attachments", info.attachments or 0), "icon16/attach.png")
	line(outfitter.L("outfitter_mdlinfo_sequences", info.sequences or 0), "icon16/film.png")
	line(outfitter.L("outfitter_mdlinfo_flexes", info.flexes or 0), "icon16/emoticon_smile.png")

	if info.size then
		line(outfitter.L("outfitter_mdlinfo_size", outfitter.NiceSize(info.size)), "icon16/drive.png")
	end

	if info.name and info.name ~= "" then
		line(outfitter.L("outfitter_mdlinfo_name", info.name), "icon16/tag_blue.png")
	end

	menu:AddSpacer()
	menu:AddOption("#outfitter_mdlinfo_copyall", function()
		SetClipboardText(table.concat(summary, "\n"))
	end):SetIcon("icon16/page_white_copy.png")

	menu:Open()

	return menu
end

-- Right-clicking a row must not equip the model.
local line_base = baseclass.Get("DListView_Line")

function outfitter.GUIModelLine(line, entry, rejected)
	line.outfitter_mdl = entry
	line.outfitter_rejected = rejected

	line.OnMousePressed = function(row, button)
		if button == MOUSE_RIGHT then
			outfitter.GUIModelMenu(row.outfitter_mdl, row.outfitter_rejected)

			return
		end

		if row.outfitter_rejected then
			surface.PlaySound("common/wpn_denyselect.wav")

			return
		end

		return line_base.OnMousePressed(row, button)
	end

	return line
end

local REJECTED_TEXT_COLOR = Color(150, 70, 70)
local REJECTED_BACKGROUND_COLOR = Color(240, 30, 30, 35)

local function rejected_line(list, text, entry)
	local line = list:AddLine(text)

	if entry then
		outfitter.GUIModelLine(line, entry, true)
		line:SetTooltip(table.concat(outfitter.UIGetRejectReasons(entry), "\n"))
	else
		line.OnMousePressed = function() end
	end

	for _, column in pairs(line.Columns or {}) do
		column:SetTextColor(REJECTED_TEXT_COLOR)
	end

	local paint = line.Paint

	line.Paint = function(row, w, h)
		local result = paint and paint(row, w, h)
		surface.SetDrawColor(REJECTED_BACKGROUND_COLOR)
		surface.DrawRect(0, 0, w, h)

		return result
	end

	return line
end

function outfitter.GUIAddRejectedLines(list)
	local rejected, total = outfitter.UIGetRejectedModels(30)

	for _, entry in ipairs(rejected) do
		rejected_line(list, outfitter.L("outfitter_invalidmodel", outfitter.MDLToUI(entry.Name)), entry)
	end

	if total > #rejected then
		rejected_line(list, outfitter.L("outfitter_reject_more", total - #rejected))
	end
end
