-- Stack limits, atomic transfers, crafting and rollback.
local Catalog = {
	wood = { weight = 2, limit = 12 },
	iron = { weight = 5, limit = 6 },
	rope = { weight = 1, limit = 8 },
	pickaxe = { weight = 9, limit = 1 },
	torch = { weight = 1, limit = 5 },
}

local Recipes = {
	pickaxe = { { "wood", 2 }, { "iron", 3 }, { "rope", 1 } },
	torch = { { "wood", 1 }, { "rope", 1 } },
}

local Inventory = {}
Inventory.__index = Inventory
Inventory.__className = "Inventory"

function Inventory.new(owner, slots, maxWeight)
	return setmetatable({
		owner = owner,
		slots = slots,
		maxWeight = maxWeight,
		weight = 0,
		items = {},
		revision = 0,
	}, Inventory)
end

function Inventory:count(item)
	local total = 0
	for _, stack in ipairs(self.items) do
		if stack.item == item then
			total += stack.count
		end
	end
	return total
end

function Inventory:snapshot()
	local copies = table.create(#self.items)
	for index, stack in ipairs(self.items) do
		copies[index] = table.clone(stack)
	end
	return copies, self.weight, self.revision
end

function Inventory:restore(items, weight, revision)
	self.items = items
	self.weight = weight
	self.revision = revision
end

function Inventory:add(item, quantity)
	local spec = Catalog[item]
	if not spec or quantity <= 0 or quantity % 1 ~= 0 then
		return false, "invalid"
	end
	local nextWeight = self.weight + spec.weight * quantity
	if nextWeight > self.maxWeight then
		return false, "heavy"
	end
	local space = (self.slots - #self.items) * spec.limit
	for _, stack in ipairs(self.items) do
		if stack.item == item then
			space += spec.limit - stack.count
		end
	end
	if space < quantity then
		return false, "full"
	end
	for _, stack in ipairs(self.items) do
		if stack.item ~= item then
			continue
		end
		local amount = math.min(quantity, spec.limit - stack.count)
		stack.count += amount
		quantity -= amount
		if quantity == 0 then
			break
		end
	end
	while quantity > 0 do
		local amount = math.min(quantity, spec.limit)
		table.insert(self.items, { item = item, count = amount })
		quantity -= amount
	end
	self.weight = nextWeight
	self.revision += 1
	return true
end

function Inventory:remove(item, quantity)
	if quantity <= 0 or quantity % 1 ~= 0 or self:count(item) < quantity then
		return false, "missing"
	end
	self.weight -= Catalog[item].weight * quantity
	for index = #self.items, 1, -1 do
		local stack = self.items[index]
		if stack.item == item then
			local taken = math.min(quantity, stack.count)
			stack.count -= taken
			quantity -= taken
			if stack.count == 0 then
				table.remove(self.items, index)
			end
			if quantity == 0 then
				break
			end
		end
	end
	self.revision += 1
	return true
end

function Inventory:transfer(target, item, quantity)
	if self == target then
		return false, "same bag"
	end
	local items, weight, revision = self:snapshot()
	local removed, reason = self:remove(item, quantity)
	if not removed then
		return false, reason
	end
	local accepted, errorMessage = target:add(item, quantity)
	if not accepted then
		self:restore(items, weight, revision)
	end
	return accepted, errorMessage
end

function Inventory:craft(item)
	local recipe = Recipes[item]
	if not recipe then
		return false, "unknown recipe"
	end
	local items, weight, revision = self:snapshot()
	for _, ingredient in ipairs(recipe) do
		if not self:remove(ingredient[1], ingredient[2]) then
			self:restore(items, weight, revision)
			return false, ingredient[1]
		end
	end
	local success, reason = self:add(item, 1)
	if not success then
		self:restore(items, weight, revision)
	end
	return success, reason
end

function Inventory:describe()
	local summary = {}
	for _, stack in ipairs(self.items) do
		table.insert(summary, string.format("%s=%d", stack.item, stack.count))
	end
	table.sort(summary)
	return string.format("%s #%d %dkg %s", self.owner, self.revision, self.weight, table.concat(summary, ","))
end

local chest = Inventory.new("Workshop", 8, 120)
local backpack = Inventory.new("Miner", 2, 15)
assert(chest:add("wood", 18))
assert(chest:add("iron", 5))
assert(chest:add("rope", 4))
assert(chest:craft("pickaxe"))
assert(chest:transfer(backpack, "pickaxe", 1))
local before = chest:describe()
assert(not chest:transfer(backpack, "iron", 2))
assert(not chest:craft("pickaxe"))
assert(before == chest:describe())
for _ = 1, 3 do
	assert(chest:craft("torch"))
end
assert(chest:transfer(backpack, "torch", 3))
print(chest:describe())
print(backpack:describe())
