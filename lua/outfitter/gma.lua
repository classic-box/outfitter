local MAX_FILES = 2 ^ 14
local MAX_FILE_SIZE = 2 ^ 30
local COPY_CHUNK = 1024 * 1024
local MIN_CACHED_SIZE = 10

local MOUNT_PREFIX = "data/"
local CACHE_DIR = "cache/workshop"
local CACHE_PATTERN = CACHE_DIR .. "/*.nolua.gma.dat"
local CACHE_FILE_FORMAT = "%s/%s.nolua.gma.dat"
local DATE_FORMAT = "%y-%m-%d_%H_%M_%S"
local DEFAULT_DESCRIPTION = "{\"type\":\"model\",\"tags\":[\"fun\"],\"description\":\"description\"}"
local STRIP_SUFFIXES = {
	".lua",
	".dx80.vtx",
	".sw.vtx",
	".xbox.vtx",
}

local STRIP_BY_TAIL = {}

for _, suffix in ipairs(STRIP_SUFFIXES) do
	local tail = string.sub(suffix, -4)

	STRIP_BY_TAIL[tail] = STRIP_BY_TAIL[tail] or {}
	table.insert(STRIP_BY_TAIL[tail], suffix)
end

local uid = 0

local function decode_word(data, position)
	local a, b, c, d = string.byte(data, position, position + 3)

	return a + b * 256 + c * 65536 + d * 16777216
end

-- The builder uses absolute offsets because a processor may combine multiple archives.
local function parse(handle)
	local archive, err = gmaparse.Parser(handle, MAX_FILE_SIZE - 2)

	if not archive then
		return nil, err
	end

	local ok, reason = archive:ParseHeader()

	if not ok then
		return nil, reason
	end

	local files = {}

	for index = 1, MAX_FILES + 1 do
		local entry, failure = archive:EnumFiles()

		if failure then
			return nil, failure
		end

		if not entry then
			break
		end

		if index > MAX_FILES then
			return nil, "too many files"
		end

		if entry.readtype ~= index or entry.Size == 0 then
			return nil, "invalid file entry"
		end

		files[index] = { filename = entry.Name, size = entry.Size, crc = entry.CRC, offset = entry.Offset }
	end

	for _, entry in ipairs(files) do
		entry.offset = entry.offset + archive.fileblock
	end

	return {
		fd = handle,
		files = files,
		gma_version = archive.version,
		steamid = { decode_word(archive.steamid, 1), decode_word(archive.steamid, 5) },
		timestamp = { decode_word(archive.timestamp, 1), decode_word(archive.timestamp, 5) },
		required_content = archive.strcontent,
		name = archive.name,
		description = util.JSONToTable(archive.desc),
		author = archive.author,
		addon_version = decode_word(archive.addonver, 1),
	}
end

local function u32(value)
	return string.char(bit.band(value, 0xFF), bit.band(bit.rshift(value, 8), 0xFF), bit.band(bit.rshift(value, 16), 0xFF), bit.rshift(value, 24))
end

local function has_crc(file_meta)
	return file_meta.crc and file_meta.crc ~= 0
end

local function read_file(handle, file_meta)
	handle:Seek(file_meta.offset)

	local data = handle:Read(file_meta.size)

	if not data or #data ~= file_meta.size then
		return nil, "read failed"
	end

	if has_crc(file_meta) and tostring(util.CRC(data)) ~= tostring(file_meta.crc) then
		return false
	end

	return data
end

local function verify_files(meta, collect)
	if collect then
		collect(true)
	end

	for _, file_meta in ipairs(meta.files) do
		local data, err = read_file(file_meta.fd or meta.fd, file_meta)

		if data == nil then
			return nil, err
		end

		if data == false then
			return false, file_meta
		end

		if collect then
			collect(file_meta.size)
		end
	end

	return meta
end

local function pack_header(meta)
	local description = meta.description and util.TableToJSON(meta.description) or DEFAULT_DESCRIPTION

	local parts = {
		"GMAD",
		string.char(meta.gma_version),
		u32(meta.steamid[1]),
		u32(meta.steamid[2]),
		u32(meta.timestamp[1]),
		u32(meta.timestamp[2]),
	}

	if meta.gma_version > 1 then
		table.insert(parts, "\0") -- Required content
	end

	table.insert(parts, (meta.name or "") .. "\0")
	table.insert(parts, description .. "\0")
	table.insert(parts, (meta.author or "") .. "\0")
	table.insert(parts, u32(meta.addon_version))

	for index, file_meta in ipairs(meta.files) do
		assert(file_meta.size < MAX_FILE_SIZE)

		table.insert(parts, u32(index) .. file_meta.filename .. "\0" .. u32(file_meta.size) .. "\0\0\0\0" .. u32(file_meta.crc or 0))
	end

	table.insert(parts, "\0\0\0\0") -- file number 0 (ends listing)

	return table.concat(parts)
end

