-- Fetch a book original cover over a web session, stream-decode it and write
-- the downscaled grayscale PNG to the cover cache in chunks.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Session = dofile('src/viewmodels/session.lua')
local Covercache = dofile('src/viewmodels/covercache.lua')
local Image = dofile('src/image.lua')
local Codec = dofile('src/image/codec.lua')
local Lazy = dofile('src/image/lazy.lua')
local Stream = dofile('src/stream.lua')
local Async = dofile('src/async.lua')
local BMPWrite = dofile('src/image/bmp_write.lua')
local LOG = dofile('src/log.lua')

local Webcover = {}
Webcover.MAX_BYTES = 1048576
Webcover.MAX_RAW_BYTES = 262144
Webcover.SM_PIXELS = 50000

local counter = 0
local small_origins = {}

local split = function(cover_url)
  local base = Session.origin(cover_url)
  local id = tostring(cover_url):match('/cover/(%d+)')
  if not base or not id or base ~= Session.origin(H.source().url) then
    return nil
  end
  return base, id, Covercache.key(base, id)
end

Webcover.key = function(cover_url)
  local _, _, key = split(cover_url)
  return key
end

Webcover.cached = function(cover_url)
  local key = Webcover.key(cover_url)
  if not key then
    return nil
  end
  return Covercache.load(key)
end

Webcover.mark_small = function(cover_url)
  local base = split(cover_url)
  if base then
    small_origins[base] = true
  end
end

Webcover.prefer_small = function(cover_url)
  local base = split(cover_url)
  return base ~= nil and small_origins[base] == true
end

