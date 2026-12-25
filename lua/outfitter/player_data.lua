-- Preserve the NetData wire format used by existing clients and other addons.
local channel = "NetData"
local Player = FindMetaTable("Player")
local values = GetNetDataTable and GetNetDataTable() or {}

function GetNetDataTable()
	return values
end

player.GetNetVarsTable = GetNetDataTable

local function set(id, key, value)
	values[id] = values[id] or {}
	values[id][key] = value
end

function Player:GetNetData(key)
	local data = values[self:UserID()]

	return data and data[key]
end

-- Strings occupy the rest of the message, without a trailing null byte.
local function write_value(key, value)
	net.WriteString(key)

	if isstring(value) then
		net.WriteUInt(TYPE_STRING, 8)
		net.WriteData(value, #value)
	else
		net.WriteType(value)
	end
end

local function read_value(bits)
	local key = net.ReadString()
	local kind = net.ReadUInt(8)

	if kind ~= TYPE_STRING then
		return key, net.ReadType(kind)
	end

	local bytes = bits / 8 - #key - 2

	if bytes < 0 or bytes % 1 ~= 0 then
		return
	end

	return key, net.ReadData(bytes)
end

if CLIENT then
	local bursting = false
	player.ModifyNetData = set

	function net.IsPlayerVarsBurst()
		return bursting
	end

	function Player:SetNetData(key, value)
		assert(self == LocalPlayer(), "Only your own player data can be sent")
		net.Start(channel)
		write_value(key, value)
		net.SendToServer()
	end

	net.Receive(channel, function(bits)
		local id = net.ReadUInt(16)

		if id < 2 then
			bursting = id == 1

			return
		end

		id = id - 2
		local key, value = read_value(bits - 16)

		if not key then
			return
		end

		local old = values[id] and values[id][key]
		set(id, key, value)
		local change, override = hook.Run(channel, id, key, value, old)

		if change == true then
			set(id, key, override)
		end
	end)

	return
end

util.AddNetworkString(channel)

-- Preserve ordering during a join burst without flooding a client's net buffer.
local queues = {}

local function flush()
	for recipient, queue in pairs(queues) do
		if not IsValid(recipient) then
			queues[recipient] = nil
		elseif not recipient:IsTimingOut() then
			for _ = 1, 2 do
				local message = queue[queue.first]

				if not message then
					queues[recipient] = nil
					break
				end

				queue[queue.first] = nil
				queue.first = queue.first + 1
				net.Start(channel)
				net.WriteUInt(message.id, 16)

				if message.key then
					write_value(message.key, message.value)
				end

				net.Send(recipient)
			end
		end
	end

	if not next(queues) then
		hook.Remove("Tick", channel)
	end
end

local function enqueue(recipient, id, key, value)
	if not next(queues) then
		hook.Add("Tick", channel, flush)
	end

	local queue = queues[recipient] or { first = 1, last = 0 }
	queues[recipient] = queue

	if queue.last - queue.first >= 50000 then
		ErrorNoHalt("[Outfitter] NetData queue full\n")

		return
	end

	queue.last = queue.last + 1
	queue[queue.last] = { id = id, key = key, value = value }
end

hook.Add("PlayerInitialSpawn", channel, function(recipient)
	enqueue(recipient, 1)

	for _, client in player.Iterator() do
		local id = client:UserID()

		for key, value in pairs(values[id] or {}) do
			enqueue(recipient, id + 2, key, value)
		end
	end

	enqueue(recipient, 0)
end)

hook.Add("PlayerDisconnected", channel, function(client)
	values[client:UserID()] = nil
	queues[client] = nil
end)

function Player:SetNetData(key, value)
	if self:GetNetData(key) == value then
		return
	end

	local id = self:UserID()
	set(id, key, value)

	for _, recipient in ipairs(player.GetHumans()) do
		enqueue(recipient, id + 2, key, value)
	end
end

function Player:NetDataShouldLimit(key, seconds)
	local limits = self.nd_ratelimit or {}
	self.nd_ratelimit = limits
	local now = RealTime()
	local deadline = limits[key] or 0

	if deadline > now then
		return true, now - deadline
	end

	limits[key] = now + (seconds or 1)
end

net.Receive(channel, function(bits, client)
	local key, value = read_value(bits)

	if not key then
		return
	end

	local accepted, override = hook.Run(channel, client, key, value)

	if accepted == true then
		if override ~= nil then
			value = override
		end

		client:SetNetData(key, value)
	end
end)
