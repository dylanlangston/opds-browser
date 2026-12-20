-- Fetch a book original cover over a web session, stream-decode it and write
-- the downscaled grayscale PNG to the cover cache in chunks.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Session = dofile('src/viewmodels/session.lua')
local Covercache = dofile('src/viewmodels/covercache.lua')
local Image = dofile('src/image.lua')
local JPEG = dofile('src/image/jpeg.lua')
local PNG = dofile('src/image/png.lua')
local Codec = dofile('src/image/codec.lua')
local Stream = dofile('src/stream.lua')
local Async = dofile('src/async.lua')
local LOG = dofile('src/log.lua')

local Webcover = {}
Webcover.MAX_BYTES = 1048576
Webcover.SM_PIXELS = 50000

local counter = 0

local read_string = function(reader)
  local parts = {}
  while true do
    local chunk = reader:read(Stream.CHUNK)
    if not chunk then
      break
    end
    parts[#parts + 1] = chunk
  end
  return table.concat(parts)
end

Webcover.fetch = function(cover_url)
  local base = Session.origin(cover_url)
  local id = tostring(cover_url):match('/cover/(%d+)')
  if not base or not id or base ~= Session.origin(H.source().url) then
    return nil
  end
  local key = Covercache.key(base, id)
  local cached = Covercache.load(key)
  if cached then
    LOG.debug('webcover', 'cache hit #' .. id)
    return cached
  end
  counter = counter + 1
  local n = tostring(counter % 1000)
  local tmp, sm_tmp = 'o' .. n .. '.tmp', 's' .. n .. '.tmp'
  local cache_name = Covercache.name(key)
  local settled = false
  local cleanup = function(remove_cache)
    pcall(function()
      S.ctx.files:remove(tmp)
      S.ctx.files:remove(sm_tmp)
      if remove_cache then
        S.ctx.files:remove(cache_name)
      end
    end)
  end
  Async.on_cancel(function()
    if not settled then
      cleanup(true)
    end
  end)
  local source = H.source()
  local cookie = Session.login(source, base)
  if not cookie then
    LOG.debug('webcover', 'login failed #' .. id)
    cleanup(true)
    settled = true
    return nil
  end
  local _, sm_err = Session.request(base .. '/cover/' .. id .. '/sm', {
    ['Cookie'] = cookie,
  }, { to = 'files', name = sm_tmp, max_bytes = 524288, keep = true })
  if not sm_err and Stream.bytes(S.ctx, sm_tmp):size() > 0 then
    local ok, png = pcall(Codec.png_bytes, Stream.bytes(S.ctx, sm_tmp), { max_pixels = Webcover.SM_PIXELS })
    if ok and png then
      cleanup(false)
      settled = true
      LOG.info('webcover', 'small webp #' .. id .. ' ' .. #png .. ' bytes')
      Covercache.save(key, png)
      pcall(LOG.flush)
      return png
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
  }, { to = 'files', name = tmp, max_bytes = Webcover.MAX_BYTES, keep = true })
  if err then
    LOG.warn('webcover', 'download failed #' .. id .. ' ' .. tostring(err))
    cleanup(true)
    settled = true
    return nil
  end
  local src = Stream.bytes(S.ctx, tmp)
  local fmt = Image.format(src:sub(1, 512))
  LOG.debug('webcover', 'og #' .. id .. ' ' .. tostring(fmt) .. ' ' .. src:size() .. ' bytes')
  if fmt == 'jpeg' then
    local job, jerr = JPEG.open(src)
    if not job then
      LOG.warn('webcover', 'decode failed #' .. id .. ' ' .. tostring(jerr))
      cleanup(true)
      settled = true
      return nil
    end
    local writer = Stream.writer(S.ctx, cache_name, { chunk = 8192 })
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
      cleanup(true)
      settled = true
      return nil
    end
    cleanup(false)
    settled = true
    Covercache.touch(key, writer.written or 0)
    Covercache.prune()
    local png = read_string(Stream.reader(S.ctx, cache_name))
    LOG.info('webcover', 'cover #' .. id .. ' ' .. #png .. ' bytes')
    pcall(LOG.flush)
    return png
  end
  if fmt == 'png' or fmt == 'bmp' then
    local reader = Stream.reader(S.ctx, tmp)
    local writer = Stream.writer(S.ctx, cache_name, { chunk = 8192 })
    local copied = Stream.copy(reader, writer)
    if not copied then
      cleanup(true)
      settled = true
      return nil
    end
    cleanup(false)
    settled = true
    Covercache.touch(key, copied)
    Covercache.prune()
    return read_string(Stream.reader(S.ctx, cache_name))
  end
  LOG.debug('webcover', 'unsupported original cover #' .. id .. ' ' .. tostring(fmt))
  cleanup(true)
  settled = true
  return nil
end

return Webcover
