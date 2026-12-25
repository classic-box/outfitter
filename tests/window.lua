-- Instantiate the classic window without a renderer and exercise its size buttons.
local Panel = {}

function Panel:SetSize(width, height)
	self.width, self.height = width, height
end

function Panel:GetChildren()
	return self.children
end

function Panel:IsVisible()
	return true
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
dialog:Hide()
outfitter.m_vGUIDlg = nil
