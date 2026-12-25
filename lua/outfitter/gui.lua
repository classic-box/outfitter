CreateClientConVar("outfitter_gui_focusdim", "0", true, false, outfitter.L("outfitter_dimguitip"))
local DFrame = baseclass.Get("DFrame")
local DButton = baseclass.Get("DButton")
local DPanel = baseclass.Get("DPanel")
local Content = {}

local function build_settings(settings_panel)
	local function add_setting(class)
		local control = vgui.Create(class, settings_panel)

		control:Dock(TOP)

		if control.Label then
			control.Label:SetDark(true)
		end

		return control
	end

	local function add_divider()
		local divider = add_setting("EditablePanel")
		divider:SetTall(2)
		divider:DockMargin(1, 24, 1, 2)

		divider.Paint = function(_, w, h)
			surface.SetDrawColor(240, 240, 240, 200)
			surface.DrawRect(0, 0, w, h)
		end
	end

	local function checkbox(key, label, tip, margin)
		local box = add_setting("DCheckBoxLabel")
		box:SetConVar("outfitter_" .. key)
		box:SetText("#" .. label)
		box:SetTooltip("#outfitter_" .. tip)
		box:SizeToContents()
		box:DockMargin(1, margin or 4, 1, 1)
	end

	local function slider(key, label, maximum, margin)
		local control = add_setting("DNumSlider")
		control:SetText("#outfitter_" .. label)
		control:SetTooltip("#outfitter_" .. label .. "tip")
		control:SizeToContents()
		control:DockPadding(0, 16, 0, 0)
		control.Label:Dock(TOP)
		control.Label:DockMargin(0, -16, 0, 0)
		control:DockMargin(1, margin, 1, 1)
		control:SetMin(0)
		control:SetMax(maximum)
		control:SetDecimals(0)
		control:SetConVar("outfitter_" .. key)
	end

	local function action(label, icon, callback)
		local button = add_setting("DButton")
		button:SetText("#outfitter_" .. label)
		button:SetImage("icon16/" .. icon .. ".png")
		button:DockMargin(1, 4, 1, 1)
		button.DoClick = callback

		return button
	end

	checkbox("enabled", "outfitter_on", "on_tip", 0)
	checkbox("friendsonly", "outfitter_friendsonly", "friendsonlytip")
	add_divider()
	slider("distance", "dldistance", 5000, 12)

	local distance = add_setting("DComboBox")
	distance:SetSize(100, 20)
	distance:SetTooltip("#outfitter_distmode")
	distance:SetSortItems(false)
	distance:AddChoice("#outfitter_def", "-1", false, "icon16/user.png")
	distance:AddChoice("#outfitter_sao", "0", false, "icon16/world.png")
	distance:AddChoice("#outfitter_noo", "1", false, "icon16/ipod_cast.png")
	distance:SetConVar("outfitter_distance_mode")

	distance.OnSelect = function(_, _, _, data)
		GetConVar("outfitter_distance_mode"):SetInt(tonumber(data))
	end

	distance:DockMargin(0, 12, 0, 0)

	add_divider()
	slider("maxsize", "maxdlsize", 256, 4)

	local hint = add_setting("DLabel")
	hint:SetText(outfitter.OutfitDefaultMaxSizeText())
	hint:SetDark(true)
	hint:SizeToContents()
	hint:DockMargin(1, 2, 1, 1)
	checkbox("allow_dependencies", "outfitter_allow_wsdeps", "allow_wsdepstip", 12)

	add_divider()
	checkbox("hands", "outfitter_guesschands", "guesschandstip")
	checkbox("sounds", "outfitter_uisfx", "uisfxtip")
	checkbox("gui_focusdim", "outfitter_dimgui", "dimguitip")

	add_divider()
	local label = add_setting("DLabel")
	label:SetText("#outfitter_httpwarn_title")
	label:SetDark(true)
	label:SizeToContents()
	label:DockMargin(1, 4, 1, 1)

	local combo = add_setting("DComboBox")
	outfitter.SetupHTTPModeCombo(combo)
	combo:DockMargin(1, 1, 1, 1)
	checkbox("allow_unsafe_http", "outfitter_untrustedurl", "untrustedurltip")
	action("compress", "compress", outfitter.UIOpenCompressMenu):SetTooltip("#outfitter_compresstip")

	add_divider()
	checkbox("dbg", "outfitter_debug", "debugtip", 14)
	checkbox("unsafe", "outfitter_unsafe", "removesafetychecks")
	checkbox("failsafe", "outfitter_failsafe", "failsafetip")
	checkbox("use_autoblacklist", "outfitter_autoblock", "autoblocktip")
	add_divider()
	checkbox("animfix_oldmethod", "outfitter_legacy", "legacytip")
	checkbox("download_notifications", "outfitter_dlnotif", "dlnotiftip")
	action("clrmdlblacklist", "tag_blue_delete", function()
		RunConsoleCommand("outfitter_blacklist_clear")
	end)

	action("fixfullupdate", "transmit_error", outfitter.Fullupdate)
	action("fixlplyanim", "transmit_error", function()
		outfitter.FixLocalPlayerAnimations(true)
	end)
