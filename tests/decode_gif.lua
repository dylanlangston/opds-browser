local GIF = dofile('src/image/gif.lua')

local fh = assert(io.open(arg[1], 'rb'))
local data = fh:read('a')
fh:close()
local gif, err = GIF.decode(data, { max_frames = tonumber(arg[3]) or 16 })
if not gif then
  print('ERROR ' .. tostring(err))
  os.exit(0)
end
for i, frame in ipairs(gif.frames) do
  local out = assert(io.open(arg[2] .. i .. '.raw', 'wb'))
  out:write(frame.pixels)
  out:close()
end
print(gif.width .. ' ' .. gif.height .. ' ' .. #gif.frames)
