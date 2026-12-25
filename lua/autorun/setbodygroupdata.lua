local Player = FindMetaTable("Player")

function Player:GetBodyGroupData()
	return self.BodyGroupData
end

function Player:SetBodyGroupData(value)
	value = math.Clamp(math.floor(value), 0, 2 ^ 32 - 1)

	if SERVER then
		self.BodyGroupData = value
		self:SetSaveValue("SetBodyGroup", value)
	elseif self == LocalPlayer() then
		self.BodyGroupData = value
		net.Start("BodyGroupData")
		net.WriteUInt(value, 32)
		net.SendToServer()
	end
end

if SERVER then
	util.AddNetworkString("BodyGroupData")

	net.Receive("BodyGroupData", function(_, client)
		local value = net.ReadUInt(32)

		if hook.Run("SetBodyGroupData", client, value) ~= false then
			client:SetBodyGroupData(value)
		end
	end)
end
