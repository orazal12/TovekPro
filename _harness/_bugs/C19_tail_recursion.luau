local function count(n, acc)
  if n == 0 then return acc end
  return count(n - 1, acc + n)
end
print(count(5000, 0))
local function even(n) if n == 0 then return true end return odd(n - 1) end
function odd(n) if n == 0 then return false end return even(n - 1) end
print(even(10000), odd(9999))