end

local function build_blocklist(blocklist_panel)
	blocklist_panel:DockPadding(2, 1, 2, 1)

	local heading = blocklist_panel:Add("DLabel", "infomsg")
	heading:Dock(TOP)
	heading:SetText("#outfitter_titlebl")
	heading:SetDark(true)
	heading:SetWrap(true)

	local nsfw_toggle = blocklist_panel:Add("DCheckBoxLabel", "nsfwtoggle")
	nsfw_toggle:SetConVar("nsfw")
	nsfw_toggle:SetText("#outfitter_allownsfw")
	nsfw_toggle:SizeToContents()
	nsfw_toggle:SetTooltip("#outfitter_allownsfwtip")

	if nsfw_toggle.Label then
		nsfw_toggle.Label:SetDark(true)
	end

	nsfw_toggle:DockMargin(1, 0, 1, 1)
	nsfw_toggle:Dock(TOP)

	local blocklist_input = blocklist_panel:Add("DTextEntry", "blocklist")
	blocklist_input:SetSize(100, 200)
	blocklist_input:Dock(FILL)
	blocklist_input:SetValue(table.concat(outfitter.GetTitleBlocklist(), "\n"))
	blocklist_input:SetMultiline(true)
	blocklist_input:SetVerticalScrollbarEnabled(true)
	blocklist_input:SetAllowNonAsciiCharacters(true)
	blocklist_input:SetEditable(true)
	blocklist_input:SetTooltip("#outfitter_title_blacklist")
	blocklist_input:SetPlaceholderText(outfitter.L("outfitter_title_blacklist_placeholder"))

	function blocklist_input.OnLoseFocus()
		outfitter.SetTitleBlocklist(blocklist_input:GetValue())
		blocklist_input:SetValue(table.concat(outfitter.GetTitleBlocklist(), "\n"))
	end
end

function Content:BuildHistory(history_panel)
	history_panel:DockPadding(2, 1, 2, 1)

	local scroll = history_panel:Add("DScrollPanel", "mdlhistscroll")
	scroll:Dock(FILL)

	local history_list = scroll:Add("DIconLayout", "mdlhist")
	history_list:DockMargin(4, 4, 4, 4)

	self.mdlhist = history_list

	history_list:Dock(FILL)

	function history_list:Clear()
		for _, child in ipairs(self:GetChildren()) do
			child:Remove()
		end
	end

	local clear_history = history_panel:Add("DButton", "choose button")
	self.btn_clearhist = clear_history

	clear_history:Dock(BOTTOM)
	clear_history:SetText("#outfitter_clear_history")

	clear_history.DoClick = function()
		outfitter.UIClearHistory()
	end

	clear_history:DockMargin(0, 5, 0, 0)
	clear_history:SetImage("icon16/bin.png")
end

