-- A local signal implementation with reentrant dispatch.
local Signal = {}
Signal.__index = Signal
local Connection = {}
Connection.__index = Connection

function Connection:Disconnect()
	if not self.Connected then
		return false
	end
	self.Connected = false
	self.signal.dirty = true
	if self.signal.depth == 0 then
		self.signal:compact()
	end
	return true
end

function Signal.new(name)
	return setmetatable({
		name = name,
		handlers = {},
		depth = 0,
		dirty = false,
		pending = {},
	}, Signal)
end

function Signal:compact()
	if not self.dirty then
		return
	end
	local write = 1
	for _, connection in ipairs(self.handlers) do
		if connection.Connected then
			self.handlers[write] = connection
			write += 1
		end
	end
	for index = write, #self.handlers do
		self.handlers[index] = nil
	end
	self.dirty = false
end

function Signal:Connect(callback)
	assert(type(callback) == "function", "callback is not a function")
	local connection = setmetatable({
		Connected = true,
		callback = callback,
		signal = self,
	}, Connection)
	table.insert(self.handlers, connection)
	return connection
end

function Signal:Once(callback)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		return callback(...)
	end)
	return connection
end

function Signal:Fire(...)
	self.depth += 1
	local delivered = 0
	local errors = {}
	local limit = #self.handlers
	for index = 1, limit do
		local connection = self.handlers[index]
		if not connection.Connected then
			continue
		end
		local ok, message = pcall(connection.callback, ...)
		if ok then
			delivered += 1
		else
			table.insert(errors, tostring(message))
		end
	end
	self.depth -= 1
	if self.depth == 0 then
		self:compact()
	end
	return delivered, errors
end

function Signal:Defer(...)
	table.insert(self.pending, table.pack(...))
end

function Signal:Flush()
	local queue = self.pending
	self.pending = {}
	local total = 0
	for _, payload in ipairs(queue) do
		local count, errors = self:Fire(table.unpack(payload, 1, payload.n))
		total += count
		for _, message in ipairs(errors) do
			print(self.name, message)
		end
	end
	return total
end

function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		local ok, reason = coroutine.resume(thread, ...)
		assert(ok, reason)
	end)
	return coroutine.yield()
end

local RunService = {
	Heartbeat = Signal.new("Heartbeat"),
	Stepped = Signal.new("Stepped"),
}
local history = {}
local elapsed = 0
local function record(label, value)
	table.insert(history, string.format("%s=%.2f", label, value))
end

RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	record("total", elapsed)
end)

local second
RunService.Heartbeat:Once(function(dt)
	second:Disconnect()
	RunService.Heartbeat:Fire(dt / 2)
end)
second = RunService.Heartbeat:Connect(function()
	error("disconnected callback ran", 0)
end)

local observer = coroutine.create(function()
	local time, dt = RunService.Stepped:Wait()
	record("start", time)
	record("step", dt)
	local delta = RunService.Heartbeat:Wait()
	record("next", delta)
end)
assert(coroutine.resume(observer))
RunService.Stepped:Fire(12, 0.25)

for index = 1, 6 do
	RunService.Heartbeat:Defer(index / 8)
end
assert(RunService.Heartbeat:Flush() == 7)
assert(coroutine.status(observer) == "dead")
assert(not second:Disconnect())
assert(#RunService.Heartbeat.handlers == 1)
local remote = { OnServerEvent = Signal.new("join") }
remote.OnServerEvent:Connect(function(player, ...)
	local count = select("#", ...)
	record(player.Name, count)
end)
remote.OnServerEvent:Defer({ Name = "guest" }, nil, 4, nil)
assert(remote.OnServerEvent:Flush() == 1)
print(table.concat(history, "|"))
