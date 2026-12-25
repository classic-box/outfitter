local Tag = "outfitter"
module(Tag, package.seeall)

local RADIO_FONT = "BudgetLabel"

local CCHECKED = Color(111, 255, 111, 255)
local CSTROKE  = Color(200, 200, 200, 255)
local CBGON    = Color(55, 55, 55, 255)
local CBGSEL   = Color(70, 100, 70, 255)

local function text_height(s, width)
	surface.SetFont(RADIO_FONT)
	local _, fh = surface.GetTextSize("Ay")
	if fh <= 0 then fh = 13 end
	if width <= 10 then width = 100 end
	local lines = 0
	for _, para in ipairs(string.Explode("\n", s or "")) do
		local lw, count = 0, 1
		local first = true
		for _, word in ipairs(string.Explode(" ", para)) do
			local ww = surface.GetTextSize(word)
			local sp = surface.GetTextSize(" ")
			if not first and lw + ww + sp > width then
				count = count + 1
				lw = ww
			else
				lw = lw + ww + sp
			end
			first = false
		end
		lines = lines + count
	end
	return lines * fh
end

local PANEL = {}
function PANEL:Init()
	self.checked = false
	self:SetCursor("hand")
	self:SetTall(20)
	self.lbl = vgui.Create("DLabel", self, "radio label")
	self.lbl:Dock(FILL)
	self.lbl:DockMargin(18, 1, 4, 1)
	self.lbl:SetFont(RADIO_FONT)
	self.lbl:SetWrap(true)
end

function PANEL:SetDescription(s)
	self.d = s or ""
	self.lbl:SetText(self.d)
	self:SetTooltip(self.d)
end

function PANEL:SetChecked(checked)
	self.checked = checked
end

function PANEL:OnMousePressed(mc)
	if mc ~= MOUSE_LEFT then return end
	surface.PlaySound("ui/buttonclick.wav")
	self:GetParent():SetChecked(self.n)
end

function PANEL:PerformLayout(w, h)
	self.lbl:SetSize(w, h)
end

function PANEL:Paint(w, h)
	draw.RoundedBox(3, 0, 0, w, h, self.checked and CBGSEL or CBGON)
	if self.checked then
		surface.SetDrawColor(CCHECKED)
		surface.DrawRect(2, 2, 8, 8)
	end
end
local radiobtn = vgui.RegisterTable(PANEL, "EditablePanel")





local PANEL = {}
function PANEL:Init()
	self.radios = self.radios or {}
end

function PANEL:OnSelected(n, pnl)
end

function PANEL:SetText(t)
	if not self.header then
		self.header = vgui.Create("DLabel", self, "group header")
		self.header:Dock(TOP)
		self.header:DockMargin(2, 4, 2, 2)
		self.header:SetFont(RADIO_FONT)
		self.header:SetWrap(true)
		self.header:SetAutoStretchVertical(true)
	end
	self.header:SetText(t)
	self:InvalidateLayout()
end

function PANEL:AddOption(description, letter)
	self.n = (self.n or 0) + 1
	local n = self.n

	local pnl = vgui.CreateFromTable(radiobtn, self, 'radiolist')
	pnl.n = n
	pnl:SetDescription(description == "" and L("outfitter_bg_none") or description)
	pnl:Dock(TOP)
	pnl:DockMargin(2, 1, 2, 1)

	self.radios = self.radios or {}
	self.radios[n] = pnl
	return n, pnl
end

-- silent: only show n as checked (initial state), don't fire OnSelected
function PANEL:SetChecked(n, silent)
	for k, v in next, self.radios do
		v:SetChecked(k == n)
	end
	if silent then return end
	self:OnSelected(n)
end

function PANEL:PerformLayout(w, h)
	local t = 0
	if IsValid(self.header) then
		self.header:SetWide(w)
		t = t + self.header:GetTall() + 6
	end
	for k, v in next, self.radios do
		v:SetTall(math.max(20, text_height(v.d, w) + 4))
		t = t + v:GetTall() + 2
	end
	self:SetTall(t)
end

vgui.Register('OFRadioButton', PANEL, "EditablePanel")

local PrettyName = function(name)
	name = name and name:gsub("%.smd$", "") or ""
	name = name:gsub("([a-z0-9])([A-Z])([a-z])",
		function(q, a, b)
			return q .. ' ' .. a:lower() .. b
		end)
	name = name:gsub("[_%.%-]", " ")
	name = name:gsub("(%s)%s*", "%1")
	return name
end






local PANEL = {}
function PANEL:Init()
end

function PANEL:Think()
end

function PANEL:Clear()
	for k, v in next, self:GetChildren() do v:Remove() end
end

function PANEL:Refresh()
	self:Clear()
	dbg("self.model")
	local a = mdlinspect.Open(self.model)
	a:ParseHeader()
	local parts = a:BodyPartsEx()
	self.parts = parts

	self.skins = a:ParseSkins() or {}
    a:Close()

	self:CreatePanels()
	self:InvalidateLayout()
end

function PANEL:UpdateBG()
	local t = {}
	for k, v in next, self.parts do
		if v.n then
			t[#t + 1] = ("%s=%s"):format(v.name, v.n)
		end
	end

	RunConsoleCommand("outfitter_bodygroups_set", table.concat(t, ","))
end

function PANEL:OnSelected(part, n)
	part.n = n
	self:UpdateBG()
end

function PANEL:CreatePanels()
	local pl = LocalPlayer()
	local on_model = pl:GetModel() == self.model

	-- skin (option n is skin n - 1)
	local r = self:Add("OFRadioButton")
	r.OnSelected = function(r, n)
		local setskin_id = n - 1
		RunConsoleCommand("outfitter_skin_set", tostring(setskin_id))
		LocalPlayer().outfitter_skin = setskin_id
	end

	r:SetText("#outfitter_skin")
	r:Dock(TOP)
	r:SizeToContents()

	for id, skindata in pairs(self.skins) do
		local name = skindata[1] and skindata[1][1]
        if not name or name == "" or name:lower() == "skin" then name = L("outfitter_skin_n", id) end
        r:AddOption(name, tostring(id - 1))
	end

	local skin = on_model and pl:GetSkin() or (pl.outfitter_skin or 0)
	r:SetChecked(skin + 1, true)

	local divider = self:Add("EditablePanel")
	divider:SetSize(1, 16)
	divider:Dock(TOP)
	-- bodygroups
	local activeBodyGroups = LocalPlayer().outfitter_bodygroups or {}

	for k, part in next, self.parts do
		if #part.models >= 2 then

		local r = self:Add("OFRadioButton")
		r.OnSelected = function(r, n) self:OnSelected(part, n - 1) end

		r:SetText(PrettyName(part.name))
		r:Dock(TOP)

		local n = 0
		for k, partmdl in next, part.models do
			local name = PrettyName(partmdl.name)
			if name ~= "" then
				n = n + 1
			end
			r:AddOption(name == "" and L("outfitter_bg_none") or name, name == "" and "" or n)
		end

		-- show what is actually worn (autowear only restores the bodygroup data, not activeBodyGroups)
		local current = on_model and pl:GetBodygroup(k - 1) or (activeBodyGroups[part.name] or 0)
		part.n = current
		r:SetChecked(current + 1, true)
		end
	end
end

function PANEL:SetModel(mdl)
	self.model = mdl
	if not mdl then return end
	self:Refresh()
end

function PANEL:PerformLayout()
	self:SizeToChildren(false, true)
end

bodygroups_factor = vgui.RegisterTable(PANEL, "EditablePanel")
