local function three() return 1, 2, 3 end
local function sum(a, b, c) return (a or 0) + (b or 0) + (c or 0) end
print(sum(three(), 10))
print(sum(10, three()))
local t = {three(), 9}
print(#t, t[1], t[2], t[3])
local u = {9, three()}
print(#u, u[1], u[2], u[3], u[4])
print(select("#", three()))
local a, b = three(), 5
print(a, b)
