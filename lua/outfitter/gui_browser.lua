--[=[
local outfitter_debug_cefcheck = CreateClientConVar(
	"outfitter_debug_cefcheck",
	"1",
	true,
	false,
	"Check if the CEF/H.264 codec is installed; if not, open pasted URLs in the Steam overlay instead of mounting them"
)
]=]

local cef_codec_checked
local cef_codec_available
local cef_callbacks

local function finish_codec_check()
	if not cef_callbacks then
		return
	end

	local callbacks = cef_callbacks
	cef_callbacks = nil

	for _, callback in ipairs(callbacks) do
		callback(cef_codec_available)
	end
end

local function run_cef_codec_check()
	if not (BRANCH == "x86-64" or system.IsWindows()) then
		cef_codec_available = false
		finish_codec_check()

		return
	end

	local panel = vgui.Create("DHTML", nil, "outfitter_cef_codec_check")
	panel:SetSize(32, 32)
	panel:SetKeyboardInputEnabled(false)
	panel:SetMouseInputEnabled(false)

	panel.Paint = function()
		return true
	end

	panel.RemoveWhileHidden = function()
		if not IsValid(panel) then
			return
		end

		panel:SetVisible(false)
		panel:Remove()
	end

	timer.Create("outfitter_cef_codec_check_timeout", 8, 1, function()
		if cef_codec_available == nil then
			cef_codec_available = false
			panel:RemoveWhileHidden()
			finish_codec_check()
		end
	end)

	panel:SetHTML("")

	panel.OnDocumentReady = function()
		if cef_codec_available ~= nil then
			panel:RemoveWhileHidden()

			return
		end

		panel:AddFunction("gmod", "getCodecStatus", function(codec_status)
			if cef_codec_available ~= nil then
				return
			end

			timer.Remove("outfitter_cef_codec_check_timeout")
			cef_codec_available = tobool(codec_status)
			panel:RemoveWhileHidden()
			finish_codec_check()
		end)

		panel:QueueJavascript([[gmod.getCodecStatus(document.createElement("video").canPlayType('video/mp4; codecs="avc1.42E01E, mp4a.40.2"') == "probably")]])
	end
end

-- Direct GMA downloads bypass the browser and its codec check.
function outfitter.IsDirectGMAURL(url)
	return outfitter.IsHTTPURL(url) and string.find(string.match(string.lower(url), "^[^?#]*") or "", "%.gma$") ~= nil
end