function Content:BuildActions(controls)
	local save_row = controls:Add("EditablePanel", "container")
	save_row:SetTall(24)
	save_row:Dock(TOP)

	local save_button = save_row:Add("DButton", "Autowear button")
	self.btn_autowear = save_button
	save_button:SetTooltip("#outfitter_autoweartip")
	save_button:SetText("#outfitter_save_current")
	save_button:Dock(FILL)
	save_button:SizeToContents()

	save_button.DoClick = function()
		local menu = DermaMenu()
		menu:AddOption("#outfitter_save_current", function()
			outfitter.SetAutowear()
		end):SetIcon("icon16/vcard_edit.png")

		local saved = outfitter.GetAutowear()
		local load_option = menu:AddOption("#outfitter_loadsaved", function()
			outfitter.co(outfitter.coDoAutowear)
		end)

		load_option:SetIcon("icon16/transmit_go.png")
		load_option:SetEnabled(saved and true or false)
		load_option:SetTooltip(saved and outfitter.L("outfitter_loadsavedtip", outfitter.MDLToUI(saved.mdl)) or outfitter.L("outfitter_loadsavednone"))
		menu:Open()
	end

	save_button:SetImage("icon16/disk.png")

	local send_row = controls:Add("EditablePanel", "container")
	send_row:SetTall(32)
	send_row:Dock(TOP)

	local send_button = send_row:Add("DButton", "Send button")
	self.btn_send = send_button
	send_button:Dock(LEFT)
	send_button:SetText("#outfitter_submit")
	send_button:SetTooltip("#outfitter_broadcastof")

	send_button.DoClick = function()
		outfitter.UIBroadcastMyOutfit()
		send_button._set_enabled = false
		self:GetParent():Hide()
	end

	send_button:SetImage("icon16/transmit.png")

	send_button.PerformLayout = function(button, w, h)
		DButton.PerformLayout(button, w, h)
		button:SetWide(button:GetParent():GetWide() * 0.5)
	end

	self.btnSendOutfit = send_button

	function send_button.SetEnabled2(button, enabled)
		button:SetDisabled(not enabled)
		button._set_enabled = enabled
	end

	send_button.PaintOver = function(button, w, h)
		if button._set_enabled and outfitter.UIGetChosenMDL() and outfitter.UIGetMDLList() then
			surface.SetDrawColor(55, 240, 55, 40 + 25 * math.sin(RealTime() * 7) ^ 2)
			surface.DrawRect(1, 1, w - 2, h - 2)
		end
	end

	local clear_button = send_row:Add("DButton", "Clear button")
	self.btn_clear = clear_button
	clear_button:SetTooltip("#outfitter_remoutfit")
	clear_button:SetText("#outfitter_remove")
	clear_button:Dock(FILL)
	clear_button:SizeToContents()

	clear_button.DoClick = function()
		outfitter.UICancelAll()
	end

	clear_button:SetImage("icon16/cancel.png")

	local camera_button = controls:Add("DButton", "thirdperson")
	camera_button:SetText("#outfitter_camera")
	camera_button:SetTooltip("#outfitter_thirdptip")
	camera_button:Dock(TOP)
	camera_button:DockMargin(16, 2, 16, 1)

	camera_button.DoClick = function()
		outfitter.ToggleThirdperson()
	end

	camera_button:SetImage("icon16/find.png")

	self.bg_edit_disabled = vgui.Create("DLabel", controls, "bodygroups disabled label")
	self.bg_edit_disabled:Dock(TOP)
	self.bg_edit_disabled:DockMargin(4, 8, 4, 4)
	self.bg_edit_disabled:SetText("#outfitter_submitfirst")
	self.bg_edit_disabled:SetFont("DermaDefaultBold")
	self.bg_edit_disabled:SetWrap(true)
	self.bg_edit_disabled:SetAutoStretchVertical(true)

	self.bg_edit = vgui.CreateFromTable(outfitter.bodygroups_factor, controls, "bodygroups editor")
	self.bg_edit:Dock(TOP)
	self.bg_edit:DockMargin(0, 4, 0, 0)
end

function Content:RefreshBGE()
	-- A history selection applies locally before the next submission reaches the server.
	local client = LocalPlayer()
	local model = IsValid(client) and client:GetEnforceModel()
	local ok, ready = pcall(self.bg_edit.SetModel, self.bg_edit, model)

	if not ok then
		outfitter.dbgelvl(3, ready)
		self.bg_edit:Clear()
		ready = false
	end

	self.bg_edit:SetVisible(ready)
	self.bg_edit_disabled:SetVisible(not ready)
end

