function outfitter.GUIReviewDependencies(graph, dependency_manifest, on_finish)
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
	local normalized = outfitter.NormalizeDependencyManifest(dependency_manifest)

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
		on_finish(manifest)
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

	local cancel_button = buttons:Add("DButton")
	cancel_button:Dock(LEFT)
	cancel_button:SetWide(80)
	cancel_button:SetText("#outfitter_cancel")
	cancel_button:SetImage("icon16/cancel.png")

	cancel_button.DoClick = function()
		finish(false)
	end

	local skip_dependencies = buttons:Add("DButton")
	skip_dependencies:Dock(RIGHT)
	skip_dependencies:SetWide(190)
	skip_dependencies:SetText("#outfitter_depcontwo")
	skip_dependencies:SetImage("icon16/delete.png")

	skip_dependencies.DoClick = function()
		finish(outfitter.MakeDependencyManifest())
	end

	local accept_button = buttons:Add("DButton")
	accept_button:Dock(RIGHT)
	accept_button:DockMargin(0, 0, 4, 0)
	accept_button:SetWide(190)
	accept_button:SetImage("icon16/accept.png")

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

		return outfitter.MakeDependencyManifest(dependencies)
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
		local size_limit = outfitter.OutfitMaxSize()
		local oversize = size_limit > 0.1 and size > size_limit

		status:SetText(
			outfitter.L(
				"outfitter_deps_status",
				count,
				outfitter.NiceSize(dependency_size),
				outfitter.NiceSize(size),
				size_limit > 0.1 and outfitter.NiceLimitSize(size_limit) or outfitter.L("outfitter_deps_nolimit")
			)
		)
		status:SetTextColor(oversize and status_error_color or status_ok_color)
		accept_button:SetText(oversize and "#outfitter_deps_increase" or "#outfitter_deps_useselected")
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

		local open_button = row:Add("DButton")
		open_button:Dock(RIGHT)
		open_button:SetWide(34)
		open_button:SetText("")
		open_button:SetImage("icon16/world.png")
		open_button:SetTooltip("#outfitter_openws")

		open_button.DoClick = function()
			gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. id)
		end

		local check = row:Add("DCheckBoxLabel")
		check:Dock(FILL)
		check:DockMargin(math.max(0, depth - 1) * 16, 2, 4, 2)
		local text = string.format("%s [%s] (%s)", node.title or outfitter.L("outfitter_deps_unknownitem"), id, outfitter.NiceSize(node.size))

		local reason = node.error and outfitter.ExplainErrorCode(node.error, id)

		if reason then
			text = outfitter.L("outfitter_deps_rowunavail", text, reason)
		end

		check:SetText(text)
		check:SetTooltip(reason and outfitter.L("outfitter_deps_unavailable", reason) or outfitter.L("outfitter_deps_workshop", id))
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

	accept_button.DoClick = function()
		local size = selected_size()
		local size_limit = outfitter.OutfitMaxSize()

		if size_limit > 0.1 and size > size_limit then
			outfitter.outfitter_maxsize:SetInt(math.ceil(size / 1000 / 1000))
		end

		finish(selected_manifest())
	end

	refresh()
end
