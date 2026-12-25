-- Only the embedded Workshop window uses this browser.
local DFrame = baseclass.Get("DFrame")
local Browser = {}

local function toolbar_button(parent, dock, icon, on_click)
	local button = parent:Add("DButton")
	button:SetText("")
	button:SetSize(24, 24)
	button:SetIcon("icon16/" .. icon .. ".png")
	button:Dock(dock)
	button.DoClick = on_click

	return button
end

function Browser:Init()
	self:SetVisible(false)
	self:SetSize(ScrW() * 0.9, ScrH() * 0.8)
	self:Center()
	self:SetTitle("#outfitter_workshop")
	self:SetDeleteOnClose(false)
	self:SetSizable(true)
	self.btnMinim:SetDisabled(false)
	self.btnMaxim:SetDisabled(false)

	self.btnMinim.DoClick = function()
		self:Hide()
	end

	self.btnMaxim.DoClick = function()
		self:SetSize(ScrW(), ScrH())
		self:Center()
	end

	local top = self:Add("EditablePanel")
	self.top = top
	top:Dock(TOP)
	top:SetTall(24)

	local browser = self:Add("DHTML")
	self.browser = browser
	browser:Dock(FILL)
	browser:SetFocusTopLevel(true)

	toolbar_button(top, LEFT, "arrow_left", function()
		browser:GoBack()
	end)

	toolbar_button(top, LEFT, "arrow_right", function()
		browser:GoForward()
	end)

	local refresh = toolbar_button(top, LEFT, "arrow_refresh", function()
		if browser:IsLoading() then
			browser:StopLoading()
		else
			browser:Refresh(true)
		end
	end)

	local entry = top:Add("DTextEntry")
	self.entry = entry
	entry:Dock(FILL)

	entry.OnEnter = function()
		self:OpenURL(entry:GetText())
		browser:RequestFocus()
	end

	local status = self:Add("DLabel")
	status:SetText("")
	status:Dock(BOTTOM)

	browser.OnChangeTitle = function(_, title)
		self:SetTitle(title or "#outfitter_workshop")
	end

	browser.OnChangeTargetURL = function(_, url)
		status:SetText(url or "")
	end

	browser.OnBeginLoadingDocument = function(_, url)
		refresh:SetIcon("icon16/cross.png")
		entry:SetText(url)
	end

	browser.OnDocumentReady = function(_, url)
		refresh:SetIcon("icon16/arrow_refresh.png")
		entry:SetText(url)
		self:LoadedURL(url)

		if self.chosen_id then
			self:InjectScripts(browser)
		end
	end

	browser.OnKeyCodePressed = function(_, code)
		if code == KEY_F5 then
			browser:Refresh(true)
		end
	end
end

function Browser:OpenURL(url)
	if not string.match(url, "^https?://") then
		return
	end

	self.browser:StopLoading()
	self.browser:OpenURL(url)
	self.entry:SetText(url)
end

function Browser:Think()
	DFrame.Think(self)

	if input.IsKeyDown(KEY_ESCAPE) then
		self:Hide()
		gui.HideGameUI()
	end
end

function Browser:GetBrowser()
	return self.browser
end

function Browser:Show()
	self:SetVisible(true)
	self:MakePopup()
	self.browser:RequestFocus()
end

vgui.Register("OutfitterBrowser", Browser, "DFrame")