function Content:BuildPicker(controls)
	do
		local choose_button = controls:Add("DButton", "choose button")
		self.btn_choose = choose_button

		choose_button:Dock(TOP)
		choose_button:SetText("#outfitter_openws")
		choose_button:SetTooltip("#outfitter_choosemdl")

		choose_button.DoClick = function()
			self:GetParent():Hide()
			outfitter.GUIWantChangeModel(nil, true)
		end

		choose_button:DockMargin(0, 4, 1, 8)
		choose_button:SetImage("icon16/folder_user.png")

		choose_button.PaintOver = function(button, w, h)
			if not next(self.mdllist:GetLines()) then
				button:NoClipping(false)
				surface.SetDrawColor(140, 255, 140, 255 * 0.5 + 255 * 0.3 * math.sin(RealTime() * 4))

				surface.DrawOutlinedRect(-1, -1, w + 2, h + 2)
				surface.DrawOutlinedRect(0, 0, w, h)
				button:NoClipping(true)
			end
		end
	end

	do
		local input_row = controls:Add("EditablePanel", "url wrap")
		input_row:Dock(TOP)
		input_row:DockMargin(0, 4, 1, 8)
		input_row:SetTall(28)

		local entry = input_row:Add("DTextEntry", "url input")
		self.input_mdlsource = entry

		entry:Dock(FILL)
		entry:SetText("")
		entry:SetPlaceholderText("https://steamcommunity.com/sharedfiles/filedetails/?id=1234")

		local function submit_url(url)
			local workshop_id = outfitter.UrlToWorkshopID(url, true)
			outfitter.dbg("GUI", "UrlToWorkshopID", url, workshop_id)

			if workshop_id then
				self:GetParent():Hide()
				surface.PlaySound("npc/vort/claw_swing1.wav")
				outfitter.UIChoseWorkshop(workshop_id, true, true)
			elseif outfitter.IsHTTPURL(url) and outfitter.CheckOwnHTTPURL(url) then
				self:GetParent():Hide()
				outfitter.UIChoseHTTPGMA(url, true)
			else
				surface.PlaySound("common/warning.wav")
			end
		end

		entry.OnEnter = function()
			local url = string.Trim(entry:GetValue())

			if outfitter.UrlToWorkshopID(url, true) or not outfitter.IsHTTPURL(url) or outfitter.IsDirectGMAURL(url) then
				return submit_url(url)
			end

			outfitter.CheckCEFCodec(function(codec_ok)
				if not IsValid(self) then
					return
				end

				if codec_ok then
					submit_url(url)
				else
					gui.OpenURL(url, true)
				end
			end)
		end
	end

	local label = controls:Add("DLabel", "chosen")
	self.lbl_chosen = label
	label:Dock(TOP)
	label:DockMargin(1, 1, 1, 1)
	label:SetWrap(true)
	label:SetTooltip("#outfitter_ws_title")
	label:SetText("#outfitter_choose_ws")
	label:SetTall(44)
	label:SetFont("BudgetLabel")

	local dependencies = controls:Add("DButton", "dependencies")
	self.btn_dependencies = dependencies
	dependencies:Dock(TOP)
	dependencies:DockMargin(0, 1, 1, 4)
	dependencies:SetText("#outfitter_deps")
	dependencies:SetImage("icon16/bricks.png")
	dependencies:SetTooltip("#outfitter_review_deps")
	dependencies:SetVisible(false)

	dependencies.DoClick = function()
		local workshop_id = outfitter.UIGetWSID()

		if not workshop_id then
			return
		end

		outfitter.co(function()
			local dependency_manifest, err = outfitter.coUIReviewDependencies(workshop_id, outfitter.UIGetDependencyManifest())

			if workshop_id ~= outfitter.UIGetWSID() or dependency_manifest == false then
				return
			end

			if not dependency_manifest then
				return outfitter.UIError(outfitter.L("outfitter_depreviewfailed", err))
			end

			outfitter.UIApplyDependencyManifest(dependency_manifest)
			outfitter.GUIRefresh()
		end)
	end

	local model_list = controls:Add("DListView", "modelname")
	model_list:SetMultiSelect(false)
	model_list:AddColumn("#outfitter_player_model")
	self.mdllist = model_list
	model_list:SetTooltip("#outfitter_choose_of")
	model_list:DockMargin(0, 5, 0, 0)
	model_list:Dock(TOP)
	model_list:SetTall(200)

	model_list.OnRowSelected = function(_, index, _)
		local result = outfitter.GUIChooseMDL(index)

		if not result then
			surface.PlaySound("common/warning.wav")
		end
	end

	model_list.PaintOver = function(_, w, h)
		if next(model_list:GetLines()) and not model_list:GetSelectedLine() then
			model_list:NoClipping(false)
			surface.SetDrawColor(255, 66, 22, 255 * 0.5 + 255 * 0.3 * math.sin(RealTime() * 4))

			surface.DrawOutlinedRect(-1, -1, w + 1, h + 1)
			surface.DrawOutlinedRect(0, 0, w, h)
			model_list:NoClipping(true)
		end
	end
