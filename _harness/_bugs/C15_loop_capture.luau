local fns = {}
for i = 1, 3 do fns[i] = function() return i end end
for i = 1, 3 do fns[i] = function() i += 100 return i end end
print(fns[1](), fns[2](), fns[3]())
local g = {}
for _, v in ipairs({10, 20, 30}) do g[#g+1] = function() return v end end
print(g[1](), g[2](), g[3]())
