local tag = "outfitter"
module(tag, package.seeall)

function GUIReviewDependencies(graph, dependency_manifest, cb)
	local text_color = Color(20, 20, 20)
	local unavailable_color = Color(125, 35, 35)
	local status_ok_color = Color(20, 95, 35)
	local status_error_color = Color(135, 25, 25)

	local function paint_frame(_, w, h)
		surface.SetDrawColor(238, 238, 238, 255)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(210, 210, 210, 255)
		surface.DrawRect(0, 0, w, 24)
		surface.SetDrawColor(70, 70, 70, 255)
		surface.DrawOutlinedRect(0, 0, w, h)
	end

	local function set_check_text_color(check, color)
		check:SetTextColor(color)

		if check.Label then
			check.Label:SetTextColor(color)
		end
	end

	local frame = vgui.Create("DFrame", nil, "dependency selector")
	frame:SetDeleteOnClose(true)
	frame:SetTitle("#outfitter_deps_title")
	frame:SetIcon("icon16/bricks.png")
	frame:SetSize(math.min(ScrW() - 64, 720), math.min(ScrH() - 64, 560))
	frame.Paint = paint_frame
	frame:Center()
	frame:MakePopup()

	local selected = {}
	local normalized = NormalizeDependencyManifest(dependency_manifest)

	if normalized then
		for _, id in next, normalized.dependencies do
			if graph.nodes[id] and not graph.nodes[id].error and id ~= graph.root then
				selected[id] = true
			end
		end
	else
		for _, id in next, graph.order do
			if not graph.nodes[id].error then
				selected[id] = true
			end
		end
	end

	local finished

	local function finish(manifest)
		if finished then
			return
		end

		finished = true
		cb(manifest)
		frame:Remove()
	end

	frame.OnClose = function()
		finish(false)
	end

	local info = frame:Add("DLabel")
	info:Dock(TOP)
	info:DockMargin(8, 8, 8, 4)
	info:SetWrap(true)
	info:SetAutoStretchVertical(true)
	info:SetTextColor(text_color)
	info:SetText("#outfitter_depinfo")

	local status = frame:Add("DLabel")
	status:Dock(BOTTOM)
	status:DockMargin(8, 4, 8, 4)
	status:SetTall(22)

	local buttons = frame:Add("EditablePanel")
	buttons:Dock(BOTTOM)
	buttons:DockMargin(8, 4, 8, 8)
	buttons:SetTall(28)

	local cancel = buttons:Add("DButton")
	cancel:Dock(LEFT)
	cancel:SetWide(80)
	cancel:SetText("#dialog.cancel")
	cancel:SetImage("icon16/cancel.png")
	cancel.DoClick = function()
		finish(false)
	end

	local none = buttons:Add("DButton")
	none:Dock(RIGHT)
	none:SetWide(190)
	none:SetText("#outfitter_depcontwo")
	none:SetImage("icon16/delete.png")
	none.DoClick = function()
		finish(MakeDependencyManifest())
	end

	local accept = buttons:Add("DButton")
	accept:Dock(RIGHT)
	accept:DockMargin(0, 0, 4, 0)
	accept:SetWide(190)
	accept:SetImage("icon16/accept.png")

	local scroll = frame:Add("DScrollPanel")
	scroll:Dock(FILL)
	scroll:DockMargin(8, 4, 8, 4)

	local list = scroll:Add("DListLayout")
	list:Dock(TOP)

	local function selected_manifest()
		local dependencies = {}

		for _, id in next, graph.order do
			if selected[id] then
				dependencies[#dependencies + 1] = id
			end
		end

		return MakeDependencyManifest(dependencies)
	end

	local function selected_size()
		local root = graph.nodes[graph.root]
		local size = root and root.size or 0
		local dependency_size = 0
		local count = 0

		for id in next, selected do
			if selected[id] then
				local node = graph.nodes[id]
				local node_size = node and node.size or 0
				dependency_size = dependency_size + node_size
				size = size + node_size
				count = count + 1
			end
		end

		return size, dependency_size, count
	end

	local function refresh()
		local size, dependency_size, count = selected_size()
		local maxsize = OutfitMaxSize()
		local oversize = maxsize > 0.1 and size > maxsize

		status:SetText(
			L(
				"outfitter_deps_status",
				count,
				string.NiceSize(dependency_size),
				string.NiceSize(size),
				maxsize > 0.1 and NiceLimitSize(maxsize) or L("outfitter_deps_nolimit")
			)
		)
		status:SetTextColor(oversize and status_error_color or status_ok_color)
		accept:SetText(oversize and "#outfitter_deps_increase" or "#outfitter_deps_useselected")
	end

	local seen = {}

	local function add_dependency(id, depth)
		if seen[id] then
			return
		end

		seen[id] = true

		local node = graph.nodes[id]

		if not node or id == graph.root then
			return
		end

		local row = list:Add("EditablePanel")
		row:SetTall(28)

		local open = row:Add("DButton")
		open:Dock(RIGHT)
		open:SetWide(34)
		open:SetText("")
		open:SetImage("icon16/world.png")
		open:SetTooltip("#outfitter_openws")
		open.DoClick = function()
			gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. id)
		end

		local check = row:Add("DCheckBoxLabel")
		check:Dock(FILL)
		check:DockMargin(math.max(0, depth - 1) * 16, 2, 4, 2)
		local text = string.format("%s [%s] (%s)", node.title or L("outfitter_deps_unknownitem"), id, string.NiceSize(node.size))

		if node.error then
			text = L("outfitter_deps_rowunavail", text, node.error)
		end
		check:SetText(text)
		check:SetTooltip(node.error and L("outfitter_deps_unavailable", node.error) or L("outfitter_deps_workshop", id))
		check:SetChecked(selected[id] and true or false)
		check:SetEnabled(not node.error)
		set_check_text_color(check, node.error and unavailable_color or text_color)
		check.OnChange = function(_, value)
			selected[id] = value and true or nil
			refresh()
		end

		for _, child in next, node.children do
			add_dependency(child, depth + 1)
		end
	end

	for _, child in next, graph.nodes[graph.root].children do
		add_dependency(child, 1)
	end

	accept.DoClick = function()
		local size = selected_size()
		local maxsize = OutfitMaxSize()

		if maxsize > 0.1 and size > maxsize then
			outfitter_maxsize:SetInt(math.ceil(size / 1000 / 1000))
		end
		finish(selected_manifest())
	end

	refresh()
end
