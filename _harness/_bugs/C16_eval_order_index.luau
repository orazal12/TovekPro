local log = {}
local function k(v) log[#log+1] = "k"..v return v end
local function v(x) log[#log+1] = "v"..x return x * 10 end
local t = {}
t[k(1)] = v(1)
t[k(2)] = v(2)
print(table.concat(log, ","), t[1], t[2])
local a = {1, 2, 3}
local function idx() log[#log+1] = "idx" return 2 end
a[idx()] = v(9)
print(table.concat(log, ","))
