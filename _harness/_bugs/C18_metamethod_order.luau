local log = {}
local mt = {
  __add = function(a, b) log[#log+1] = "add" return a.v + b.v end,
  __index = function(t, k) log[#log+1] = "idx:"..k return 42 end,
  __newindex = function(t, k, v) log[#log+1] = "new:"..k rawset(t, k, v) end,
  __call = function(t, x) log[#log+1] = "call" return x * 2 end,
}
local a = setmetatable({v = 1}, mt)
local b = setmetatable({v = 2}, mt)
print(a + b, a.missing)
a.newkey = 7
print(a.newkey, a(21), table.concat(log, ","))
