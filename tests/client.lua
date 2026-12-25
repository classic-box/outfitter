dofile("tests/window.lua")
dofile("tests/archives.lua")

local addon = outfitter
local me = LocalPlayer()

local function run(fn, ...)
	local thread = addon.co(fn, ...)
	timer.flush()
	assert(coroutine.status(thread) == "dead", "task did not finish")
end

local calls = 0
local cached = addon.co.cached_worker(function(key)
	calls = calls + 1
	addon.co.waittick()

	return key, nil, "done"
end)

local completed = 0

for _ = 1, 2 do
	addon.co(function()
		local value, empty, status = cached("same")
		assert(value == "same" and empty == nil and status == "done")
		completed = completed + 1
	end)
end
timer.flush()
assert(calls == 1 and completed == 2)

local first = true
local retry = addon.co.cached_worker(function()
	if first then
		first = false

		return nil, "retry"
	end

	return true
end)

run(function()
	assert(select(2, retry("key")) == "retry")
	assert(retry("key"))
end)

local children = { ["100"] = { "200", "300" }, ["200"] = { "300" }, ["300"] = { "100" } }

for i = 1, 18 do
	children[tostring(i)] = { tostring(i + 1) }
end

function steamworks.FileInfo(id, callback)
	callback({ title = id, size = 30000000, children = children[id] })
end

local manifest = assert(addon.MakeDependencyManifest({ "200", "300" }))
run(function()
	local graph = assert(addon.coResolveWSDependencies("100"))
	assert(graph.count == 2 and table.concat(graph.order, ",") == "300,200")
	local _, error_code, size = addon.coPlanWSDependencies("100", manifest)
	assert(error_code == "oversize" and size == 90000000)
	addon.TemporarilyAllowWS("100")
	local plan = assert(addon.coPlanWSDependencies("100", manifest))
	assert(plan.total_size == size and plan.dependency_size == 60000000)
	addon.ClearTemporaryAllows()
	assert(not addon.coPlanWSDependencies("100", addon.MakeDependencyManifest({ "100" })))
	assert(not addon.coResolveWSDependencies("1"))
end)

local url = "https://example.org/outfit.gma"
local other = {
	GetFriendStatus = function()
		return "none"
	end,
}
assert(select(2, addon.AllowedHTTPURLFor(url, other)) == "http-untrusted")
addon.AllowHTTPURLForSelf(url)
assert(addon.AllowedHTTPURLFor(url, me))
assert(not addon.AllowedHTTPURLFor(url, other))
gurl = {
	check_url = function()
		return true
	end,
}
local mode = GetConVar("outfitter_allow_http")
mode:SetInt(0)
assert(select(2, addon.AllowedHTTPURLFor(url, other)) == "http-manual")
mode:SetInt(2)
assert(select(2, addon.AllowedHTTPURLFor(url, other)) == "http-friends")
mode:SetInt(1)
local warned
addon.ShowHTTPWarning = function()
	warned = true
end
assert(select(2, addon.AllowedHTTPURLFor(url, other)) == "http-warning" and warned)
addon.SetHTTPWarningShown()
assert(addon.AllowedHTTPURLFor(url, other))
mode:SetInt(0)
addon.AllowHTTPURLManually(url)
assert(addon.AllowedHTTPURLFor(url, other))
gurl = nil
assert(not addon.AllowedHTTPURLFor(url, other))

local model = "models/player/test.mdl"
addon.GUIAddHistory("100", "test", model)
addon.GUIAddHistory(100, "updated", model)
local history = addon.GUIGetHistory()
assert(#history == 1 and history[1][2] == model and history[1][3] == "updated")
addon.GUIClearHistory()
assert(#history == 0)
assert(not addon.api.apply({ mdl = model, download_path = "100", dependency_manifest = { version = 3 } }))

local builder = mdlinspect.BodyPartBuilder({ { name = "top", base = 1, nummodels = 2 }, { name = "boots", base = 2, nummodels = 3 } }, 0)
assert(builder:Set("boots", 2) and builder:Set("top", 1) and builder:GetValue() == 5)
assert(not builder:Set("top", 2))

-- Race an older pending download against a newer local choice.
local original_acquire = addon.AcquireAssets
local current = "models/player/current.mdl"
local worn = {}

function me:EnforceModel(path)
	worn[#worn + 1] = path

	return true
end

hook.Remove("OutfitApply", addon.Tag)
addon.UIOnEnforce = function() end
local available = {}
addon.HasMDL = function(path)
	return available[path]
end

addon.AcquireAssets = function(_, client, path)
	if path == model then
		client:SetWantOutfit(current, "300")
		addon.co.waittick()
	end

	available[path] = true

	return true
end
me:SetWantOutfit(model, "200")
timer.flush()
assert(#worn == 1 and worn[1] == current)
addon.AcquireAssets = original_acquire

addon.UIMsg = function() end
me:OutfitSetInfo(model, "100", 3, { boots = 2 }, manifest)
me.BodyGroupData = 4
addon.SetAutowear()
local saved = assert(addon.GetAutowear())
assert(saved.mdl == model and saved.skin == 3 and saved.setbodygroupdata == 4)
assert(saved.bodygroup.boots == 2 and #saved.dependency_manifest.dependencies == 2)

local function outfit(path)
	return { path = path, models = { { Name = model }, { Name = current } }, extra = { hands = {} } }
end

addon.FetchOutfit = function(source)
	if source == "200" then
		addon.co.waittick()
	end

	return outfit(source)
end
addon.UIChoseWorkshop("200")
addon.UIChoseWorkshop("300")
timer.flush()
assert(addon.UIGetWSID() == 300 and not addon.UIGetChosenMDL())

local applied
addon.OnChangeOutfit = function(_, path, source, skin, groups, dependencies)
	applied = { path, source, skin, groups, dependencies }
end

addon.coMountWS = function()
	return true
end

addon.EnforceHands = function() end
addon.RequestSkin = function() end
addon.BroadcastMyOutfit = function() end
me.SetBodyGroupData = function() end
run(addon.coDoAutowear)
assert(applied[1] == model and applied[2] == "100" and applied[3] == 3)
assert(applied[4].boots == 2 and #applied[5].dependencies == 2)
assert(addon.UIGetWSID() == 100 and addon.UIGetChosenMDL() == 1)
addon.ClearAutowear()
assert(not addon.GetAutowear())

-- An older echo must not replace the client's latest selection.
local sent
local function noop() end
net.Start = noop
net.WriteString = noop
net.WriteUInt = noop
net.WriteData = function(payload)
	sent = payload
end
net.SendToServer = noop
TYPE_STRING = 4
assert(addon.NetworkOutfit(model, "100"))
me:OutfitSetInfo(current, "300")
applied = nil

local function receive(payload)
	local reads = { me:UserID() + 2, TYPE_STRING }
	net.ReadUInt = function()
		return table.remove(reads, 1)
	end
	net.ReadString = function()
		return "OF"
	end
	net.ReadData = function(size)
		assert(size == #payload)
		return payload
	end
	net.receivers.NetData(8 * (#payload + 6))
end

receive(sent)
assert(not applied)
receive(assert(addon.EncodeOW(model, "500", manifest)))
assert(applied[1] == model and applied[2] == "500" and #applied[5].dependencies == 2)
