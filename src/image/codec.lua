-- Format-sniffing dispatcher over the lazy streaming decoders and PNG encoder.
local Source = dofile('src/image/source.lua')
local Image = dofile('src/image.lua')
local Lazy = dofile('src/image/lazy.lua')

local Codec = {}
Codec.SVG_MAX_BYTES = 262144

Codec.open = function(value, opts)
  opts = opts or {}
  local src = Source.of(value)
  if not Source.is(src) then
    return nil, 'not_source'
  end
  local fmt = Image.format(src:sub(1, 512))
  if fmt == 'jpeg' then
    local JPEG = Lazy.jpeg()
    if not JPEG then
      return nil, 'unsupported'
    end
    local job, err = JPEG.open(src, opts)
    if job then
      job.format = 'jpeg'
    end
    return job, err
  elseif fmt == 'gif' then
    local GIF = Lazy.gif()
    if not GIF then
      return nil, 'unsupported'
    end
    return GIF.open(src, opts)
  elseif fmt == 'bmp' then
    local BMP = Lazy.bmp()
    if not BMP then
      return nil, 'unsupported'
    end
    return BMP.open(src, opts)
  elseif fmt == 'webp' then
    local VP8 = Lazy.webp()
    if not VP8 then
      return nil, 'unsupported'
    end
    local job, err = VP8.open(src, opts)
    if job then
      job.format = 'webp'
    end
    return job, err
  elseif fmt == 'png' then
    return nil, 'native'
  elseif fmt == 'svg' then
    return nil, 'svg'
  end
  return nil, 'unsupported'
end

Codec.svg_bmp = function(value, opts)
  if type(value) ~= 'string' or value == '' or #value > Codec.SVG_MAX_BYTES then
    return nil, 'too_large'
  end
  local Svg = Lazy.svg()
  if not Svg then
    return nil, 'unsupported'
  end
  local ok, bmp, w, h = pcall(Svg.decode_bmp, value, opts or {})
  if not ok or not bmp then
    return nil, 'decode_failed'
  end
  return bmp, w, h
end

Codec.to_png = function(value, sink, opts)
  opts = opts or {}
  local job, err = Codec.open(value, opts)
  if not job then
    return nil, err
  end
  local PNG = Lazy.png()
  if not PNG then
    return nil, 'unsupported'
  end
  local enc = PNG.encoder(sink, job.width, job.height)
  local ok, run_err = job:run(function(row, y)
    local rok, e = enc:row(row)
    if not rok then
      return false, e
    end
    if opts.on_row then
      pcall(opts.on_row, row, y)
    end
    return true
  end)
  if not ok then
    return nil, run_err
  end
  ok, run_err = enc:finish()
  if not ok then
    return nil, run_err
  end
  return job.width, job.height
end

Codec.png_bytes = function(value, opts)
  local parts = {}
  local sink = {
    write = function(_, data)
      parts[#parts + 1] = data
      return true
    end,
  }
  local w, h, err = Codec.to_png(value, sink, opts)
  if not w then
    return nil, h
  end
  return table.concat(parts), w, h
end

return Codec