end

function Content:Init()
	local left_scroll = self:Add("DScrollPanel", "settings")
	left_scroll:Dock(LEFT)
	left_scroll:SetWidth(377)
	left_scroll:SetHeight(300)
	left_scroll:DockMargin(4, 1, 24, 0)
	left_scroll:SetPaintBackground(false)

	local controls = left_scroll:Add("DPanel", "settings")
	controls:Dock(TOP)
	controls:SetHeight(560)
	controls:SetPaintBackground(false)

	self:BuildPicker(controls)

	local sheet = self:Add("DPropertySheet")
	self.sheet = sheet
	sheet:Dock(FILL)

	local history_panel = self:Add("EditablePanel")
	self.mdlhistpanel = history_panel
	sheet:AddSheet("#outfitter_tab_history", history_panel, "icon16/user.png")

	local settings_wrap = self:Add("DPanel")
	settings_wrap:DockPadding(4, 4, 4, 4)

	local settings_panel = settings_wrap:Add("DScrollPanel")
	self.settingspnl = settings_panel
	settings_panel:Dock(FILL)
	sheet:AddSheet("#outfitter_tab_settings", settings_wrap, "icon16/cog.png")

	local blocklist_panel = self:Add("DPanel")
	self.blocklistPanel = blocklist_panel
	sheet:AddSheet("#outfitter_tab_blocklist", blocklist_panel, "icon16/stop.png")

	local info_panel = self:Add("EditablePanel")
	self.infopanel = info_panel

	info_panel.Think = function()
		info_panel.Think = function() end

		local about_panel = vgui.CreateFromTable(outfitter.about_factory, info_panel)
		self.aboutpnl = about_panel
		info_panel.aboutpnl = about_panel
		about_panel:Dock(FILL)
	end

	info_panel:Dock(FILL)
	sheet:AddSheet("#outfitter_tab_info", info_panel, "icon16/information.png")

	self:BuildHistory(history_panel)
	build_settings(settings_panel)
	build_blocklist(blocklist_panel)
	self:BuildActions(controls)

	local divider = self:Add("DHorizontalDivider")
	divider:Dock(FILL)

	left_scroll:Dock(NODOCK)
	sheet:Dock(NODOCK)
	divider:SetCookieName("outfitter")
	divider:SetLeft(left_scroll)
	divider:SetRight(sheet)
	divider:SetDividerWidth(4)
	divider:SetLeftMin(150)
	divider:SetRightMin(0)
	divider:SetLeftWidth(377)

	function controls.PerformLayout(panel, w, h)
		DPanel.PerformLayout(panel, w, h)
		local height = 0

		for _, child in ipairs(panel:GetChildren()) do
			local _, top, _, bottom = child:GetDockMargin()

			if child:IsVisible() then
				height = height + child:GetTall() + top + bottom
			end
		end

		if height ~= panel:GetTall() then
			panel:SetTall(height)
		end
	end

	controls:InvalidateLayout()
end

-- Names used by addons written against the classic UI.
outfitter.GUIBroadcastMyOutfit = outfitter.UIBroadcastMyOutfit
outfitter.GUIClearHistory = outfitter.UIClearHistory
outfitter.GUIAddHistory = outfitter.UIAddHistory
outfitter.GUIGetHistory = outfitter.UIGetHistory
outfitter.GUIDelHistory = outfitter.UIDelHistory

