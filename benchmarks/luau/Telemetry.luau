-- A small streaming parser, ring buffer and rolling statistics.
local function parse(line)
	local time, device, value, flags = string.match(line, "^(%d+)|([%w_]+)|([^|]+)|(.*)$")
	if not time then
		return nil, "format"
	end
	local number = tonumber(value)
	if not number or number < -80 or number > 160 then
		return nil, "range"
	end
	local tags = {}
	for key, text in string.gmatch(flags, "(%w+)=([^,]+)") do
		tags[key] = text
	end
	if tags.status == "offline" then
		return nil, "offline"
	end
	return {
		time = tonumber(time),
		device = device,
		value = number,
		zone = tags.zone or "unknown",
	}
end

local function makeWindow(capacity)
	local buffer = table.create(capacity)
	local cursor = 1
	local count = 0
	local sum, squares = 0, 0

	local function append(value)
		if count == capacity then
			local expired = buffer[cursor]
			sum -= expired
			squares -= expired * expired
		else
			count += 1
		end
		buffer[cursor] = value
		cursor = cursor % capacity + 1
		sum += value
		squares += value * value
	end

	local function statistics()
		if count == 0 then
			return 0, 0, 0
		end
		local mean = sum / count
		local variance = math.max(0, squares / count - mean * mean)
		local sorted = table.clone(buffer)
		table.sort(sorted)
		local percentile = sorted[math.ceil(0.9 * count)]
		return mean, math.sqrt(variance), percentile
	end

	return append, statistics
end

local function collector(capacity)
	local sensors = {}
	local rejected = {}
	local alarms = {}
	local seen = 0

	local function reject(reason)
		rejected[reason] = (rejected[reason] or 0) + 1
	end

	local function accept(line)
		local packet, reason = parse(line)
		if not packet then
			reject(reason)
			return false
		end
		local sensor = sensors[packet.device]
		if not sensor then
			local append, statistics = makeWindow(capacity)
			sensor = {
				push = append,
				read = statistics,
				last = -1,
				count = 0,
			}
			sensors[packet.device] = sensor
		end
		if packet.time <= sensor.last then
			reject("stale")
			return false
		end
		local mean, deviation = sensor.read()
		if sensor.count >= capacity and math.abs(packet.value - mean) > math.max(4, deviation * 3) then
			local message = string.format("%s:%s@%d", packet.zone, packet.device, packet.time)
			table.insert(alarms, message)
		end
		sensor.last = packet.time
		sensor.count += 1
		sensor.push(packet.value)
		seen += 1
		return true
	end

	local function report()
		local lines = {}
		for name, sensor in pairs(sensors) do
			local mean, deviation, high = sensor.read()
			table.insert(lines, string.format("%s %d %.3f %.3f %.1f", name, sensor.count, mean, deviation, high))
		end
		for reason, count in pairs(rejected) do
			table.insert(lines, string.format("skip %s %d", reason, count))
		end
		table.sort(lines)
		return table.concat(lines, "\n"), table.concat(alarms, ","), seen
	end

	return accept, report
end

local function generate(count)
	return coroutine.wrap(function()
		for tick = 1, count do
			local device = string.format("sensor_%d", tick % 4)
			local value = 20 + tick % 5
			if tick % 17 == 0 then
				value += 35
			end
			local flags = if tick % 13 == 0 then "status=offline" else "zone=north"
			local line = string.format("%d|%s|%d|%s", tick, device, value, flags)
			coroutine.yield(line)
			if tick % 23 == 0 then
				coroutine.yield(line)
			end
		end
	end)
end

local accept, report = collector(7)
assert(not accept("bad data"))
assert(not accept("1|sensor_1|900|zone=west"))
local accepted = 0
for line in generate(160) do
	if accept(line) then
		accepted += 1
	end
end
local summary, alarms, count = report()
assert(count == accepted and count == 148)
print(summary)
print("warnings", alarms)
print("accepted", count)
