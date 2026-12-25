module("gmaparse", package.seeall)

local MAX_VERSION = 3
local MAX_STRCONTENT = 1024
local MAX_ENTRY_SIZE = 1024 * 1024 * 256
local READ_AHEAD = 64 * 1024

local GMA = {}
local Meta = {
	__index = GMA,

	__tostring = function(_)
		return "GMAD Parser"
	end,
}

local function fill(self, need)
	local available = #self.buf - self.pos + 1

	if available >= need then
		return true
	end

	local handle = self.file
	local parts = { string.sub(self.buf, self.pos) }
	local next_offset = self.buf_offset + #self.buf

	self.buf_offset = self.buf_offset + self.pos - 1
	self.pos = 1

	handle:Seek(next_offset)

	while available < need do
		local data = handle:Read(READ_AHEAD)

		if not data or data == "" then
			self.buf = table.concat(parts)

			return false
		end

		table.insert(parts, data)
		available = available + #data
	end

	self.buf = table.concat(parts)

	return true
end

local function reposition(self, offset)
	local pos = offset - self.buf_offset + 1

	if pos >= 1 and pos <= #self.buf + 1 then
		self.pos = pos

		return
	end

	self.buf = ""
	self.buf_offset = offset
	self.pos = 1
end

local function read_bytes(self, count)
	if not fill(self, count) then
		return nil
	end

	local pos = self.pos
	self.pos = pos + count

	return string.sub(self.buf, pos, pos + count - 1)
end

local function read_u8(self)
	if not fill(self, 1) then
		return nil
	end

	local pos = self.pos
	self.pos = pos + 1

	return string.byte(self.buf, pos)
end

local function read_u32(self)
	local pos = self.pos

	if pos + 3 > #self.buf then
		if not fill(self, 4) then
			return nil
		end

		pos = self.pos
	end

	local a, b, c, d = string.byte(self.buf, pos, pos + 3)
	self.pos = pos + 4

	return a + b * 256 + c * 65536 + d * 16777216
end

local function read_cstring(self)
	local from = self.pos

	while true do
		local nul = string.find(self.buf, "\0", from, true)

		if (nul or #self.buf + 1) - self.pos > 1048576 then
			return nil
		end

		if nul then
			local value = string.sub(self.buf, self.pos, nul - 1)
			self.pos = nul + 1

			return value
		end

		local scanned = #self.buf - self.pos + 1

		if not fill(self, scanned + 1) then
			return nil
		end

		from = self.pos + scanned
	end
end

function Parser(handle, max_entry_size)
	local owns_file = isstring(handle)

	if owns_file then
		handle = file.Open(handle, "rb", "GAME")
	end

	if not handle then
		return nil, "nofile"
	end

	local origin = handle:Tell()

	local archive = setmetatable({
		file = handle,
		tmp_entry = {},
		max_entry_size = max_entry_size or MAX_ENTRY_SIZE,
		_iOffset = 0,
		buf = handle:Read(READ_AHEAD) or "",
		buf_offset = origin,
		pos = 1,
	}, Meta)

	local magic = read_bytes(archive, 4)
	local version = read_u8(archive)

	if magic ~= "GMAD" or not version or version > MAX_VERSION then
		if owns_file then
			handle:Close()
		end

		return nil, magic == "GMAD" and version and "newformat" or "notgma"
	end

	archive.version = version

	return archive
end

function GMA:IsValid()
	return self.file and self:ParseHeader() and true or false
end

function GMA:GetFile()
	return self.file
end

function GMA:Close()
	local handle = self.file
	handle:Close()

	self.file = false
	self.buf = ""
end

function GMA:_ParseFail(reason)
	self.parsed_header = false
	self.parse_error = reason or "?"
	self.error = "Parsing failed: " .. tostring(reason)

	return nil, reason
end

function GMA:GetError()
	return self.error
end

function GMA:ParseHeader()
	if self.parsed_header ~= nil then
		return self.parsed_header
	end

	self.parsed_header = false

	local steam_id = read_bytes(self, 8)
	local timestamp = read_bytes(self, 8)

	if not (steam_id and timestamp) then
		return self:_ParseFail("eof")
	end

	self.steamid = steam_id
	self.timestamp = timestamp

	local required_content = {}

	if self.version > 1 then
		for i = 1, MAX_STRCONTENT + 1 do
			local requirement = read_cstring(self)

			if not requirement then
				return self:_ParseFail("eof")
			end

			if requirement == "" then
				break
			end

			if i > MAX_STRCONTENT then
				return self:_ParseFail("too many required items")
			end

			table.insert(required_content, requirement)
		end
	end

	self.strcontent = required_content

	local name = read_cstring(self)
	local description = read_cstring(self)
	local author = read_cstring(self)
	local addon_version = read_bytes(self, 4)

	if not (name and description and author and addon_version) then
		return self:_ParseFail("eof")
	end

	self.name = name
	self.desc = description
	self.author = author
	self.addonver = addon_version
	self.file_enum = self.buf_offset + self.pos - 1
	self.parsed_header = true

	return true
end

function GMA:EnumFiles(reset)
	if reset or self.parsed_filelist == nil then
		self.parsed_filelist = false
		self._iOffset = 0

		reposition(self, self.file_enum)
	end

	assert(not self.parsed_filelist)

	local file_number = read_u32(self)

	if not file_number then
		return self:_ParseFail("eof")
	end

	if file_number == 0 then
		self.fileblock = self.buf_offset + self.pos - 1

		if self.fileblock + self._iOffset > self.file:Size() then
			return self:_ParseFail("eof")
		end

		self.parsed_filelist = true
		self.file:Seek(self.fileblock)

		return false
	end

	local name = read_cstring(self)
	local size = read_u32(self)
	local size_high = read_u32(self)
	local crc = read_u32(self)

	if not (name and size and size_high and crc) then
		return self:_ParseFail("eof")
	end

	if size_high ~= 0 then
		return self:_ParseFail("4gbfile")
	end

	if size > self.max_entry_size then
		return self:_ParseFail("bigsize")
	end

	local entry = self.tmp_entry
	entry.readtype = file_number
	entry.Name = name
	entry.Size = size
	entry.CRC = crc
	entry.Offset = self._iOffset

	self._iOffset = self._iOffset + size

	return entry
end

function GMA:SeekToFileOffset(offset)
	assert(self.parsed_filelist)

	if istable(offset) then
		offset = offset.Offset
	end

	local handle = self.file
	local absolute_offset = self.fileblock + offset
	local size = self.size

	if not size then
		size = handle:Size()
		self.size = size
	end

	if absolute_offset > size then
		print("offset too big", absolute_offset - size)

		return false
	end

	handle:Seek(absolute_offset)

	return handle:Tell() == absolute_offset
end

function GMA:ReadEntry(file_entry, fast)
	local offset = file_entry.Offset
	local size = file_entry.Size

	local seek_ok = self:SeekToFileOffset(offset)

	if not seek_ok then
		return nil, "seekfail"
	end

	local data = self.file:Read(size)

	if not data then
		return nil, "nodata"
	end

	if #data ~= size then
		return nil, "eof"
	end

	if not fast and tostring(util.CRC(data)) ~= tostring(file_entry.CRC) then
		return nil, "crc"
	end

	return data
end
