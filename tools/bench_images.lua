local JPEG = dofile('src/image/jpeg.lua')
local path = 'src/image/png.lua'
local probe = assert(io.open(path, 'rb'), 'run make bundle first')
probe:close()
local PNG = dofile(path)

local path = arg[1] or 'fixtures/bench_cover.jpg'
local runs = tonumber(arg[2]) or 10
local fh = assert(io.open(path, 'rb'))
local data = fh:read('a')
fh:close()

local t0 = os.clock()
local img
for _ = 1, runs do
  img = assert(JPEG.decode(data))
end
local jpeg_ms = (os.clock() - t0) * 1000 / runs

t0 = os.clock()
for _ = 1, runs do
  PNG.gray(img.width, img.height, img.pixels)
end
local png_ms = (os.clock() - t0) * 1000 / runs

local gif_path = arg[3]
if gif_path then
  local GIF = dofile('src/image/gif.lua')
  local gf = assert(io.open(gif_path, 'rb'))
  local gif_data = gf:read('a')
  gf:close()
  t0 = os.clock()
  local gif
  for _ = 1, runs do
    gif = assert(GIF.decode(gif_data, { max_frames = 16 }))
  end
  print(string.format('gif decode %.2f ms (%d frames)', (os.clock() - t0) * 1000 / runs, #gif.frames))
end

collectgarbage('collect')
local heap = collectgarbage('count')
print(string.format('%s  %dx%d  jpeg %.2f ms  png %.2f ms  heap %.0f KB', path, img.width, img.height, jpeg_ms, png_ms, heap))
