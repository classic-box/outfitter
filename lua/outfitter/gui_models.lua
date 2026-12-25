local tag = "outfitter"
module(tag, package.seeall)

function GUIModelMenu(dat, rejected)
	local path = dat and dat.Name

	if not path then
		return
	end

	local m = DermaMenu()
	local summary = { path }

	if rejected then
		local header = m:AddOption("#outfitter_reject_title")
		header:SetIcon("icon16/exclamation.png")
		header:SetEnabled(false)
		summary[#summary + 1] = language.GetPhrase("outfitter_reject_title")

		for _, reason in ipairs(UIGetRejectReasons(dat)) do
			summary[#summary + 1] = "  " .. reason
			m:AddOption(reason, function()
				SetClipboardText(reason)
			end):SetIcon("icon16/error.png")
		end
		m:AddSpacer()
	end

	local function line(text, icon)
		summary[#summary + 1] = text
		local opt = m:AddOption(text, function()
			SetClipboardText(text)
		end)
		opt:SetIcon(icon)

		return opt
	end

	m:AddOption(path, function()
		SetClipboardText(path)
	end):SetIcon("icon16/page_copy.png")
	local workshop_id = UIGetWSID()

	if workshop_id then
		summary[#summary + 1] = "Workshop " .. workshop_id
		m:AddOption(L("outfitter_mdlinfo_copywsid", workshop_id), function()
			SetClipboardText(tostring(workshop_id))
		end):SetIcon("icon16/world_link.png")
	end
	m:AddSpacer()

	local info, err = UIGetModelInfo(path)

	if not info then
		m:AddOption(L("outfitter_mdlinfo_failed", err)):SetIcon("icon16/error.png")
		m:Open()

		return m
	end

	local missing = table.Count(info.missing)
	local sub, opt = m:AddSubMenu(L("outfitter_mdlinfo_textures", #info.textures, missing))
	opt:SetIcon(missing > 0 and "icon16/picture_error.png" or "icon16/picture.png")
	summary[#summary + 1] = L("outfitter_mdlinfo_textures", #info.textures, missing)

	for _, name in ipairs(info.textures) do
		local text = info.missing[name] and L("outfitter_mdlinfo_missing", name) or name
		summary[#summary + 1] = "  " .. text
		sub:AddOption(text, function()
			SetClipboardText(name)
		end):SetIcon(info.missing[name] and "icon16/error.png" or "icon16/picture.png")
	end

	local dirs, dopt = m:AddSubMenu(L("outfitter_mdlinfo_texturedirs", #info.texturedirs))
	dopt:SetIcon("icon16/folder_picture.png")
	summary[#summary + 1] = L("outfitter_mdlinfo_texturedirs", #info.texturedirs)

	for _, dir in ipairs(info.texturedirs) do
		summary[#summary + 1] = "  materials/" .. dir
		dirs:AddOption("materials/" .. dir, function()
			SetClipboardText("materials/" .. dir)
		end):SetIcon("icon16/folder.png")
	end

	line(L("outfitter_mdlinfo_skins", info.skins or 0), "icon16/palette.png")
	line(L("outfitter_mdlinfo_bodygroups", info.bodygroups or 0), "icon16/group.png")
	line(L("outfitter_mdlinfo_bones", info.bones or 0), "icon16/chart_organisation.png")
	line(L("outfitter_mdlinfo_attachments", info.attachments or 0), "icon16/attach.png")
	line(L("outfitter_mdlinfo_sequences", info.sequences or 0), "icon16/film.png")
	line(L("outfitter_mdlinfo_flexes", info.flexes or 0), "icon16/emoticon_smile.png")

	if info.size then
		line(L("outfitter_mdlinfo_size", string.NiceSize(info.size)), "icon16/drive.png")
	end

	if info.name and info.name ~= "" then
		line(L("outfitter_mdlinfo_name", info.name), "icon16/tag_blue.png")
	end

	m:AddSpacer()
	m:AddOption("#outfitter_mdlinfo_copyall", function()
		SetClipboardText(table.concat(summary, "\n"))
	end):SetIcon("icon16/page_white_copy.png")

	m:Open()

	return m
end

-- Model list rows: remember the entry and open the details menu on right-click
-- without selecting the row (selecting would wear the model).
local line_base = baseclass.Get("DListView_Line")

function GUIModelLine(line, dat, rejected)
	line.outfitter_mdl = dat
	line.outfitter_rejected = rejected
	line.OnMousePressed = function(s, mc)
		if mc == MOUSE_RIGHT then
			GUIModelMenu(s.outfitter_mdl, s.outfitter_rejected)

			return
		end

		if s.outfitter_rejected then
			surface.PlaySound("common/wpn_denyselect.wav")

			return
		end

		return line_base.OnMousePressed(s, mc)
	end

	return line
end

local COL_REJECTED = Color(150, 70, 70)
local COL_REJECTED_BG = Color(240, 30, 30, 35)

-- Rejected models: greyed red, not selectable, reasons on right-click and hover
local function rejected_line(list, text, dat)
	local line = list:AddLine(text)

	if dat then
		GUIModelLine(line, dat, true)
		line:SetTooltip(table.concat(UIGetRejectReasons(dat), "\n"))
	else
		line.OnMousePressed = function() end
	end

	for _, col in pairs(line.Columns or {}) do
		col:SetTextColor(COL_REJECTED)
	end

	local paint = line.Paint
	line.Paint = function(s, w, h)
		local r = paint and paint(s, w, h)
		surface.SetDrawColor(COL_REJECTED_BG)
		surface.DrawRect(0, 0, w, h)

		return r
	end

	return line
end

-- Appends the addon's rejected models (at most 30) to a model list
function GUIAddRejectedLines(list)
	local rejected, total = UIGetRejectedModels(30)

	for _, dat in ipairs(rejected) do
		rejected_line(list, L("outfitter_invalidmodel", MDLToUI(dat.Name)), dat)
	end

	if total > #rejected then
		rejected_line(list, L("outfitter_reject_more", total - #rejected))
	end
end
