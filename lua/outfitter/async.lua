-- Keep the scheduler private to Outfitter so another addon can use its own co library.
local function resume(thread, ...)
	local ok, err = coroutine.resume(thread, ...)

	if not ok then
		ErrorNoHalt(tostring(err) .. "\n")
	end
end

local function start(_, fn, ...)
	local thread = coroutine.create(fn)
	resume(thread, ...)

	return thread
end

outfitter.co = setmetatable({}, { __call = start })

-- Public entry points can be called from a hook or from a running outfit task.
function outfitter.co.make(fn, ...)
	if coroutine.running() then
		return false
	end

	outfitter.co(fn, ...)

	return true
end

function outfitter.co.sleep(seconds)
	local thread = coroutine.running()
	timer.Simple(seconds, function()
		resume(thread)
	end)

	coroutine.yield()
end

function outfitter.co.waittick()
	outfitter.co.sleep(0)
end

-- Steam may complete a cached download before the caller starts waiting.
local function pack(...)
	return { n = select("#", ...), ... }
end

function outfitter.co.newcb()
	local thread = coroutine.running()
	local waiting, result

	local function done(...)
		if result then
			return
		end

		result = pack(...)

		if waiting then
			resume(thread)
		end
	end

	local function wait()
		if not result then
			waiting = true
			coroutine.yield()
		end

		return unpack(result, 1, result.n)
	end

	return done, wait
end

-- Serialize mounts and Steam requests. A failed task must also release the queue.
function outfitter.co.worker(fn)
	local queue = {}
	local running = false

	local function drain()
		outfitter.co.waittick()

		while #queue > 0 do
			local task = table.remove(queue, 1)
			task.done(pcall(fn, unpack(task.args, 1, task.args.n)))
		end

		running = false
	end

	local function finish(ok, ...)
		if not ok then
			local reason = ...
			error(reason, 2)
		end

		return ...
	end

	return function(...)
		local done, wait = outfitter.co.newcb()
		queue[#queue + 1] = { args = pack(...), done = done }

		if not running then
			running = true
			outfitter.co(drain)
		end

		return finish(wait())
	end
end

function outfitter.co.cached_worker(fn)
	local cache = {}
	local worker = outfitter.co.worker(function(key, ...)
		local result = cache[key]

		if not result then
			result = pack(fn(key, ...))

			if result[1] then
				cache[key] = result
			end
		end

		return unpack(result, 1, result.n)
	end)

	return worker, cache
end
