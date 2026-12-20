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
Webcover.MAX_RAW_BYTES = 262144
Webcover.SM_PIXELS = 50000

local counter = 0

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
  }, { to = 'files', name = sm_tmp, max_bytes = 524288, keep = true })
  if not sm_err and Stream.bytes(S.ctx, sm_tmp):size() > 0 then
    local ok, png = pcall(Codec.png_bytes, Stream.bytes(S.ctx, sm_tmp), { max_pixels = Webcover.SM_PIXELS })
    if ok and png then
      cleanup()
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
    cleanup()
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