-- Copy contiguous files in one pass.
local function group_runs(meta, output_offset)
	local runs = {}
	local run

	for _, file_meta in ipairs(meta.files) do
		local handle = file_meta.fd or meta.fd
		local offset = file_meta.offset
		local size = file_meta.size

		if run and run.fd == handle and run.offset + run.size == offset then
			run.size = run.size + size
		else
			run = { fd = handle, offset = offset, size = size }
			table.insert(runs, run)
		end

		file_meta.offset = output_offset
		output_offset = output_offset + size
	end

	return runs, output_offset
end

local function copy_run(source, destination, offset, size, collect)
	source:Seek(offset)

	while size > 0 do
		local chunk_size = size < COPY_CHUNK and size or COPY_CHUNK
		local data = source:Read(chunk_size)

		if not data or #data ~= chunk_size then
			return false
		end

		destination:Write(data)
		size = size - chunk_size

		if collect then
			collect(chunk_size)
		end
	end

	return true
end

local function copy_verified(meta, destination, output_offset, collect)
	for _, file_meta in ipairs(meta.files) do
		local data, err = read_file(file_meta.fd or meta.fd, file_meta)

		if data == nil then
			return nil, err
		end

		if data == false then
			return nil, "file corrupted"
		end

		file_meta.offset = output_offset
		output_offset = output_offset + file_meta.size

		destination:Write(data)

		if collect then
			collect(file_meta.size)
		end
	end

	return output_offset
end

local function build(meta, output, collect, verify_crc)
	if collect then
		collect(true)
	end

	local header = pack_header(meta)
	local output_offset = output:Tell() + #header

	output:Write(header)

	if verify_crc then
		local size, err = copy_verified(meta, output, output_offset, collect)

		if not size then
			return nil, err
		end

		output_offset = size
	else
		local runs, size = group_runs(meta, output_offset)

		for _, run in ipairs(runs) do
			if not copy_run(run.fd, output, run.offset, run.size, collect) then
				return nil, "read failed"
			end
		end

		output_offset = size
	end

	if collect then
		collect(false)
	end

	return output_offset
end

local function should_strip(filename)
	local suffixes = STRIP_BY_TAIL[string.lower(string.sub(filename, -4))]

	if not suffixes then
		return false
	end

	local name = string.lower(filename)

	for i = 1, #suffixes do
		local suffix = suffixes[i]

		if string.find(name, suffix, -#suffix, true) then
			return true
		end
	end

	return false
end

local function strip_files(meta)
	local files = meta.files
	local count = #files
	local kept = 0

	for i = 1, count do
		local file_meta = files[i]

		if not should_strip(file_meta.filename) then
			kept = kept + 1
			files[kept] = file_meta
		end
	end

	for i = count, kept + 1, -1 do
		files[i] = nil
	end

	meta.stripped_count = count - kept

	return meta
end

-- Processors can replace the metadata or return true to stop the chain.
-- The collection callback must not yield inside DownloadUGC.
local function process(input, output, processors, collect, verify_crc)
	local meta, err, detail

	if istable(input) then
		meta = input
	else
		meta, err = parse(input)

		if not meta then
			return nil, err
		end
	end

	for _, processor in ipairs(processors) do
		local next_meta
		next_meta, err, detail = processor(meta)

		if not next_meta then
			return nil, err, detail
		end

		if next_meta == true then
			break
		end

		meta = next_meta
	end

	if meta.error then
		return nil, meta.error, meta
	end

	if meta.ret then
		return meta
	end

	local size
	size, err = build(meta, output, collect, verify_crc)

	if not size then
		return nil, err
	end

	meta.write_size = size

	return meta
end

file.CreateDir("cache")
file.CreateDir(CACHE_DIR)

local function rebuild_nolua_cache_purge(keep_file)
	local files = file.Find(CACHE_PATTERN, "DATA")

	for _, name in ipairs(files or {}) do
		local path = CACHE_DIR .. "/" .. name

		if not keep_file or keep_file(path) ~= true then
			file.Delete(path)
		end
	end
end

---@return string|nil mount_path Path for game.MountGMA.
---@return boolean|string created Whether the archive was rebuilt, or an error on failure.
local function rebuild_nolua(input, id, always_overwrite, collect, verify_crc)
	if not id then
		uid = uid + 1
		id = os.date(DATE_FORMAT) .. "-" .. uid
	end

	local write_path = string.format(CACHE_FILE_FORMAT, CACHE_DIR, id)
	local mount_path = MOUNT_PREFIX .. write_path

	local output = file.Open(write_path, "wb", "DATA")

	if not output then
		if always_overwrite then
			return nil, "not writable"
		end

		if file.Size(write_path, "DATA") > MIN_CACHED_SIZE then
			-- An existing mount can prevent the file from being opened for writing.
			return mount_path, false
		end

		return nil, "not writable"
	end

	local ok, meta, err = pcall(process, input, output, { strip_files }, collect, verify_crc)

	if not ok then
		err = meta
		meta = nil
	end

	output:Close()

	if not meta then
		file.Delete(write_path)

		return nil, err
	end

	return mount_path, true
end

outfitter.gma = {
	build = build,
	parse = parse,
	verify_files = verify_files,
	process = process,
	strip_files = strip_files,
	rebuild_nolua = rebuild_nolua,
	rebuild_nolua_cache_purge = rebuild_nolua_cache_purge,
}
