local JPEG = dofile('src/image/jpeg.lua')

local fh = assert(io.open(arg[1], 'rb'))
local data = fh:read('a')
fh:close()
local img, err = JPEG.decode(data)
if not img then
  print('ERROR ' .. tostring(err))
  os.exit(0)
end
local out = assert(io.open(arg[2], 'wb'))
out:write(img.pixels)
out:close()
print(img.width .. ' ' .. img.height)
