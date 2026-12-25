local Tag = "outfitter"
module(Tag, package.seeall)

local outfitter_debug_cefcheck = CreateClientConVar("outfitter_debug_cefcheck", "1", true, false, "Check if the CEF/H.264 codec is installed; if not, open pasted URLs in the Steam overlay instead of mounting them")

local cef_codec_checked
local cef_codec_available
local cef_callbacks

local function CEFCodecCheckFinish()
	if not cef_callbacks then return end
	local cbs = cef_callbacks
	cef_callbacks = nil
	for _, cb in ipairs(cbs) do
		cb(cef_codec_available)
	end
end

local function RunCEFCodecCheck()
	if not (BRANCH == "x86-64" or system.IsWindows()) then
		cef_codec_available = false
		CEFCodecCheckFinish()
		return
	end

	local panel = vgui.Create("DHTML", nil, "outfitter_cef_codec_check")
	panel:SetSize(32, 32)
	panel:SetKeyboardInputEnabled(false)
	panel:SetMouseInputEnabled(false)
	panel.Paint = function() return true end

	panel.RemoveWhileHidden = function()
		if not IsValid(panel) then return end
		panel:SetVisible(false)
		panel:Remove()
	end

	local timeout_timer = "outfitter_cef_codec_check_timeout"
	timer.Create(timeout_timer, 8, 1, function()
		if cef_codec_available == nil then
			cef_codec_available = false
			panel:RemoveWhileHidden()
			CEFCodecCheckFinish()
		end
	end)

	panel:SetHTML("")

	panel.OnDocumentReady = function()
		if cef_codec_available ~= nil then
			panel:RemoveWhileHidden()
			return
		end
		panel:AddFunction("gmod", "getCodecStatus", function(codecStatus)
			if cef_codec_available ~= nil then return end
			timer.Remove(timeout_timer)
			cef_codec_available = tobool(codecStatus)
			panel:RemoveWhileHidden()
			CEFCodecCheckFinish()
		end)
		panel:QueueJavascript([[gmod.getCodecStatus(document.createElement("video").canPlayType('video/mp4; codecs="avc1.42E01E, mp4a.40.2"') == "probably")]])
	end
end

-- Direct .gma download links are mounted, never shown in a browser, so the CEF codec check does not apply
function IsDirectGMAURL(url)
	return IsHTTPURL(url) and (url:lower():match("^[^?#]*") or ""):find("%.gma$") ~= nil
end

