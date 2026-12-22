-- Cover queue: one request at a time, LRU memory cache, disk cache, cancellation.
-- Covers download to a temp file and decode through the streaming codec pipeline.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Session = dofile('src/viewmodels/session.lua')
local Image = dofile('src/image.lua')
local DataURL = dofile('src/image/dataurl.lua')
local Codec = dofile('src/image/codec.lua')
local Webcover = dofile('src/viewmodels/webcover.lua')
local Stream = dofile('src/stream.lua')
local Async = dofile('src/async.lua')
local LOG = dofile('src/log.lua')
local ANIM = dofile('src/viewmodels/anim.lua')

local Covers = {}

local MAX_CACHED = 7
local MAX_COVER_BYTES = 1048576
local MAX_NATIVE_BYTES = 280000
local DECODE = { max_w = 270, max_h = 390 }
local LUA_PIXELS = 20000
local temp_counter = 0

local release = function(url)
  local img = S.covers[url]
  if img and img.release then
    pcall(function()
      img:release()
    end)
  end
  S.covers[url] = nil
  S.queued[url] = nil
end

local keep = function(url)
  S.cover_order = S.cover_order or {}
  for i, u in ipairs(S.cover_order) do
    if u == url then
      table.remove(S.cover_order, i)
      break
    end
  end
  S.cover_order[#S.cover_order + 1] = url
  while #S.cover_order > MAX_CACHED do
    release(table.remove(S.cover_order, 1))
  end
end

local decode = function(body, opts)
  if not body or not S.ctx.image then
    return nil
  end
  local ok, img = pcall(function()
    return S.ctx.image:decode(body, opts or DECODE)
  end)
  return ok and img or nil
end

local read_file = function(name, size)
  local reader = Stream.reader(S.ctx, name)
  local first = reader:read(size)
  if not first or #first >= size or #first > Stream.CHUNK then
    return first or ''
  end
  local parts, at = { first }, #first
  while at < size do
    Async.checkpoint()
    local chunk = reader:read(Stream.CHUNK)
    if not chunk then
      break
    end
    parts[#parts + 1] = chunk
    at = at + #chunk
  end
  return table.concat(parts)
end

local next_cover
local current

Covers.cancel = function()
  S.cover_gen = (S.cover_gen or 0) + 1
  if S.cover_job then
    pcall(S.cover_job)
  end
  if current then
    S.queued[current] = nil
  end
  for _, item in ipairs(S.cover_queue) do
    S.queued[item.url] = nil
  end
  S.cover_job, current = nil, nil
  S.cover_queue = {}
  S.cover_loading = false
end

local finish = function(item, img)
  S.cover_job = nil
  if img then
    LOG.debug('cover', 'ready ' .. item.url)
    S.covers[item.url] = img
    keep(item.url)
  else
    S.queued[item.url] = nil
    if item.fallback and not S.covers[item.fallback] and not S.queued[item.fallback] then
      S.queued[item.fallback] = true
      table.insert(S.cover_queue, 1, { url = item.fallback })
    end
  end
  S.cover_loading = false
  H.invalidate()
  next_cover()
end

next_cover = function()
  if S.cover_loading then
    return
  end
  while true do
    local item = table.remove(S.cover_queue, 1)
    if not item then
      H.collect()
      return
    end
    if not S.covers[item.url] then
      if DataURL.is(item.url) then
        local bytes = DataURL.decode(S.ctx, item.url)
        local img = bytes and decode(bytes) or nil
        finish(item, img)
        return
      end
      local cached = Webcover.cached(item.url)
      local img = cached and decode(cached)
      if img then
        LOG.debug('cover', 'cache hit ' .. item.url)
        S.covers[item.url] = img
        keep(item.url)
        S.queued[item.url] = nil
        H.invalidate()
      else
        S.cover_loading = true
        current = item.url
        if not S.anim then
          ANIM.begin('cover')
        end
        local gen = S.cover_gen or 0
        temp_counter = temp_counter + 1
        local tmp = 'k' .. tostring(temp_counter % 1000) .. '.tmp'
        local task
        task = Async.spawn(function()
          if Webcover.prefer_small(item.url) then
            local bytes = Webcover.fetch(item.url)
            if Async.cancelled() then
              return
            end
            local small = bytes and decode(bytes)
            if gen == (S.cover_gen or 0) then
              finish(item, small)
            end
            return
          end
          local _, err = Session.request(item.url, {
            ['Accept'] = Image.ACCEPT,
          }, {
            to = 'files',
            name = tmp,
            max_bytes = MAX_COVER_BYTES,
            keep = true,
          })
          if Async.cancelled() then
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            return
          end
          if err then
            LOG.debug('cover', 'fetch failed ' .. item.url .. ' ' .. tostring(err))
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            H.invalidate()
            finish(item, nil)
            return
          end
          local src = Stream.bytes(S.ctx, tmp)
          local size = src:size()
          local fmt = Image.format(src:sub(1, 512))
          local decoded
          if (fmt == 'jpeg' or fmt == 'png' or fmt == 'bmp') and S.ctx.image and size <= MAX_NATIVE_BYTES then
            decoded = decode(read_file(tmp, size))
            if Async.cancelled() then
              return
            end
          end
          if decoded then
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            finish(item, decoded)
            return
          end
          if fmt == 'svg' and size <= Codec.SVG_MAX_BYTES then
            local bytes = read_file(tmp, size)
            if Async.cancelled() then
              return
            end
            local ok, bmp = pcall(Codec.svg_bmp, bytes, { max_w = DECODE.max_w, max_h = DECODE.max_h })
            if ok and bmp then
              decoded = decode(bmp)
              if decoded then
                LOG.debug('cover', 'decoded svg in lua ' .. item.url)
              end
            end
          end
          if decoded then
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            finish(item, decoded)
            return
          end
          if fmt == 'jpeg' or fmt == 'gif' or fmt == 'bmp' or fmt == 'webp' then
            local ok, png, extra = pcall(Codec.png_bytes, src, { max_pixels = LUA_PIXELS })
            if not ok then
              LOG.debug('cover', 'codec failed ' .. item.url .. ' ' .. tostring(png))
            elseif png then
              decoded = decode(png)
              if decoded then
                LOG.debug('cover', 'decoded ' .. tostring(fmt) .. ' in lua ' .. item.url)
              end
            elseif fmt ~= 'webp' then
              LOG.debug('cover', 'codec refused ' .. item.url .. ' ' .. tostring(extra))
            end
          end
          if decoded then
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            finish(item, decoded)
            return
          end
          if fmt == 'webp' then
            LOG.debug('cover', 'webp too big or unsupported, asking for the original ' .. item.url)
            Webcover.mark_small(item.url)
            local bytes = Webcover.fetch(item.url)
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            if Async.cancelled() then
              return
            end
            finish(item, bytes and decode(bytes) or nil)
            return
          end
          LOG.debug('cover', 'no image ' .. item.url)
          pcall(function()
            S.ctx.files:remove(tmp)
          end)
          finish(item, nil)
        end, {
          on_done = H.collect,
          on_error = function(e)
            LOG.debug('cover', 'task error ' .. item.url .. ' ' .. tostring(e))
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
            if gen == (S.cover_gen or 0) then
              S.cover_loading = false
              finish(item, nil)
            end
          end,
          on_cancel = function()
            pcall(function()
              S.ctx.files:remove(tmp)
            end)
          end,
        })
        S.cover_job = function()
          Async.cancel(task)
        end
        return
      end
    else
      S.queued[item.url] = nil
    end
  end
end

Covers.retain = function(url, limit)
  limit = limit or 5
  local list = S.cover_order or {}
  local kept_set, count = {}, 0
  for i = #list, 1, -1 do
    local u = list[i]
    if count < limit and S.covers[u] and not kept_set[u] then
      kept_set[u] = true
      count = count + 1
    end
  end
  if url and S.covers[url] then
    kept_set[url] = true
  end
  for _, u in ipairs(list) do
    if not kept_set[u] then
      release(u)
    end
  end
  local order = {}
  for _, u in ipairs(list) do
    if kept_set[u] and S.covers[u] then
      order[#order + 1] = u
    end
  end
  S.cover_order = order
end

Covers.clear = function()
  Covers.cancel()
  local urls = {}
  for url in pairs(S.covers) do
    urls[#urls + 1] = url
  end
  for _, url in ipairs(urls) do
    release(url)
  end
  S.cover_order, S.cover_queue, S.queued = {}, {}, {}
  S.cover_loading = false
end

Covers.queue = function(entries)
  Covers.cancel()
  for _, e in ipairs(entries or {}) do
    if e.cover and e.cover ~= '' and not S.covers[e.cover] and not S.queued[e.cover] then
      S.queued[e.cover] = true
      S.cover_queue[#S.cover_queue + 1] = {
        url = e.cover,
        fallback = e.cover_thumb ~= e.cover and e.cover_thumb or nil,
      }
    end
  end
  next_cover()
end

return Covers
