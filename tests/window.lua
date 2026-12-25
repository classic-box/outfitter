-- Exercise the classic window and history selection without a renderer.
local Panel = {}

function Panel:SetSize(width, height)
	self.width, self.height = width, height
end

function Panel:GetChildren()
	return table.Copy(self.children)
end

function Panel:SetVisible(visible)
	self.visible = visible
end

function Panel:IsVisible()
	return self.visible ~= false
end

function Panel:SetFont(font)
	self.font = font
end

function Panel:SetText(text)
	self.text = text
end

function Panel:AddLine()
	local row = self:Add("DListView_Line")
	row.index = #self.children

	return row
end

function Panel:SelectItem(row)
	self:OnRowSelected(row.index, row)
end

function Panel:Clear()
	self.children = {}
end

function Panel:Remove()
	self.removed = true

	for index, child in ipairs(self.parent.children) do
		if child == self then
			table.remove(self.parent.children, index)

			return
		end
	end
end

function Panel:GetParent()
	return self.parent
end

function Panel:Add(class)
	return vgui.Create(class, self)
end

function Panel:SetConVar(name)
	assert(GetConVar(name), name)
end

function Panel:AddSheet(title)
	self.tabs[#self.tabs + 1] = title
end

local function noop() end

local function new_panel(parent, class)
	local panel = { children = {}, parent = parent, tabs = {} }
	setmetatable(panel, {
		__index = function(_, key)
			if class and class[key] then
				return class[key]
			end

			if Panel[key] then
				return Panel[key]
			end

			if key ~= "Label" and string.match(key, "^[A-Z]") then
				return noop
			end
		end,
	})

	if parent then
		table.insert(parent.children, panel)
	end

	return panel
end

function vgui.Create(name, parent)
	if name == "OFRadioButton" then
		return vgui.CreateFromTable(vgui.controls[name], parent)
	end

	local panel = new_panel(parent)

	if name == "DNumSlider" or name == "DCheckBoxLabel" then
		panel.Label = new_panel(panel)
	end

	return panel
end

function vgui.CreateFromTable(class, parent)
	local panel = new_panel(parent, class)

	if not parent then
		panel.btnMinim = new_panel(panel)
		panel.btnMaxim = new_panel(panel)
		panel.lblTitle = new_panel(panel)
	end

	if class.Init then
		panel:Init()
	end

	return panel
end

surface = { PlaySound = noop }
game.SinglePlayer = function()
	return false
end

math.Round = math.floor
local dialog = outfitter.GUIOpen()
assert(dialog.width == 377 and dialog.height == 490)
assert(#dialog.content.sheet.tabs == 4)
dialog.btnMaxim.DoClick()
assert(dialog.width == 740 and dialog.height == 490)
dialog.btnMinim.DoClick()
assert(dialog.width == 377 and dialog.height == 490)
local me = LocalPlayer()
me.GetName = function()
	return "test"
end
me.SteamID64 = function()
	return "12345"
end
steamworks.RequestPlayerInfo = noop

local content = dialog.content
content.infopanel:Think()
local scroll = content.aboutpnl.children[1].children[1]
assert(scroll.children[1].font == "DermaDefaultBold")

local addon = outfitter
local first = "models/player/first.mdl"
local second = "models/player/second.mdl"
local original_open = mdlinspect.Open
local original_fetch = addon.FetchOutfit
local original_mount = addon.coMountWS
local original_lookup = addon.co_steamworks_FileInfo
local original_exists = file.Exists
local loads = 0

mdlinspect.Open = function(path)
	loads = loads + 1

	return {
		ParseHeader = function()
			return true
		end,
		BodyPartsEx = function()
			if path == first then
				return {}
			end

			return {
				{ name = "base", models = { {} } },
				{ name = "hat", models = { { name = "off" }, { name = "on" } } },
			}
		end,
		ParseSkins = function()
			return path == first and { {}, {} } or { {}, {}, {} }
		end,
		Close = noop,
	}
end

file.Exists = function(path)
	return path == first or path == second
end

addon.FetchOutfit = function()
	return { path = "test.gma", models = { { Name = first }, { Name = second } }, extra = { hands = {} } }
end
addon.coMountWS = function()
	addon.co.waittick()

	return true
end
addon.co_steamworks_FileInfo = noop
GetConVar("outfitter_allow_dependencies"):SetInt(0)
chat = { AddText = noop }
notification = { AddLegacy = noop }
net.Start = noop
net.WriteUInt = noop
net.SendToServer = noop
RunConsoleCommand = noop
me.ResetHull = noop
me.GetNWBool = noop
me.GetSkin = function(self)
	return self.skin
end
me.GetModel = function(self)
	return self.model
end
me.SetModel = function(self, path)
	self.model = path
end
me.GetBodygroup = function(self, index)
	assert(index == 1)
	return self.hat
end

-- The server still has the first model while the client previews another history item.
me.model = first
me.enforce_model = first
me.skin = 1
me.hat = 0
me:OutfitSetInfo(first, "12345", 1)
local submitted = assert(addon.EncodeOW(first, "12345"))
player.ModifyNetData(me:UserID(), "OF", submitted)
addon.GUIAddHistory("12345", "test", second)
local editor = content.bg_edit
assert(editor.model == first and editor.skin_options.radios[2].checked)
local previous = editor.skin_options
MOUSE_LEFT = 107
content.mdlhist.children[1]:OnMousePressed(MOUSE_LEFT)
timer.flush()
assert(me:GetNetData("OF") == submitted)
assert(editor.model == second and previous.removed)
assert(#editor.skin_options.radios == 3 and editor.skin_options.radios[1].checked)
assert(editor.group_options[2].radios[1].checked)

-- A later replicated change should update the checks without reloading the MDL or sending commands.
me.skin = 2
me.hat = 1
RunConsoleCommand = function()
	error("refresh submitted a change")
end
editor:Think()
assert(editor.skin_options.radios[3].checked and editor.group_options[2].radios[2].checked)
dialog:Hide()
addon.GUIOpen()
assert(loads == 2 and me:GetNetData("OF") == submitted)
assert(editor.skin_options.radios[3].checked and editor.group_options[2].radios[2].checked)

-- Clicking an option should not be undone by a stale server value on the next frame.
local edits = 0
RunConsoleCommand = function(command)
	assert(command == "outfitter_bodygroups_set")
	edits = edits + 1
end
editor.group_options[2]:SetChecked(1)
editor:SyncSelection()
assert(edits == 1 and editor.group_options[2].radios[1].checked)

-- A one-model history item auto-selects before its asynchronous apply finishes.
RunConsoleCommand = noop
addon.FetchOutfit = function()
	return { path = "other.gma", models = { { Name = first } }, extra = { hands = {} } }
end
addon.GUIAddHistory("98765", "other", first)
content.mdlhist.children[2]:OnMousePressed(MOUSE_LEFT)
timer.flush()
assert(editor.model == first and #editor.skin_options.radios == 2)
assert(not next(editor.group_options) and editor.skin_options.radios[1].checked)
assert(me:GetNetData("OF") == submitted and loads == 3)

me.enforce_model = nil
me:OutfitSetInfo(nil)
hook.Run("OutfitApply", me, "", "")
assert(not editor:IsVisible() and content.bg_edit_disabled:IsVisible())
dialog:Hide()
addon.m_vGUIDlg = nil
player.ModifyNetData(me:UserID(), "OF", nil)
addon.GUIClearHistory()
GetConVar("outfitter_allow_dependencies"):SetInt(1)
mdlinspect.Open = original_open
addon.FetchOutfit = original_fetch
addon.coMountWS = original_mount
addon.co_steamworks_FileInfo = original_lookup
file.Exists = original_exists
RunConsoleCommand = noop
