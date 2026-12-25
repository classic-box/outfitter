local credits = {
	{
		"Willox",
		"76561197998909316",
		"#outfitter_credits_willox",
	},
	{
		"CapsAdmin",
		"76561197978977007",
		"#outfitter_credits_capsadmin",
	},
	{
		"Aerthas",
		"76561198053556165",
		"#outfitter_credits_aerthas",
	},
	{
		"Henke",
		"76561198000730944",
		"#outfitter_credits_henke",
	},
	{
		"#outfitter_credits_facepunchforum",
		{ "76561197960279927", "https://steamcommunity.com/groups/facepunch" },
		"#outfitter_credits_facepunch",
	},
	{
		"Garry",
		"76561197960279927",
		"#outfitter_credits_garry",
	},
	{
		"Python1320",
		"76561197986413226",
		"#outfitter_credits_python1320",
	},
	{
		"Meta Construct",
		{ "76561198047188411", "http://metastruct.eu" },
		"#outfitter_credits_metaconstruct",
	},
	{
		"ilker",
		"76561198114061219",
		"#outfitter_credits_ilker",
	},
	{
		"Toraichi",
		"76561198443702005",
		"#outfitter_credits_toraichi",
	},
}

local function add_label(parent, text, font, bottom)
	local label = parent:Add("DLabel")
	label:Dock(TOP)
	label:DockMargin(4, 4, 4, bottom or 4)
	label:SetText(text)
	label:SetDark(true)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)

	if font then
		label:SetFont(font)
	end

	return label
end

local function add_link(parent, text, url)
	local button = parent:Add("DButton")
	button:Dock(TOP)
	button:DockMargin(4, 2, 4, 2)
	button:SetText(text)

	button.DoClick = function()
		gui.OpenURL(url)
	end

	return button
end

local function add_credit(parent, name, profile, description)
	local custom = istable(profile)
	local steam_id = custom and profile[1] or profile
	local url = custom and profile[2] or "https://steamcommunity.com/profiles/" .. steam_id
	local row = parent:Add("DPanel")
	row:Dock(TOP)
	row:DockMargin(0, 0, 0, 4)
	row:DockPadding(54, 1, 1, 4)

	local avatar = row:Add("AvatarImage")
	avatar:SetPos(3, 3)
	avatar:SetSize(48, 48)
	avatar:SetSteamID(steam_id, 64)
	avatar:SetCursor("hand")
	avatar:SetMouseInputEnabled(true)

	local link = add_link(row, name, url)
	link:SetFont("TargetID")
	link:SetDark(true)
	link:SetDrawBorder(false)
	link:SetPaintBackground(false)
	link:SetContentAlignment(4)
	avatar.OnMousePressed = link.DoClick

	local label = add_label(row, description)

	row.PerformLayout = function(panel)
		panel:SetTall(math.max(58, link:GetTall() + label:GetTall() + 18))
	end

	if not custom then
		steamworks.RequestPlayerInfo(steam_id, function(nickname)
			if IsValid(link) and nickname and nickname ~= "[unknown]" then
				link:SetText(nickname)
			end
		end)
	end
end

local function populate(parent)
	local container = parent:Add("DPanel")
	container:DockPadding(4, 4, 4, 4)
	container:Dock(FILL)

	local scroll = container:Add("DScrollPanel")
	scroll:Dock(FILL)

	local files = file.Find("cache/workshop/*.*", "MOD")
	add_label(scroll, outfitter.L("outfitter_wscache", #files), "DermaDefaultBold")
	add_label(scroll, "#outfitter_desc", nil, 14)
	add_link(scroll, "#outfitter_bugreport", "https://github.com/classic-box/outfitter/issues")
	add_link(scroll, "#outfitter_getof", "https://steamcommunity.com/sharedfiles/filedetails/?id=3847537889")
	add_label(scroll, "#outfitter_credits_list"):DockMargin(4, 14, 4, 8)

	for _, entry in ipairs(credits) do
		add_credit(scroll, unpack(entry))
	end

	local client = LocalPlayer()
	add_credit(scroll, client:GetName(), client:SteamID64(), "#outfitter_credits_you")
end

outfitter.about_factory = vgui.RegisterTable({ Init = populate }, "EditablePanel")

if IsValid(outfitter.m_pAboutDlg) then
	outfitter.m_pAboutDlg:Remove()
end

function outfitter.GUIAbout()
	if not IsValid(outfitter.m_pAboutDlg) then
		local frame = vgui.Create("DFrame")
		frame:SetTitle("#outfitter_about")
		frame:SetIcon("icon16/information.png")
		frame:SetMinHeight(100)
		frame:SetMinWidth(200)
		frame:SetSize(290, 350)
		frame:SetSizable(true)
		frame:SetDeleteOnClose(true)
		frame.btnMinim:SetVisible(false)
		frame.btnMaxim:SetVisible(false)
		frame:Center()
		populate(frame)
		outfitter.m_pAboutDlg = frame
	end

	surface.PlaySound("garrysmod/ui_return.wav")
	outfitter.m_pAboutDlg:SetVisible(true)
	outfitter.m_pAboutDlg:MakePopup()

	return outfitter.m_pAboutDlg
end

concommand.Add("outfitter_about", outfitter.GUIAbout, nil, outfitter.L("outfitter_bout"))
