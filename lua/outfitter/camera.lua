local third_person
local view = {}
local last_rotation

function outfitter.CalcView(client, _, _, fov)
	local rotation_speed = 20
	local angle_offset = outfitter.GetGUIInteractionOffset()
	angle_offset = angle_offset and -angle_offset * rotation_speed * math.pi * 8

	local rotation = RealTime() * rotation_speed

	local phase = (angle_offset and last_rotation or rotation) + (angle_offset or 0)
	last_rotation = angle_offset and last_rotation or rotation

	phase = phase % 360
	local slowdown = math.sin(phase / 360 * math.pi * 2 + math.pi + math.pi * 0.1) * rotation_speed * 0.80

	local angles = Angle(15, ((phase - slowdown) + LocalPlayer():GetAngles().y) % 360, 0)
	view.origin = client:GetPos() + Vector(0, 0, client:OBBMaxs().z * 0.5) - angles:Forward() * 65 - angles:Right() * 20
	view.fov = fov
	view.angles = angles

	return view
end

function outfitter.ShouldDrawLocalPlayer()
	return third_person
end

function outfitter.InThirdperson()
	return third_person
end

local drag_offset

function outfitter.ToggleThirdperson(enabled)
	if enabled == false or (third_person and enabled == nil) then
		hook.Remove("CalcView", "outfitter")
		hook.Remove("ShouldDrawLocalPlayer", "outfitter")
		third_person = false
	elseif not third_person and enabled ~= false then
		third_person = true
		drag_offset = nil

		hook.Add("CalcView", "outfitter", outfitter.CalcView)
		hook.Add("ShouldDrawLocalPlayer", "outfitter", outfitter.ShouldDrawLocalPlayer)
	end
end

function outfitter.GetGUIInteractionOffset()
	return drag_offset
end

local last_x

local function start_drag()
	last_x = input.GetCursorPos()
end

hook.Add("GUIMousePressed", "outfitter", start_drag)

local function update_drag()
	if not last_x then
		return
	end

	local x = input.GetCursorPos()
	drag_offset = (drag_offset or 0) + (x - last_x) / ScrW()
	last_x = x
end

hook.Add("Think", "outfittermintoff", update_drag)

local function stop_drag()
	last_x = nil
end

hook.Add("GUIMouseReleased", "outfitter", stop_drag)

concommand.Add("outfitter_camera_toggle", function(_, _, args)
	if args[1] then
		outfitter.ToggleThirdperson(tobool(args[1]))
	else
		outfitter.ToggleThirdperson()
	end
end, nil, outfitter.L("outfitter_thirdptip"))
