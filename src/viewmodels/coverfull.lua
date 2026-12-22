-- Higher-resolution fullscreen cover loader with a disk cache.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Session = dofile('src/viewmodels/session.lua')
local Image = dofile('src/image.lua')
local DataURL = dofile('src/image/dataurl.lua')
local Codec = dofile('src/image/codec.lua')
local BMPWrite = dofile('src/image/bmp_write.lua')
local Covercache = dofile('src/viewmodels/covercache.lua')
local Webcover = dofile('src/viewmodels/webcover.lua')
local Stream = dofile('src/stream.lua')
local Async = dofile('src/async.lua')
local LOG = dofile('src/log.lua')

local Coverfull = {}
Coverfull.MAX_BYTES = 1048576
Coverfull.MAX_NATIVE_BYTES = 280000
Coverfull.MAX_PIXELS = 262144
Coverfull.MAX_CACHE_BYTES = 245760

local counter = 0
local job = nil
local gen = 0

local function remove(name)
  if name then
    pcall(function()
      S.ctx.files:remove(name)
    end)
  end
end

local function read_file(name, size)
  local reader = Stream.reader(S.ctx, name)
  local first = reader:read(size)
  if not first or #first >= size then
    return first or ''
  end
  local parts, at = { first }, #first
  while at < size do
    Async.checkpoint()
    local chunk = reader:read(Stream.CHUNK)
    if not chunk or chunk == '' then
      break
    end
    parts[#parts + 1] = chunk
    at = at + #chunk
  end
  return table.concat(parts)
end

local function decode_bytes(bytes)
  if not bytes or not S.ctx.image then
    return nil
  end
  local ok, img = pcall(function()
    return S.ctx.image:decode(bytes, { max_w = S.w, max_h = S.h })
  end)
  return ok and img or nil
end

local function decode_lua(src, fmt)
  local open = Codec.open(src, { max_pixels = Coverfull.MAX_PIXELS })
  if not open then
    return nil
  end
  local rows = {}
  local ok = open:run(function(row, y)
    rows[y + 1] = row
    return true
  end)
  if not ok then
    return nil
  end
  LOG.debug('coverfull', 'decoded ' .. tostring(fmt) .. ' ' .. open.width .. 'x' .. open.height)
  return BMPWrite.gray(open.width, open.height, rows)
end

local function cancel_job()
  gen = gen + 1
  if job then
    Async.cancel(job)
    job = nil
  end
end

Coverfull.release = function()
  cancel_job()
  if S.cover_hires and S.cover_hires.release then
    pcall(function()
      S.cover_hires:release()
    end)
  end
  S.cover_hires = nil
  S.cover_hires_url = nil
  S.cover_hires_loading = false
  S.cover_hires_failed = nil
end

Coverfull.load = function(url)
  if not url or url == '' then
    return
  end
  if S.cover_hires_url == url and (S.cover_hires or S.cover_hires_loading or S.cover_hires_failed == url) then
    return
  end
  Coverfull.release()
  S.cover_hires_url = url
  S.cover_hires_loading = true
  local mygen = gen
  local key = Webcover.key(url)
  local cache_key = key and (key .. 'f') or nil
  counter = counter + 1
  local name = 'h' .. tostring(counter % 1000) .. '.tmp'
  local task
  task = Async.spawn(function()
    if DataURL.is(url) then
      local bytes = DataURL.decode(S.ctx, url)
      local img = bytes and decode_bytes(bytes) or nil
      if Async.cancelled() or mygen ~= gen or S.cover_hires_url ~= url then
        if img then
          pcall(function()
            img:release()
          end)
        end
        return
      end
      job = nil
      if img then
        S.cover_hires, S.cover_hires_loading = img, false
        S.cover_hires_failed = nil
        LOG.debug('coverfull', 'ready ' .. url)
      else
        S.cover_hires_loading = false
        S.cover_hires_failed = url
        LOG.debug('coverfull', 'failed ' .. url)
      end
      H.invalidate()
      return
    end
    local cached = cache_key and Covercache.load(cache_key) or nil
    local img = cached and decode_bytes(cached) or nil
    if img then
      if mygen == gen and S.cover_hires_url == url then
        S.cover_hires, S.cover_hires_loading = img, false
        job = nil
        H.invalidate()
      else
        pcall(function()
          img:release()
        end)
      end
      return
    end
    local _, err = Session.request(url, {
      ['Accept'] = Image.ACCEPT,
    }, {
      to = 'files',
      name = name,
      max_bytes = Coverfull.MAX_BYTES,
      keep = true,
    })
    if Async.cancelled() or mygen ~= gen or S.cover_hires_url ~= url then
      remove(name)
      return
    end
    if not err then
      local src = Stream.bytes(S.ctx, name)
      local size = src:size()
      local fmt = Image.format(src:sub(1, 512))
      if (fmt == 'jpeg' or fmt == 'png' or fmt == 'bmp') and size <= Coverfull.MAX_NATIVE_BYTES then
        img = decode_bytes(read_file(name, size))
      elseif fmt == 'webp' or fmt == 'gif' then
        local bytes = decode_lua(src, fmt)
        if bytes and cache_key and #bytes <= Coverfull.MAX_CACHE_BYTES then
          Covercache.save(cache_key, bytes)
        end
        img = decode_bytes(bytes)
      elseif fmt == 'svg' then
        if size <= Codec.SVG_MAX_BYTES then
          local ok, bmp, sw, sh =
            pcall(Codec.svg_bmp, read_file(name, size), { max_w = S.w or 480, max_h = S.h or 800 })
          if ok and bmp then
            if cache_key and #bmp <= Coverfull.MAX_CACHE_BYTES then
              Covercache.save(cache_key, bmp)
            end
            img = decode_bytes(bmp)
            if img then
              LOG.debug('coverfull', 'decoded svg ' .. tostring(sw) .. 'x' .. tostring(sh))
            end
          end
        end
      end
      if Async.cancelled() or mygen ~= gen or S.cover_hires_url ~= url then
        if img then
          pcall(function()
            img:release()
          end)
        end
        remove(name)
        return
      end
    end
    remove(name)
    job = nil
    if img then
      S.cover_hires, S.cover_hires_loading = img, false
      S.cover_hires_failed = nil
      LOG.debug('coverfull', 'ready ' .. url)
    else
      S.cover_hires_loading = false
      S.cover_hires_failed = url
      LOG.debug('coverfull', 'failed ' .. url .. ' ' .. tostring(err))
    end
    H.invalidate()
  end, {
    on_error = function(e)
      LOG.debug('coverfull', 'error ' .. tostring(e))
      remove(name)
      if mygen == gen then
        job = nil
        if S.cover_hires_url == url then
          S.cover_hires_loading = false
          S.cover_hires_failed = url
          H.invalidate()
        end
      end
    end,
    on_cancel = function()
      remove(name)
    end,
  })
  job = task.done and nil or task
end

return Coverfull
