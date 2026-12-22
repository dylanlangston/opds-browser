local LOG = dofile('src/log.lua')

local Lazy = {}

local cache = {}

local function load(name, source_path)
  local hit = cache[name]
  if hit ~= nil then
    return hit or nil
  end
  local ok, mod
  if type(require) == 'function' then
    ok, mod = pcall(require, name)
  end
  if (not ok or type(mod) ~= 'table') and type(dofile) == 'function' then
    ok, mod = pcall(dofile, source_path)
  end
  if not ok or type(mod) ~= 'table' then
    LOG.warn('image', 'module unavailable ' .. name)
    cache[name] = false
    return nil
  end
  LOG.debug('image', 'loaded ' .. name)
  cache[name] = mod
  return mod
end

function Lazy.jpeg()
  return load('lazy_img_jpeg', 'src/image/jpeg.lua')
end

function Lazy.gif()
  return load('lazy_img_gif', 'src/image/gif.lua')
end

function Lazy.bmp()
  return load('lazy_img_bmp', 'src/image/bmp.lua')
end

function Lazy.webp()
  return load('lazy_img_webp', 'src/image/vp8/decoder.lua')
end

function Lazy.png()
  return load('lazy_img_png', 'src/image/png.lua')
end

function Lazy.svg()
  return load('lazy_img_svg', 'src/image/svg.lua')
end

function Lazy.clear()
  cache = {}
end

return Lazy
