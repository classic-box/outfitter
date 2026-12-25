local RADIO_FONT = "BudgetLabel"

local CHECKED_COLOR = Color(111, 255, 111, 255)

local OPTION_COLOR = Color(55, 55, 55, 255)
local SELECTED_COLOR = Color(70, 100, 70, 255)

local function text_height(text, width)
	surface.SetFont(RADIO_FONT)
	local _, font_height = surface.GetTextSize("Ay")

	if font_height <= 0 then
		font_height = 13
	end

	if width <= 10 then
		width = 100
	end

	local lines = 0
	local space_width = surface.GetTextSize(" ")

	for _, paragraph in ipairs(string.Explode("\n", text or "")) do
		local line_width, count = 0, 1
		local first = true

		for _, word in ipairs(string.Explode(" ", paragraph)) do
			local word_width = surface.GetTextSize(word)

			if not first and line_width + word_width + space_width > width then
				count = count + 1
				line_width = word_width
			else
				line_width = line_width + word_width + space_width
			end

			first = false
		end

		lines = lines + count
	end

	return lines * font_height
end

local RadioOption = {}

function RadioOption:Init()
	self.checked = false
	self:SetCursor("hand")
	self:SetTall(20)
	self.lbl = vgui.Create("DLabel", self, "radio label")
	self.lbl:Dock(FILL)
	self.lbl:DockMargin(18, 1, 4, 1)
	self.lbl:SetFont(RADIO_FONT)
	self.lbl:SetWrap(true)
end

function RadioOption:SetDescription(text)
	self.d = text or ""
	self.lbl:SetText(self.d)
	self:SetTooltip(self.d)
end

function RadioOption:SetChecked(checked)
	self.checked = checked
end

function RadioOption:OnMousePressed(button)
	if button ~= MOUSE_LEFT then
		return
	end

	surface.PlaySound("ui/buttonclick.wav")
	self:GetParent():SetChecked(self.n)
end

function RadioOption:PerformLayout(w, h)
	self.lbl:SetSize(w, h)
end

function RadioOption:Paint(w, h)
	draw.RoundedBox(3, 0, 0, w, h, self.checked and SELECTED_COLOR or OPTION_COLOR)

	if self.checked then
		surface.SetDrawColor(CHECKED_COLOR)
		surface.DrawRect(2, 2, 8, 8)
	end
end

local radio_factory = vgui.RegisterTable(RadioOption, "EditablePanel")

local RadioGroup = {}

function RadioGroup:Init()
	self.radios = self.radios or {}
end

function RadioGroup:OnSelected(_, _) end

function RadioGroup:SetText(text)
	if not self.header then
		self.header = vgui.Create("DLabel", self, "group header")
		self.header:Dock(TOP)
		self.header:DockMargin(2, 4, 2, 2)
		self.header:SetFont(RADIO_FONT)
		self.header:SetWrap(true)
		self.header:SetAutoStretchVertical(true)
	end

	self.header:SetText(text)
	self:InvalidateLayout()
end

function RadioGroup:AddOption(description)
	local index = #self.radios + 1

	local option = vgui.CreateFromTable(radio_factory, self, "radiolist")
	option.n = index
	option:SetDescription(description == "" and outfitter.L("outfitter_bg_none") or description)
	option:Dock(TOP)
	option:DockMargin(2, 1, 2, 1)

	self.radios[index] = option

	return index, option
end

-- Synchronizing with the player must not submit a new choice.
function RadioGroup:SetChecked(selected_index, silent)
	for index, option in ipairs(self.radios) do
		option:SetChecked(index == selected_index)
	end

	if silent then
		return
	end

	self:OnSelected(selected_index)
end

function RadioGroup:PerformLayout(w, _)
	local height = 0

	if IsValid(self.header) then
		self.header:SetWide(w)
		height = height + self.header:GetTall() + 6
	end

	for _, option in ipairs(self.radios) do
		option:SetTall(math.max(20, text_height(option.d, w) + 4))
		height = height + option:GetTall() + 2
	end

	self:SetTall(height)
end

vgui.Register("OFRadioButton", RadioGroup, "EditablePanel")

