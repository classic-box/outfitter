module("outfitter", package.seeall)

local function dependency_file_info_error(file_info)
	if not file_info or not file_info.title then
		return "fileinfo"
	end

	if file_info.error and file_info.error ~= "" then
		return "fileinfo: " .. tostring(file_info.error)
	end

	if tonumber(file_info.size or 0) == 0 then
		return "undownloadable"
	end
end

local MAX_DEPENDENCY_DEPTH = 16

function coResolveWSDependencies(workshop_id)
	workshop_id = tostring(workshop_id)

	local graph = {
		root = workshop_id,
		nodes = {},
		order = {},
		count = 0,
	}

	local function resolve(id, depth)
		id = tostring(id)

		local node = graph.nodes[id]

		if node then
			return true
		end

		if depth > MAX_DEPENDENCY_DEPTH then
			return nil, "dependency depth limit (" .. MAX_DEPENDENCY_DEPTH .. ")"
		end

		if depth > 0 and graph.count >= MAX_DEPENDENCY_COUNT then
			return nil, "dependency count limit (" .. MAX_DEPENDENCY_COUNT .. ")"
		end

		local file_info = co_steamworks_FileInfo(id)
		local fileinfo_error = dependency_file_info_error(file_info)
		node = {
			size = tonumber(file_info and file_info.size or 0) or 0,
			title = file_info and file_info.title,
			children = {},
			error = fileinfo_error,
		}
		graph.nodes[id] = node

		if depth > 0 then
			graph.count = graph.count + 1
		end

		if fileinfo_error and depth == 0 then
			return nil, id .. ": " .. fileinfo_error
		end

		for _, child in next, file_info and file_info.children or {} do
			child = tostring(child)
			node.children[#node.children + 1] = child

			local ok, err = resolve(child, depth + 1)

			if not ok then
				return nil, err
			end
		end

		if depth > 0 then
			graph.order[#graph.order + 1] = id
		end

		return true
	end

	local ok, err = resolve(workshop_id, 0)

	if not ok then
		return nil, err
	end

	return graph
end

function coPlanWSDependencies(workshop_id, dependency_manifest)
	local manifest, err = NormalizeDependencyManifest(dependency_manifest)

	if not manifest then
		return nil, err or "dependency manifest"
	end

	local plan = {
		order = {},
		dependency_size = 0,
		total_size = 0,
		failures = {},
	}

	if #manifest.dependencies == 0 then
		return plan
	end

	local graph, graph_error = coResolveWSDependencies(workshop_id)

	if not graph then
		return nil, graph_error
	end

	local root = graph.nodes[graph.root]
	plan.total_size = root and root.size or 0

	local selected = {}

	for _, id in next, manifest.dependencies do
		local node = graph.nodes[id]

		if id == graph.root then
			return nil, "invalid dependency"
		elseif not node then
			plan.failures[#plan.failures + 1] = id .. ": unavailable"
		elseif node.error then
			plan.failures[#plan.failures + 1] = id .. ": " .. node.error
		else
			selected[id] = true
			plan.dependency_size = plan.dependency_size + node.size
			plan.total_size = plan.total_size + node.size
		end
	end

	local maxsize = OutfitMaxSize()

	if maxsize > 0.1 and plan.total_size > maxsize and not IsTemporarilyAllowed(workshop_id) then
		return nil, "oversize", plan.total_size
	end

	for _, id in next, graph.order do
		if selected[id] then
			plan.order[#plan.order + 1] = id
		end
	end

	return plan
end

local function mount_children(_, workshop_id, dependency_manifest)
	local plan, err, err2 = coPlanWSDependencies(workshop_id, dependency_manifest)

	if not plan then
		return nil, err, err2
	end

	local failures = {}

	for _, failure in next, plan.failures do
		failures[#failures + 1] = failure
	end

	for _, id in next, plan.order do
		local path, download_error = coFetchWS(id, true)

		if path then
			local ok, blacklist_err = GMABlacklist(path, id)

			if ok then
				ok, download_error = coMountWS(path)
			else
				download_error = "blocked: " .. tostring(blacklist_err)
			end

			if not ok then
				failures[#failures + 1] = id .. ": " .. tostring(download_error)
			end
		else
			failures[#failures + 1] = id .. ": " .. tostring(download_error)
		end
	end

	if failures[1] then
		return nil, "dependency failed", table.concat(failures, "; ")
	end

	return true
end

local mount_dependencies = co.cached_worker(mount_children)

function coMountWSChildren(workshop_id, dependency_manifest)
	if not dependency_manifest then
		return true
	end

	local key = tostring(workshop_id) .. "|" .. DependencyManifestID(dependency_manifest)

	return mount_dependencies(key, workshop_id, dependency_manifest)
end
