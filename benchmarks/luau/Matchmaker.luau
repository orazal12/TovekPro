-- Region queues with rating windows and balanced two-player teams.
local Queue = {}
Queue.__index = Queue

function Queue.new(region)
	return setmetatable({
		region = region,
		entries = {},
		byId = {},
		history = {},
	}, Queue)
end

function Queue:join(player, now)
	if self.byId[player.id] then
		return false, "duplicate"
	end
	local ping = player.pings[self.region]
	if not ping or ping > 180 then
		return false, "latency"
	end
	local entry = {
		player = player,
		arrived = now,
		ping = ping,
	}
	self.byId[player.id] = entry
	table.insert(self.entries, entry)
	return true
end

function Queue:leave(id)
	local entry = self.byId[id]
	if not entry then
		return false
	end
	self.byId[id] = nil
	local index = table.find(self.entries, entry)
	table.remove(self.entries, index)
	return true
end

local function tolerance(entry, now)
	local waited = math.max(0, now - entry.arrived)
	return math.clamp(30 + 4 * waited, 30, 400)
end

local function candidatesFor(entries, leader, now)
	local candidates = {}
	local limit = tolerance(leader, now)
	for _, entry in ipairs(entries) do
		if entry == leader then
			continue
		end
		local distance = math.abs(entry.player.rating - leader.player.rating)
		if distance > math.min(limit, tolerance(entry, now)) then
			continue
		end
		local loss = distance * 2 + entry.ping - math.min(60, now - entry.arrived)
		table.insert(candidates, { entry = entry, loss = loss })
	end
	table.sort(candidates, function(a, b)
		if a.loss == b.loss then
			return a.entry.player.id < b.entry.player.id
		end
		return a.loss < b.loss
	end)
	return candidates
end

local function split(players)
	local best = math.huge
	local red, blue
	for partner = 2, 4 do
		local other = {}
		for index = 2, 4 do
			if index ~= partner then
				table.insert(other, players[index])
			end
		end
		local difference = math.abs(players[1].rating + players[partner].rating
			- other[1].rating - other[2].rating)
		local penalty = if players[1].role == players[partner].role then 50 else 0
		if other[1].role == other[2].role then
			penalty += 50
		end
		if difference + penalty < best then
			best = difference + penalty
			red, blue = { players[1], players[partner] }, other
		end
	end
	return red, blue, best
end

function Queue:match(now)
	if #self.entries < 4 then
		return nil
	end
	for _, leader in ipairs(self.entries) do
		local candidates = candidatesFor(self.entries, leader, now)
		if #candidates < 3 then
			continue
		end
		local players = { leader.player }
		for index = 1, 3 do
			table.insert(players, candidates[index].entry.player)
		end
		local red, blue, score = split(players)
		for _, player in ipairs(players) do
			assert(self:leave(player.id))
		end
		local match = {
			red = red,
			blue = blue,
			score = score,
			waited = now - leader.arrived,
		}
		table.insert(self.history, match)
		return match
	end
	return nil
end

function Queue:report()
	local function names(team)
		local result = {}
		for _, player in ipairs(team) do
			table.insert(result, player.name)
		end
		return table.concat(result, "+")
	end
	local longest = 0
	for round, match in ipairs(self.history) do
		longest = math.max(longest, match.waited)
		print(round, names(match.red), names(match.blue), match.score)
	end
	print(self.region, longest, #self.entries)
end

local queue = Queue.new("south")
local rejected = 0
for id = 1, 28 do
	local player = {
		id = id,
		name = string.format("P%02d", id),
		role = if id % 3 == 0 then "support" else "scout",
		rating = 900 + (id * 47) % 380,
		pings = { south = 25 + (id * 19) % 170 },
	}
	if not queue:join(player, id) then
		rejected += 1
	else
		assert(not queue:join(player, id))
	end
end

for now = 30, 150, 5 do
	while queue:match(now) do
		assert(#queue.entries + #queue.history * 4 + rejected == 28)
	end
end
assert(#queue.history > 0 and #queue.entries < 4)
queue:report()
