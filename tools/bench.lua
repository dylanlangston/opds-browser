local file = assert(arg[1], 'usage: lua bench.lua FILE [RUNS]')
local runs = tonumber(arg[2]) or 20

local fh = assert(io.open(file, 'rb'))
local size = #fh:read('a')
fh:close()

collectgarbage('collect')
local before = collectgarbage('count')
local t0 = os.clock()
for i = 1, runs do
  assert(loadfile(file))
end
local dt = os.clock() - t0
collectgarbage('collect')
local after = collectgarbage('count')

print(string.format('%-18s %7d B  %6.2f ms/load  %5.0f KB retained', file, size, dt * 1000 / runs, after - before))
