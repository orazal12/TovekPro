local calls = {}
local function f() calls[#calls+1] = "f" return 5 end
local x = 1
x += f()
x *= f()
print(x, table.concat(calls, ","))
local t = {n = 2}
t.n += f()
t.m = t.n
print(t.n, t.m)
local a, b = 1, 2
a, b = b, a + f()
print(a, b)
