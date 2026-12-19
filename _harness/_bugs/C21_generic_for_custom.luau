local function upto(n)
  local i = 0
  return function()
    i += 1
    if i > n then return nil end
    return i, i * i
  end
end
for i, sq in upto(4) do print(i, sq) end
local t = {a = 1}
for k, v in pairs(t) do print(k, v) end
