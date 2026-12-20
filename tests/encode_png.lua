local path = 'src/image/png.lua'
local probe = assert(io.open(path, 'rb'), 'run make bundle first')
probe:close()
local PNG = dofile(path)

local w, h = tonumber(arg[1]), tonumber(arg[2])
local fh = assert(io.open(arg[3], 'rb'))
local pixels = fh:read('a')
fh:close()
local out = assert(io.open(arg[4], 'wb'))
out:write(PNG.gray(w, h, pixels))
out:close()