local read_string = function(name, size)
  local reader = Stream.reader(S.ctx, name)
  local parts, at = {}, 0
  while at < size do
    Async.checkpoint()
    local chunk = reader:read(math.min(Stream.CHUNK, size - at))
    if not chunk or chunk == '' then
      break
    end
    parts[#parts + 1] = chunk
    at = at + #chunk
  end
  return table.concat(parts)
end

local decode_bmp = function(data, max_pixels)
  local job = Codec.open(data, { max_pixels = max_pixels })
  if not job then
    return nil
  end
  local rows = {}
  local ok = job:run(function(row, y)
    rows[y + 1] = row
    return true
  end)
  if not ok then
    return nil
  end
  return BMPWrite.gray(job.width, job.height, rows)
end

Webcover.fetch = function(cover_url)
  local base, id, key = split(cover_url)
  if not base then
    return nil
  end
  local cached = Covercache.load(key)
  if cached then
    LOG.debug('webcover', 'cache hit #' .. id)
    return cached
  end
  counter = counter + 1
  local n = tostring(counter % 1000)
  local tmp, sm_tmp = 'o' .. n .. '.tmp', 's' .. n .. '.tmp'
  local settled = false
  local pack_writer = nil
  local cleanup = function()
    pcall(function()
      S.ctx.files:remove(tmp)
      S.ctx.files:remove(sm_tmp)
    end)
  end
  Async.on_cancel(function()
    if pack_writer then
      pcall(function()
        pack_writer:abort()
      end)
      pack_writer = nil
    end
    if not settled then
      cleanup()
    end
  end)
  local source = H.source()
  local cookie = Session.login(source, base)
  if not cookie then
    LOG.debug('webcover', 'login failed #' .. id)
    cleanup()
    settled = true
    return nil
  end
  local _, sm_err = Session.request(base .. '/cover/' .. id .. '/sm', {
    ['Cookie'] = cookie,
    ['Accept'] = Image.ACCEPT,
  }, { to = 'files', name = sm_tmp, max_bytes = 524288, keep = true })
  if not sm_err and Stream.bytes(S.ctx, sm_tmp):size() > 0 then
    local ok, bmp = pcall(decode_bmp, Stream.bytes(S.ctx, sm_tmp), Webcover.SM_PIXELS)
    if ok and bmp and not Async.cancelled() then
      cleanup()
      settled = true
      LOG.info('webcover', 'small webp #' .. id .. ' ' .. #bmp .. ' bytes')
      Covercache.save(key, bmp)
      pcall(LOG.flush)
      return bmp
    end
  end
  pcall(function()
    S.ctx.files:remove(sm_tmp)
  end)
  if Async.cancelled() then
    return nil
  end
  local _, err = Session.request(base .. '/cover/' .. id .. '/og', {
    ['Cookie'] = cookie,
    ['Accept'] = Image.ACCEPT,
  }, { to = 'files', name = tmp, max_bytes = Webcover.MAX_BYTES, keep = true })
  if err then
    LOG.warn('webcover', 'download failed #' .. id .. ' ' .. tostring(err))
    cleanup()
    settled = true
    return nil
  end
  local src = Stream.bytes(S.ctx, tmp)
  local fmt = Image.format(src:sub(1, 512))
  LOG.debug('webcover', 'og #' .. id .. ' ' .. tostring(fmt) .. ' ' .. src:size() .. ' bytes')
  if fmt == 'svg' then
    if src:size() > Codec.SVG_MAX_BYTES then
      LOG.warn('webcover', 'svg too large #' .. id .. ' ' .. src:size() .. ' bytes')
      cleanup()
      settled = true
      return nil
    end
    local ok, bmp = pcall(Codec.svg_bmp, read_string(tmp, src:size()), { max_w = 270, max_h = 390 })
    if not ok or not bmp then
      LOG.warn('webcover', 'svg decode failed #' .. id)
      cleanup()
      settled = true
      return nil
    end
    cleanup()
    settled = true
    if #bmp <= Webcover.MAX_RAW_BYTES then
      Covercache.save(key, bmp)
      Covercache.touch(key, #bmp)
      Covercache.prune()
    end
    LOG.info('webcover', 'cover #' .. id .. ' ' .. #bmp .. ' bytes')
    pcall(LOG.flush)
    return bmp
  end
  if fmt == 'jpeg' then
    local JPEG = Lazy.jpeg()
    local PNG = Lazy.png()
    if not JPEG or not PNG then
      LOG.warn('webcover', 'decode unavailable #' .. id)
      cleanup()
      settled = true
      return nil
    end
    local job, jerr = JPEG.open(src)
    if not job then
      LOG.warn('webcover', 'decode failed #' .. id .. ' ' .. tostring(jerr))
      cleanup()
      settled = true
      return nil
    end
    local writer = Covercache.writer(key)
    pack_writer = writer
    local enc = PNG.encoder(writer, job.width, job.height)
    local ok, rerr = job:run(function(row)
      if Async.cancelled() then
        return false, 'cancelled'
      end
      local rok, eerr = enc:row(row)
      if not rok then
        return false, eerr
      end
      return true
    end)
    if ok then
      ok = enc:finish()
      if ok then
        ok = writer:close()
      end
    end
    if not ok then
      LOG.warn('webcover', 'encode failed #' .. id .. ' ' .. tostring(rerr))
      pcall(function()
        writer:abort()
      end)
      pack_writer = nil
      cleanup()
      settled = true
      return nil
    end
    pack_writer = nil
    cleanup()
    settled = true
    Covercache.touch(key, writer.written or 0)
    Covercache.prune()
    local png = Covercache.load(key)
    if not png then
      return nil
    end
    LOG.info('webcover', 'cover #' .. id .. ' ' .. #png .. ' bytes')
    pcall(LOG.flush)
    return png
  end
  if fmt == 'png' or fmt == 'bmp' then
    if src:size() > Webcover.MAX_RAW_BYTES then
      LOG.warn('webcover', 'raw cover too large #' .. id .. ' ' .. src:size() .. ' bytes')
      cleanup()
      settled = true
      return nil
    end
    local reader = Stream.reader(S.ctx, tmp)
    local writer = Covercache.writer(key)
    pack_writer = writer
    local copied, cerr = Stream.copy(reader, writer)
    pack_writer = nil
    if not copied then
      LOG.warn('webcover', 'raw cache failed #' .. id .. ' ' .. tostring(cerr))
      cleanup()
      settled = true
      return nil
    end
    cleanup()
    settled = true
    Covercache.touch(key, copied)
    Covercache.prune()
    return Covercache.load(key)
  end
  LOG.debug('webcover', 'unsupported original cover #' .. id .. ' ' .. tostring(fmt))
  cleanup()
  settled = true
  return nil
end

return Webcover