function Content:WantOutfitMDL(workshop_id, model)
	if self.history_pending then
		return false
	end

	self.history_pending = true
	self:GetParent():Hide()

	return outfitter.co(function()
		local ok = pcall(outfitter.UIChoseWorkshop, workshop_id, false, true)
		self.history_pending = false

		if not ok then
			outfitter.dbge("Model selection failed")
			outfitter.UIError(outfitter.L("outfitter_err_mdl"))

			return
		end

		if not outfitter.UIGetChosenMDL() and outfitter.UIGetWSID() == tonumber(workshop_id) then
			outfitter.GUIOpen(nil, model)
		else
			outfitter.GUIOpen()
		end
	end)
end

local pending_selection
local selecting = false

function outfitter.GUIChooseMDL(index)
	local models = outfitter.UIGetMDLList()
	local model = models and models[index]

	if not model then
		return false
	end

	pending_selection = index

	if selecting then
		return model
	end

	selecting = true
	outfitter.co(function()
		while pending_selection do
			local selected = pending_selection
			pending_selection = nil
			local ok = pcall(outfitter.UIChangeModelToID, selected)

			if not ok then
				outfitter.dbge("Model selection failed")
				outfitter.UIError(outfitter.L("outfitter_err_mdl"))
			end
		end

		selecting = false
		outfitter.GUICheckTransmit()
	end)

	return model
end

function outfitter.GUICheckTransmit()
	local dialog = outfitter.GUIPanel()
	local content = dialog and dialog.content

	if not content then
		return
	end

	local can_send = outfitter.UIGetChosenMDL() ~= nil and outfitter.UIGetDownloadInfoX() ~= nil and outfitter.UIGetMDLList() ~= nil
	content.btnSendOutfit:SetEnabled2(can_send)
	content:RefreshDependencyButton()
end

function Content:RefreshDependencyButton()
	local button = self.btn_dependencies

	if not button then
		return
	end

	local workshop_id = outfitter.UIGetWSID()
	local visible = tonumber(workshop_id) ~= nil and outfitter.ShouldMountChildren()
	self.dependency_button_request = (self.dependency_button_request or 0) + 1

	button:SetVisible(visible)
	button:SetEnabled(false)

	if not visible then
		return
	end

	if not outfitter.UIGetChosenMDL() then
		button:SetTooltip("#outfitter_depscho")

		return
	end

	button:SetTooltip("#outfitter_depscheck")

	local request = self.dependency_button_request
	outfitter.co(function()
		local graph, err = outfitter.coResolveWSDependencies(workshop_id)

		if not self:IsValid() or not button:IsValid() then
			return
		end

		if request ~= self.dependency_button_request or workshop_id ~= outfitter.UIGetWSID() then
			return
		end

		local has_dependencies = graph and graph.count > 0
		button:SetEnabled(has_dependencies)
		button:SetTooltip(has_dependencies and "#outfitter_review_deps" or (graph and "#outfitter_deps_none" or outfitter.L("outfitter_deps_readfail", err)))
	end)
end

function Content:DoRefresh(requested_model)
	outfitter.dbg("doRefresh", requested_model)
	self.mdllist:Clear()
	self:RefreshBGE()
	self.mdlhist:Clear()

	self.lbl_chosen:SetText("#outfitter_slctwsaddon")

	local workshop_id = outfitter.UIGetWSID()

	outfitter.co(function()
		if workshop_id then
			self.lbl_chosen:SetText("#outfitter_loadinginfo")
			local info = outfitter.co_steamworks_FileInfo(workshop_id)

			if not IsValid(self) or not IsValid(self.lbl_chosen) then
				return
			end

			if workshop_id ~= outfitter.UIGetWSID() then
				return
			end

			if not info or not info.title then
				self.lbl_chosen:SetText("-")
			else
				local caption = string.format("%s (%s)", info.title, outfitter.NiceSize(info.size or 0))
				self.lbl_chosen:SetText(caption)
			end
		elseif outfitter.UIGetDownloadInfo() then
			self.lbl_chosen:SetText(outfitter.UIGetDownloadInfo())
		end
	end)

	local model_list = outfitter.UIGetMDLList()

	outfitter.GUICheckTransmit()

	local chosen
	local current = outfitter.UIGetChosenMDL()

	for index, entry in ipairs(model_list or {}) do
		local row = outfitter.GUIModelLine(self.mdllist:AddLine(outfitter.MDLToUI(entry.Name)), entry)

		if entry.Name == requested_model then
			chosen = row
		end

		if index == current then
			row:SetSelected(true)
		end
	end

	outfitter.GUIAddRejectedLines(self.mdllist)

	for index, item in ipairs(outfitter.UIGetHistory()) do
		self:AddHistoryItem(index, item)
	end

	self.mdlhist:Layout()

	if chosen then
		self.mdllist:SelectItem(chosen)
	end