function outfitter.CheckCEFCodec(callback)
	if cef_codec_available ~= nil then
		if callback then
			callback(cef_codec_available)
		end

		return
	end

	if callback then
		cef_callbacks = cef_callbacks or {}
		cef_callbacks[#cef_callbacks + 1] = callback
	end

	if not cef_codec_checked then
		cef_codec_checked = true
		run_cef_codec_check()
	end
end

hook.Add("PreRender", "outfitter", function()
	hook.Remove("PreRender", "outfitter")
	outfitter.CheckCEFCodec()
end)

local Panel = {}

local arrow_material = Material("icon16/arrow_up.png")

local function workshop_url(query)
	local terms = "playermodel"

	if query and query ~= "" then
		local encoded = string.gsub(query, "[^%w%-_%.~]", function(char)
			return string.format("%%%02X", string.byte(char))
		end)

		terms = terms .. "+" .. encoded
	end

	return "https://steamcommunity.com/workshop/browse/?appid=4000&searchtext="
		.. terms
		.. "&childpublishedfileid=0&browsesort=trend&section=readytouseitems&requiredtags%5B%5D=Model"
end

function Panel:Init()
	local hint = vgui.Create("DLabel", self, "msg")
	hint:Dock(TOP)
	hint:SetText("#outfitter_urlmsg")

	local choose_button = vgui.Create("DButton", self.top, "choose button")

	self.chooseb = choose_button
	choose_button:Dock(RIGHT)
	choose_button:SetIcon("icon16/accept.png")
	choose_button:SetText("#outfitter_select")
	choose_button:SizeToContents()

	choose_button:SetWidth(math.min(choose_button:GetSize(), 256) + 32)
	choose_button:SetEnabled(false)
	choose_button:SetZPos(100)
	choose_button:NoClipping(false)

	choose_button.PaintOver = function(button, w, h)
		if button:IsEnabled() then
			DisableClipping(true)

			surface.SetDrawColor(30, 255, 0, 30)
			surface.DrawRect(0, 0, w, h)
			surface.SetDrawColor(66, 255, 22, 255 * 0.5 + 255 * 0.3 * (math.sin(RealTime() * 7) > 0.3 and 1 or -1))

			surface.DrawOutlinedRect(-1, -1, w + 2, h + 2)
			surface.DrawOutlinedRect(0, 0, w, h)

			surface.SetDrawColor(255, 255, 255, 255)
			surface.SetMaterial(arrow_material)
			local icon_size = 32
			surface.DrawTexturedRect(w * 0.5 - icon_size * 0.5, h - 2 + math.sin(RealTime() * 7) * 4, icon_size, icon_size)

			DisableClipping(false)
		end
	end

	choose_button.DoClick = function()
		self:WSChoose()
	end

	self:GetBrowser():AddFunction("gmod", "wssubscribe", function()
		self:WSChoose()
	end)
end

function Panel:WSChoose()
	self:Hide()

	if self.chosen_id then
		surface.PlaySound("npc/vort/claw_swing1.wav")
		outfitter.UIChoseWorkshop(self.chosen_id, self.returntoui, true)
	end
end

function Panel:LoadedURL(url, _)
	if not url or url == "" then
		return
	end

	local id = outfitter.UrlToWorkshopID(url)
	self.chooseb:SetEnabled(id and true or false)
	self.chosen_id = tonumber(id)
end

function Panel:InjectScripts(browser)
	local label = string.JavascriptSafe(outfitter.L("outfitter_select"))
	browser:QueueJavascript(string.format(
		[[
		window.SubscribeItem = function() { gmod.wssubscribe(); };
		var button = document.getElementById("SubscribeItemOptionAdd");

		if (button) button.innerText = "%s";
	]],
		label
	))
end

function Panel:Show(query, return_to_ui)
	self.returntoui = return_to_ui

	local should_load = not self.already_loaded or (query and query ~= "")
	self.already_loaded = true

	local url = workshop_url(query)

	if should_load then
		self:OpenURL(url)
	end

	self.BaseClass.Show(self)
end

function Panel:CheckEntryURLChange()
	local address = self.entry and self.entry:GetValue()

	if not address then
		return
	end

	if address ~= self.lasttextobserved then
		self.lasttextobserved = address
		local id = outfitter.UrlToWorkshopID(address)

		self.chooseb:SetEnabled(id and true or false)
		self.chosen_id = tonumber(id)
	end
end

function Panel:Think()
	self.BaseClass.Think(self)
	self:CheckEntryURLChange()
end

vgui.Register("outfitter", Panel, "OutfitterBrowser")

outfitter.m_vModelDlg = NULL

function outfitter.GUIWantChangeModel(query, return_to_ui)
	local function open_browser()
		if not IsValid(outfitter.m_vModelDlg) then
			local dialog = vgui.Create("outfitter", nil, "outfitter")
			outfitter.m_vModelDlg = dialog
		end

		outfitter.m_vModelDlg:Show(query, return_to_ui)

		return outfitter.m_vModelDlg
	end

	--[=[
	if not outfitter_debug_cefcheck:GetBool() then
		return open_browser()
	end
	]=]

	outfitter.CheckCEFCodec(function(codec_ok)
		if codec_ok then
			open_browser()
		else
			outfitter.dbg("CEF codec not installed, opening workshop in Steam overlay")
			gui.OpenURL(workshop_url(query), true)

			if return_to_ui then
				outfitter.GUIOpen()
			end
		end
	end)
end
