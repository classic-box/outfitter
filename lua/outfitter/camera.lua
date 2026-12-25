module("outfitter", package.seeall)

local viewing
local view = {}
local last_time

function CalcView(client, pos, oang, fov)
	local speedup = 20
	local off = GetGUIInteractionOffset()
	off = off and -off * speedup * math.pi * 8

	local speedytime = RealTime() * speedup

	local t = (off and last_time or speedytime) + (off or 0)
	last_time = off and last_time or speedytime

	t = t % 360
	local slowdown = math.sin(t / 360 * math.pi * 2 + math.pi + math.pi * 0.1) * speedup * 0.80

	local ang = Angle(15, ((t - slowdown) + LocalPlayer():GetAngles().y) % 360, 0)
	view.origin = client:GetPos() + Vector(0, 0, client:OBBMaxs().z * 0.5) - ang:Forward() * 65 - ang:Right() * 20
	view.fov = fov
	view.angles = ang

	return view
end

function ShouldDrawLocalPlayer()
	return viewing
end

function InThirdperson()
	return viewing
end

local off

function ToggleThirdperson(want)
	if want == false or (viewing and want == nil) then
		hook.Remove("CalcView", Tag)
		hook.Remove("ShouldDrawLocalPlayer", Tag)
		viewing = false
	elseif not viewing and want ~= false then
		viewing = true
		off = nil

		hook.Add("CalcView", Tag, CalcView)
		hook.Add("ShouldDrawLocalPlayer", Tag, ShouldDrawLocalPlayer)
	end
end

function GetGUIInteractionOffset()
	return off
end

local last_x

local function start_drag()
	last_x = input.GetCursorPos()
end

hook.Add("GUIMousePressed", Tag, start_drag)

local function update_drag()
	if not last_x then
		return
	end

	local x = input.GetCursorPos()
	off = (off or 0) + (x - last_x) / ScrW()
	last_x = x
end

hook.Add("Think", Tag .. "mintoff", update_drag)

local function stop_drag()
	last_x = nil
end

hook.Add("GUIMouseReleased", Tag, stop_drag)

concommand.Add("outfitter_camera_toggle", function(_, _, args)
	if args[1] then
		ToggleThirdperson(tobool(args[1]))
	else
		ToggleThirdperson()
	end
end, nil, "Toggle thirdperson camera")