end

function Content:AddHistoryItem(index, item)
	local history_id, model, title = unpack(item)
	local icon = self.mdlhist:Add("DOWorkshopIcon")
	icon:SetAddon({ wsid = history_id, title = outfitter.MDLToUI(model) })
	icon:SetTooltip(title .. "\n" .. model)

	icon.OnMousePressed = function(_, button)
		if button == MOUSE_RIGHT then
			local menu = DermaMenu()
			menu:AddOption("#outfitter_openws", function()
				gui.OpenURL("https://steamcommunity.com/workshop/filedetails/?id=" .. history_id)
			end):SetIcon("icon16/world.png")
			menu:AddOption("#outfitter_delete", function()
				if outfitter.UIGetHistory()[index] == item then
					outfitter.UIDelHistory(index)
				end
			end):SetIcon("icon16/bin.png")
			menu:Open()
		elseif button == MOUSE_LEFT and not self:WantOutfitMDL(unpack(item)) then
			surface.PlaySound("common/warning.wav")
		end
	end
end

local content_factory = vgui.RegisterTable(Content, "EditablePanel")

local Window = {}

function Window:Init()
	local content = vgui.CreateFromTable(content_factory, self)
	self.content = content
	content:Dock(FILL)

	local date = os.date("*t")
	self.m_bPaintHat = date.month == 12 and date.day <= 25

	self:SetCookieName("ofp")
	self:SetTitle("#outfitter_maintitle")
	self:SetMinHeight(290)
	self:SetMinWidth(312)
	self:SetPos(32, 32)
	self:SetDeleteOnClose(false)
	self.btnMinim:SetEnabled(true)
	self.btnMaxim:SetEnabled(true)
	local was_maximized = self:GetCookie("pmax", "") == "1"

	if was_maximized then
		self:SetSize(740, 490)
	else
		self:SetSize(377, 490)
	end

	self.btnMaxim.DoClick = function()
		self:SetSize(740, 490)
		self:SetCookie("pmax", "1")
		was_maximized = true
		self:CenterVertical()
	end

	self:CenterVertical()

	if not was_maximized then
		self.btnMaxim.PaintOver = function(button, w, h)
			if was_maximized then
				return
			end

			button:NoClipping(false)
			surface.SetDrawColor(255, 66, 22, 255 * 0.5 + 255 * 0.3 * math.sin(RealTime() * 4))

			surface.DrawOutlinedRect(-1, -1, w + 1, h + 1)
			surface.DrawOutlinedRect(0, 0, w, h)
			button:NoClipping(true)
		end
	end

	self.btnMinim.DoClick = function()
		self:SetCookie("pmax", "0")
		self:SetSize(377, 490)
		self:CenterVertical()
	end

	self:SetDraggable(true)
	self:SetSizable(true)

	local title = self.lblTitle

	if title then
		self:SetIcon("icon16/user.png")

		local check = self:Add("DCheckBoxLabel")
		check:SetConVar("outfitter_enabled")
		check:SetText("#outfitter_on")
		check:SizeToContents()
		check:SetTooltip("#outfitter_on_tip")
		self.btnCheck = check
	end

	local on_mouse_released = self.OnMouseReleased

	self.OnMouseReleased = function(...)
		self.OnMouseReleasedHook(...)

		return on_mouse_released(...)
	end

	local frame_think = self.Think

	self.Think = function(...)
		frame_think(...)

		local hovered = self:IsHovered() or self:IsChildHovered()

		if hovered and not self.hadhover then
			self.hadhover = true
		end

		local focused = not GetConVar("outfitter_gui_focusdim"):GetBool() or (hovered or not self.hadhover) or self.Dragging or self.Sizing

		if focused ~= self.hierfocused then
			self.hierfocused = focused

			if focused then
				self.fadeouttime = nil
				self:SetAlpha(255)
			else
				self.fadeouttime = RealTime()
			end
		end

		if self.fadeouttime then
			local fade = math.Clamp((RealTime() - self.fadeouttime) / 0.15, 0, 1)
			self:SetAlpha(255 - fade * 200)
		end

		local x, y = self:CursorPos()

		if x > 0 and x < 20 and y > 0 and y < 20 then
			self:SetCursor("hand")
		end
	end