function CheckCEFCodec(cb)
	if cef_codec_available ~= nil then
		if cb then cb(cef_codec_available) end
		return
	end
	if cb then
		cef_callbacks = cef_callbacks or {}
		cef_callbacks[#cef_callbacks + 1] = cb
	end
	if not cef_codec_checked then
		cef_codec_checked = true
		RunCEFCodecCheck()
	end
end

hook.Add("PreRender", Tag, function()
	hook.Remove("PreRender", Tag)
	CheckCEFCodec()
end)

-- GUIWantChangeModel
local PANEL = {}

local matUp = Material "icon16/arrow_up.png"

local function WorkshopBrowseURL(str)
	local url = 'http://steamcommunity.com/workshop/browse/?appid=4000&searchtext=playermodel&childpublishedfileid=0&browsesort=trend&section=readytouseitems&requiredtags%5B%5D=Model'
	if str then
		str = tostring(str)
		str = #str > 0 and str
		if str then
			str = string.urlencode and string.urlencode(str) or str
			url = 'http://steamcommunity.com/workshop/browse/?appid=4000&searchtext=playermodel+' ..
			str .. '&childpublishedfileid=0&browsesort=trend&section=readytouseitems&requiredtags%5B%5D=Model'
		end
	end
	return url
end

function PANEL:Init()
	local txt = vgui.Create('DLabel', self, 'msg')
	txt:Dock(TOP)
	txt:SetText "#outfitter_urlmsg"
	local b = vgui.Create('DButton', self.top, 'choose button')

	self.chooseb = b
	b:Dock(RIGHT)
	b:SetIcon("icon16/accept.png")
	b:SetText "#select_character"
	b:SizeToContents()

	b:SetWidth(math.min(b:GetSize(), 256) + 32)
	b:SetEnabled(false)
	b:SetZPos(100)
	b:SetCookieName("ofchoosewsbutn")
	b.hideusehint = b:GetCookie("hideusehint")
	b:NoClipping(false)
	b.PaintOver = function(b, w, h)
		if b:IsEnabled() then
			DisableClipping(true)

			surface.SetDrawColor(30, 255, 0, 30)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(66, 255, 22, 255 * .5 + 255 * .3 * (math.sin(RealTime() * 7) > 0.3 and 1 or -1))
			surface.SetDrawColor(66, 255, 22, 255 * .5 + 255 * .3 * (math.sin(RealTime() * 7) > 0.3 and 1 or -1))

			surface.DrawOutlinedRect(-1, -1, w + 2, h + 2)
			surface.DrawOutlinedRect(0, 0, w, h)


			surface.SetDrawColor(255, 255, 255, 255)
			surface.SetMaterial(matUp)
			local sz = 32
			surface.DrawTexturedRect(w * .5 - sz * .5, h - 2 + math.sin(RealTime() * 7) * 4, sz, sz)

			DisableClipping(false)
		end
	end

	b.DoClick = function(b, mc)
		b.hideusehint = true
		b:SetCookie("hideusehint", '1')
		self:WSChoose()
	end
	self:GetBrowser():AddFunction("gmod", "wssubscribe", function() self:WSChoose() end)
end

function PANEL:WSChoose()
	self:Hide()
	if self.chosen_id then
		surface.PlaySound "npc/vort/claw_swing1.wav"
		UIChoseWorkshop(self.chosen_id, self.returntoui, true)
	end
end

function PANEL:LoadedURL(url, title)
	self.BaseClass.LoadedURL(self, url, title)
	if not url or url == "" then return end

	-- sharedfiles/filedetails/?id=422403917&searchtext=playermodel

	local id = UrlToWorkshopID(url)
	self.chooseb:SetEnabled(id and true or false)
	self.chosen_id = tonumber(id)
	--print(id)
end

function PANEL:InjectScripts(browser)
	--dbg("Injecting browser code",browser or "NOBROWSER")
	browser:QueueJavascript [[

			function SubscribeItem() {
				gmod.wssubscribe();
			};

			setTimeout(function() {
				function SubscribeItem() {
					gmod.wssubscribe();
				};

				var sub = document.getElementById("SubscribeItemOptionAdd");
				if (sub) {
					sub.innerText = "Select";
				};
			}, 0);

		]]
end

function PANEL:Show(str, returntoui)
	self.returntoui = returntoui

	local dourl = not self.already_loaded
	self.already_loaded = true

	local url = WorkshopBrowseURL(str)

	if dourl then
		self:OpenURL(url)
	end
	self.BaseClass.Show(self)
end

function PANEL:CheckEntryURLChange()
	if self.chooseb:IsEnabled() then return end
	local txt = self.entry and self.entry:GetValue()
	if not txt then return end
	if txt ~= self.lasttextobserved then
		self.lasttextobserved = txt
		local id = UrlToWorkshopID(txt)
		--print("checked entry, found",id,"from",txt)
		self.chooseb:SetEnabled(id and true or false)
		self.chosen_id = tonumber(id)
	end
end

function PANEL:Think()
	self.BaseClass.Think(self)
	self:CheckEntryURLChange()
end

vgui.Register(Tag, PANEL, 'custombrowser')

m_vModelDlg = NULL
function GUIWantChangeModel(str, returntoui)
	local openbrowser = function()
		if not ValidPanel(m_vModelDlg) then
			local d = vgui.Create(Tag, nil, Tag)
			m_vModelDlg = d
		end

		m_vModelDlg:Show(str, returntoui)

		return m_vModelDlg
	end
	if not outfitter_debug_cefcheck:GetBool() then
		return openbrowser()
	end
	CheckCEFCodec(function(codec_ok)
		if codec_ok then
			openbrowser()
		else
			dbg("CEF codec not installed, opening workshop in Steam overlay")
			gui.OpenURL(WorkshopBrowseURL(str), true)
			if returntoui then
				GUIOpen()
			end
		end
	end)
end