local function pretty_name(name)
	name = name and string.gsub(name, "%.smd$", "") or ""
	name = string.gsub(name, "([a-z0-9])([A-Z])([a-z])", function(previous, upper, lower)
		return previous .. " " .. string.lower(upper) .. lower
	end)

	name = string.gsub(name, "[_%.%-]", " ")
	name = string.gsub(name, "(%s)%s*", "%1")

	return name
end

local Bodygroups = {}

function Bodygroups:Clear()
	self.skin_options = nil
	self.group_options = nil
	self.last_skin = nil
	self.parts = nil
	self.skins = nil

	for _, child in ipairs(self:GetChildren()) do
		child:Remove()
	end
end

function Bodygroups:Refresh()
	self:Clear()

	local model = mdlinspect.Open(self.model)

	if not model then
		return
	end

	if not model:ParseHeader() then
		model:Close()

		return
	end

	self.parts = model:BodyPartsEx()
	self.skins = model:ParseSkins() or {}
	model:Close()

	self:CreatePanels()
	self:InvalidateLayout()
end

function Bodygroups:UpdateBG()
	local settings = {}

	for _, part in ipairs(self.parts) do
		if part.n then
			settings[#settings + 1] = string.format("%s=%s", part.name, part.n)
		end
	end

	RunConsoleCommand("outfitter_bodygroups_set", table.concat(settings, ","))
end

function Bodygroups:OnSelected(part, value)
	part.n = value
	self:UpdateBG()
end

function Bodygroups:CreatePanels()
	local skins = self:Add("OFRadioButton")
	self.skin_options = skins
	self.group_options = {}

	skins.OnSelected = function(_, index)
		local skin_id = index - 1
		RunConsoleCommand("outfitter_skin_set", tostring(skin_id))
		LocalPlayer().outfitter_skin = skin_id
	end

	skins:SetText("#outfitter_skin")
	skins:Dock(TOP)
	skins:SizeToContents()

	for id, skin_data in ipairs(self.skins) do
		local name = skin_data[1] and skin_data[1][1]

		if not name or name == "" or string.lower(name) == "skin" then
			name = outfitter.L("outfitter_skin_n", id)
		end

		skins:AddOption(name)
	end

	local divider = self:Add("EditablePanel")
	divider:SetSize(1, 16)
	divider:Dock(TOP)

	for index, part in ipairs(self.parts) do
		if #part.models >= 2 then
			local options = self:Add("OFRadioButton")
			self.group_options[index] = options

			options.OnSelected = function(_, option_index)
				self:OnSelected(part, option_index - 1)
			end

			options:SetText(pretty_name(part.name))
			options:Dock(TOP)

			for _, part_model in ipairs(part.models) do
				options:AddOption(pretty_name(part_model.name))
			end
		end
	end

	self:SyncSelection()
end

-- Skin and bodygroup updates can arrive after the local model change.
function Bodygroups:SyncSelection(force)
	local client = LocalPlayer()

	if not self.skin_options or not IsValid(client) then
		return
	end

	local current = client:GetModel()

	if not current or (current ~= self.model and string.lower(current) ~= string.lower(self.model)) then
		return
	end

	local skin = client:GetSkin()

	if force or skin ~= self.last_skin then
		self.last_skin = skin
		self.skin_options:SetChecked(skin + 1, true)
	end

	for index, options in pairs(self.group_options) do
		local part = self.parts[index]
		local value = client:GetBodygroup(index - 1)

		-- Keep local edits while the server is still reporting the previous value.
		if force or value ~= part.last_value then
			part.last_value = value
			part.n = value
			options:SetChecked(value + 1, true)
		end
	end
end

function Bodygroups:Think()
	local now = RealTime()

	if now >= (self.next_sync or 0) then
		self.next_sync = now + 0.1
		self:SyncSelection()
	end
end

function Bodygroups:SetModel(model)
	if model and model == self.model and self.skin_options then
		self:SyncSelection(true)

		return true
	end

	self.model = model

	if not model then
		self:Clear()

		return false
	end

	self:Refresh()

	return self.skin_options ~= nil
end

function Bodygroups:PerformLayout()
	self:SizeToChildren(false, true)
end

outfitter.bodygroups_factor = vgui.RegisterTable(Bodygroups, "EditablePanel")
