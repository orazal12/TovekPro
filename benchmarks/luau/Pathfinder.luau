-- Weighted A* over a grid, with a binary heap and deterministic tie breaks.
local moves = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }
local terrain = { ["."] = 1, ["~"] = 4, ["^"] = 7 }

local function before(a, b)
	if a.score == b.score then
		return a.id < b.id
	end
	return a.score < b.score
end

local function push(heap, entry)
	local index = #heap + 1
	while index > 1 do
		local parent = math.floor(index / 2)
		if not before(entry, heap[parent]) then
			break
		end
		heap[index] = heap[parent]
		index = parent
	end
	heap[index] = entry
end

local function pop(heap)
	local result = heap[1]
	local last = table.remove(heap)
	if #heap == 0 then
		return result
	end
	local index = 1
	while index * 2 <= #heap do
		local child = index * 2
		if child < #heap and before(heap[child + 1], heap[child]) then
			child += 1
		end
		if not before(heap[child], last) then
			break
		end
		heap[index] = heap[child]
		index = child
	end
	heap[index] = last
	return result
end

local function makeGrid(rows)
	local width = #rows[1]
	local height = #rows
	local costs = table.create(width * height, 0)
	for y, row in ipairs(rows) do
		assert(#row == width)
		for x = 1, width do
			local tile = string.sub(row, x, x)
			costs[(y - 1) * width + x] = terrain[tile] or 0
		end
	end

	local function encode(x, y)
		if x < 1 or x > width or y < 1 or y > height then
			return nil
		end
		return (y - 1) * width + x
	end

	local function decode(id)
		return (id - 1) % width + 1, math.floor((id - 1) / width) + 1
	end

	local function trace(parents, id)
		local path = {}
		while id do
			table.insert(path, id)
			id = parents[id]
		end
		for index = 1, math.floor(#path / 2) do
			local opposite = #path - index + 1
			path[index], path[opposite] = path[opposite], path[index]
		end
		return path
	end

	local function route(startX, startY, goalX, goalY)
		local start = encode(startX, startY)
		local goal = encode(goalX, goalY)
		if not start or not goal or costs[start] == 0 or costs[goal] == 0 then
			return nil, "blocked"
		end
		local frontier = {}
		local distances = { [start] = 0 }
		local parents = {}
		local visits = 0
		push(frontier, { id = start, score = 0, cost = 0 })
		while #frontier > 0 do
			local current = pop(frontier)
			if current.cost ~= distances[current.id] then
				continue
			end
			visits += 1
			if current.id == goal then
				return trace(parents, goal), current.cost, visits
			end
			local x, y = decode(current.id)
			for _, delta in ipairs(moves) do
				local nx, ny = x + delta[1], y + delta[2]
				local neighbor = encode(nx, ny)
				if not neighbor or costs[neighbor] == 0 then
					continue
				end
				local cost = current.cost + costs[neighbor]
				if cost < (distances[neighbor] or math.huge) then
					distances[neighbor] = cost
					parents[neighbor] = current.id
					local remaining = math.abs(nx - goalX) + math.abs(ny - goalY)
					push(frontier, { id = neighbor, cost = cost, score = cost + remaining })
				end
			end
		end
		return nil, "unreachable"
	end

	return route, decode
end

local route, decode = makeGrid({
	"...~....#...",
	".##~.##.#.#.",
	"...~.^..#.#.",
	".#.#.^....#.",
	".#.#.####.#.",
	"...#...~~...",
	"#..###..##..",
	"...^........",
})

for _, query in ipairs({
	{ 1, 1, 12, 8 },
	{ 12, 1, 1, 8 },
	{ 4, 1, 4, 1 },
	{ 1, 1, 2, 2 },
	{ 0, 1, 1, 1 },
	{ 3, 3, 7, 4 },
}) do
	local path, cost, visits = route(table.unpack(query))
	if not path then
		print("no route", cost)
		continue
	end
	local lastX, lastY = decode(path[1])
	for i = 2, #path do
		local x, y = decode(path[i])
		assert(math.abs(lastX - x) + math.abs(lastY - y) == 1)
		lastX, lastY = x, y
	end
	assert(lastX == query[3] and lastY == query[4])
	print(cost, visits, table.concat(path, ","))
end
