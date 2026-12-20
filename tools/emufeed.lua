-- Emulator-only test hook. Included only by tools/emu_bundle.py; never by
-- bundle.py, so nothing here ships in the production package.
--  * serves file:// feeds from the card and replays the Calibre-Web HTTP
--    flow (login page, login POST, feed, WebP cover, /og JPEG) from card
--    files, since no Wi-Fi is emulated;
--  * when drive.txt is on the card (url=... pages=N open=M draw=1), opens the
--    feed, pages it, opens entry M and appends progress to auto.log.
local HOST = dofile('src/viewmodels/host.lua')
local STATE = dofile('src/viewmodels/state.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local FRAME = dofile('src/views/bookframe.lua')
local LOG = dofile('src/log.lua')
local Stream = dofile('src/stream.lua')
local Async = dofile('src/async.lua')
local VP8 = dofile('src/image/vp8/decoder.lua')
local JPEG = dofile('src/image/jpeg.lua')

do
  local request = HOST.request
  local proxy, aliases, report

  local install_proxy = function()
    local real = STATE.ctx.files
    if proxy then
      return real, proxy
    end
    aliases = {}
    proxy = setmetatable({}, {
      __index = function(_, key)
        if key == 'read' then
          return function(_, name, at, len)
            return real:read(aliases[name] or name, at, len)
          end
        elseif key == 'size' then
          return function(_, name)
            return real:size(aliases[name] or name)
          end
        elseif key == 'exists' then
          return function(_, name)
            return real:exists(aliases[name] or name)
          end
        end
        local v = real[key]
        if type(v) == 'function' then
          return function(_, ...)
            return v(real, ...)
          end
        end
        return v
      end,
    })
    STATE.ctx.files = proxy
    return real, proxy
  end

  local read_all = function(real, name)
    local size = tonumber(real:size(name) or 0)
    if size <= 0 then
      return nil, 0
    end
    local parts, at = {}, 0
    while at < size do
      local chunk = real:read(name, at, math.min(32768, size - at))
      if not chunk or chunk == '' then
        break
      end
      parts[#parts + 1] = chunk
      at = at + #chunk
    end
    return table.concat(parts), size
  end

  local routes = {
    ['GET https://books.langstonhome.us/login'] = {
      file = 'log1.htm',
      headers = { ['Set-Cookie'] = 'session=emu; Path=/' },
    },
    ['POST https://books.langstonhome.us/login'] = {
      status = 302,
      headers = { ['Set-Cookie'] = 'remember_token=emu; Path=/' },
    },
    ['GET https://books.langstonhome.us/opds'] = { file = 'c1.xml' },
    ['GET https://books.langstonhome.us/opds/new'] = { file = 'r2.xml' },
    ['GET https://books.langstonhome.us/opds/books'] = { file = 'a1.xml' },
  }

  local route = function(method, url)
    local found = routes[(method or 'GET') .. ' ' .. url]
    if found then
      return found
    end
    if url:match('^https://books%.langstonhome%.us/opds/cover/%d+$') then
      return { file = 'k1.jpg' }
    end
    if url:match('^https://books%.langstonhome%.us/cover/%d+/sm$') then
      return { file = 'w2.webp' }
    end
    if url:match('^https://books%.langstonhome%.us/cover/%d+/og$') then
      return { file = 'og1.jpg' }
    end
    return nil
  end

  HOST.request = function(url, cb, headers, save, method, body, follow)
    local real = install_proxy()
    local name = tostring(url or ''):match('^file://(.+)$')
    local target = name and { file = name } or route(method, url)
    if not target then
      if report then
        report('http ' .. tostring(method or 'GET') .. ' ' .. tostring(url) .. ' passthrough')
      end
      return request(url, cb, headers, save, method, body, follow)
    end
    local size = target.file and tonumber(real:size(target.file) or 0) or 0
    if report and not name then
      report(
        'http '
          .. tostring(method or 'GET')
          .. ' '
          .. tostring(url)
          .. ' -> '
          .. tostring(target.file or target.status)
          .. ' '
          .. size
      )
    end
    if target.file and size <= 0 then
      if cb then
        cb(nil, 'not_found')
      end
      return
    end
    if save then
      aliases[save.name] = target.file
    end
    local body_out = nil
    if target.file and not (save and save.keep) then
      body_out = read_all(real, target.file)
    end
    if cb then
      cb(body_out, nil, target.headers or {}, size, target.status or 200)
    end
  end

  report = function(line)
    pcall(function()
      STATE.ctx.files:append('auto.log', line .. '\n')
    end)
  end

  local draw_test = false

  local bench = function()
    Async.spawn(function()
      local function run(label, file, opener)
        local pok, perr = pcall(function()
          local src = Stream.bytes(STATE.ctx, file)
          local t0 = STATE.ctx.clock:millis()
          local job, err = opener(src)
          if not job then
            report('bench ' .. label .. ' err=' .. tostring(err))
            return
          end
          local rows, bytes = 0, 0
          local ok, rerr = job:run(function(row)
            rows = rows + 1
            bytes = bytes + #row
          end)
          local t1 = STATE.ctx.clock:millis()
          report(
            ('bench %s ok=%s err=%s ms=%d rows=%d bytes=%d dims=%dx%d'):format(
              label,
              tostring(ok),
              tostring(rerr),
              t1 - t0,
              rows,
              bytes,
              job.width,
              job.height
            )
          )
        end)
        if not pok then
          report('bench ' .. label .. ' EXC ' .. tostring(perr))
        end
      end
      run('webp_64', 'w0.webp', function(s)
        return VP8.open(s, { max_pixels = 10000 })
      end)
      run('webp_sm', 'w2.webp', function(s)
        return VP8.open(s, { max_pixels = 100000 })
      end)
      report('bench done')
      pcall(LOG.flush)
    end, {
      on_error = function(e)
        report('bench TASKERR ' .. tostring(e))
        pcall(LOG.flush)
      end,
    })
  end

  local probe = function()
    local real = STATE.ctx.files
    local parts = {}
    local g = {
      'coroutine=' .. type(coroutine),
      'table=' .. type(table),
      'string=' .. type(string),
      'math=' .. type(math),
      'utf8=' .. type(utf8),
      'setmetatable=' .. type(setmetatable),
      'pcall=' .. type(pcall),
      'xpcall=' .. type(xpcall),
      'select=' .. type(select),
      'collectgarbage=' .. type(collectgarbage),
      'load=' .. type(load),
      'loadstring=' .. type(loadstring),
      'require=' .. type(require),
      'os=' .. type(os),
      'io=' .. type(io),
      'utf8len=' .. type(utf8 and utf8.len),
      'stringpack=' .. type(string and string.pack),
    }
    parts[#parts + 1] = 'globals ' .. table.concat(g, ' ')
    if type(coroutine) == 'table' then
      local g2 = {}
      for _, n in ipairs({ 'create', 'yield', 'resume', 'wrap', 'status', 'isyieldable' }) do
        g2[#g2 + 1] = n .. '=' .. type(coroutine[n])
      end
      parts[#parts + 1] = 'co ' .. table.concat(g2, ' ')
    end
    local pack = function(hex)
      hex = hex:gsub('%s+', '')
      local out = hex:gsub('%x%x', function(pair)
        return string.char(tonumber(pair, 16))
      end)
      return out
    end
    for _, nm in ipairs({ 'LTR', 'RTL' }) do
      local ok, img = pcall(function()
        return STATE.ctx.image:decode(pack(FRAME[nm]))
      end)
      parts[#parts + 1] = 'FRAME.' .. nm .. ' ok=' .. tostring(ok) .. ' img=' .. tostring(ok and img)
      if ok and img and img.release then
        pcall(function()
          img:release()
        end)
      end
    end
    for _, item in ipairs({ { 'k1.jpg', 'webp' }, { 'og1.jpg', 'og' } }) do
      local body = read_all(real, item[1])
      local t0 = 0
      pcall(function()
        t0 = STATE.ctx.clock:millis()
      end)
      local ok, img = pcall(function()
        return STATE.ctx.image:decode(body, { max_w = 200, max_h = 300 })
      end)
      local t1 = 0
      pcall(function()
        t1 = STATE.ctx.clock:millis()
      end)
      parts[#parts + 1] = 'C '
        .. item[2]
        .. ' len='
        .. tostring(body and #body)
        .. ' ok='
        .. tostring(ok)
        .. ' img='
        .. tostring(ok and img)
        .. ' wh='
        .. tostring(ok and img and (tostring(img.width) .. 'x' .. tostring(img.height)))
        .. ' ms='
        .. tostring(t1 - t0)
      if ok and img and img.release then
        pcall(function()
          img:release()
        end)
      end
    end
    report('probe ' .. table.concat(parts, ' | '))
    pcall(LOG.flush)
  end

  local drive = function()
    local ok, text = pcall(function()
      return STATE.ctx.files:read('drive.txt', 0, 256)
    end)
    if not ok or not text then
      return
    end
    local url = text:match('url=([^\n]+)')
    local pages = tonumber(text:match('pages=(%d+)')) or 0
    local open = tonumber(text:match('open=(%d+)'))
    if text:match('bench=1') then
      bench()
      if not url then
        return
      end
    end
    if not url then
      return
    end
    if text:match('draw=1') then
      draw_test = true
      HOST.invalidate()
    end
    report('drive ' .. url .. ' pages=' .. pages .. ' open=' .. tostring(open))
    if text:match('probe=1') then
      probe()
    end
    local i = 0
    local tick
    tick = function()
      i = i + 1
      local t0, t1 = 0, 0
      pcall(function()
        t0 = STATE.ctx.clock:millis()
      end)
      local ok2, err = pcall(function()
        if i == 1 then
          CATALOG.open(url)
        elseif i <= pages and STATE.feed then
          CATALOG.page(1)
        elseif open and STATE.feed then
          CATALOG.entry(STATE.feed.entries[open])
        end
      end)
      pcall(function()
        t1 = STATE.ctx.clock:millis()
      end)
      local kb = -1
      pcall(function()
        kb = math.floor(STATE.ctx.gc:count())
      end)
      report(
        ('step=%d ok=%s err=%s ms=%s page=%s entries=%d kb=%d screen=%s busy=%s serr=%s'):format(
          i,
          tostring(ok2),
          tostring(err),
          tostring(t1 - t0),
          tostring(STATE.feed and STATE.feed.page),
          STATE.feed and #STATE.feed.entries or -1,
          kb,
          tostring(STATE.screen),
          tostring(STATE.busy),
          tostring(STATE.err)
        )
      )
      if i <= pages + 1 then
        STATE.ctx:after(900, tick)
      end
    end
    STATE.ctx:after(1500, tick)
  end

  local draw = on_draw
  on_draw = function(ctx, g)
    draw(ctx, g)
    if not draw_test then
      return
    end
    draw_test = false
    local show = function(file, x, y)
      local real = install_proxy()
      local body = read_all(real, file)
      local ok, img = pcall(function()
        return ctx.image:decode(body)
      end)
      if ok and img then
        g:image(img, x, y, { w = 150, h = 199 })
        g:text(x, y + 205, file, { font = ctx.fonts.small })
      else
        g:text(x, y + 205, file .. ' FAIL', { font = ctx.fonts.small })
      end
    end
    show('f1.png', 20, 20)
    show('f3.jpg', 200, 20)
  end

  local load = on_load
  on_load = function(ctx)
    local result = load(ctx)
    install_proxy()
    STATE.ctx:after(600, drive)
    return result
  end
end