end

function Window:OnMouseReleasedHook(button)
	local x, y = self:CursorPos()

	if x < 0 or x > 20 then
		return
	end

	if y < 0 or y > 20 then
		return
	end

	if button == MOUSE_LEFT then
		outfitter.GUIAbout()

		return
	end

	local menu = DermaMenu()

	if outfitter.UIGetChosenMDL() and outfitter.UIGetMDLList() then
		menu:AddOption("#outfitter_submit", function()
			outfitter.UIBroadcastMyOutfit()
		end):SetImage("icon16/transmit.png")
	end

	menu:AddOption("#outfitter_bout", function()
		outfitter.GUIAbout()
	end):SetImage("icon16/information.png")
	menu:AddOption("#outfitter_close", function()
		self:Hide()
	end):SetImage("icon16/door_out.png")
	menu:Open()
end

function Window:PerformLayout(w, h)
	DFrame.PerformLayout(self, w, h)
	self.btnMinim:SetEnabled(w > (self:GetMinWidth() + 5) or h > (5 + self:GetMinHeight()))

	local check = self.btnCheck
	local check_width, check_height = 0, 0

	if check then
		check_width, check_height = check:GetSize()
	end

	local button = self.btnMinim or self.btnMaxim

	if button and button:IsValid() then
		local button_height = button:GetTall()
		local button_x, button_y = button:GetPos()

		if check then
			check:SetPos(button_x - check_width - 4, button_y + button_height * 0.5 - check_height * 0.5 + 1)
			check:SetVisible(w > 256)
		end
	end
end

function Window:Hide()
	self:SetVisible(false)

	self:OnClose()
end

function Window:OnClose()
	self.want_thirdperson = outfitter.InThirdperson()
	outfitter.ToggleThirdperson(false)
end

function Window:Show(_, requested_model)
	surface.PlaySound("garrysmod/ui_return.wav")

	self:SetVisible(true)
	self:MakePopup()
	self:DoRefresh(requested_model)

	if self.want_thirdperson then
		outfitter.ToggleThirdperson(true)
	end
end

function Window:DoRefresh(requested_model)
	if not self:IsVisible() then
		return
	end

	self.content:DoRefresh(requested_model)
end

local factory = vgui.RegisterTable(Window, "DFrame")

local previous_dialog = outfitter.m_vGUIDlg

if IsValid(previous_dialog) then
	previous_dialog:Remove()
end

outfitter.m_vGUIDlg = NULL

function outfitter.GUIPanel()
	return IsValid(outfitter.m_vGUIDlg) and outfitter.m_vGUIDlg
end

function outfitter.GUIRefresh()
	local dialog = outfitter.GUIPanel()

	if dialog then
		dialog:DoRefresh()
	end
end

local alerted

function outfitter.GUIOpen(_, requested_model)
	if not IsValid(outfitter.m_vGUIDlg) then
		outfitter.m_vGUIDlg = vgui.CreateFromTable(factory, nil, "outfitter_GUI")
	end

	outfitter.m_vGUIDlg:Show(nil, requested_model)

	-- Restore the selection after autowear, API changes or a Lua refresh.
	if not outfitter.UIGetMDLList() then
		outfitter.co(outfitter.coUIAdoptCurrentOutfit)
	end

	if Derma_Message and not alerted and game.SinglePlayer() then
		alerted = true
		Derma_Message("#outfitter_dermaalertmsg", "#outfitter_warning")
	end

	return outfitter.m_vGUIDlg
end

hook.Add("OutfitterUIState", "outfitter_gui", function()
	outfitter.GUIRefresh()
end)

hook.Add("OutfitApply", "outfitter_gui", function(client)
	if client ~= LocalPlayer() then
		return
	end

	local dialog = outfitter.GUIPanel()

	if dialog and dialog:IsVisible() then
		dialog.content:RefreshBGE()
	end
end)
