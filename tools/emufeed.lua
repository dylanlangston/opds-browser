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
local GIF = dofile('src/image/gif.lua')
local BMP = dofile('src/image/bmp.lua')
local PNG = dofile('src/image/png.lua')
local Codec = dofile('src/image/codec.lua')
local OPDS = dofile('src/opds.lua')
local UI_MOD = dofile('src/ui.lua')
local COVERS = dofile('src/viewmodels/covers.lua')
local SEARCHVM = dofile('src/viewmodels/search.lua')
local BOOKCOVER = dofile('src/views/bookcover.lua')
local PLACEHOLDER = dofile('src/ui/placeholder.lua')

do
  local request = HOST.request
  local proxy, aliases, report

  local real_files
  local install_proxy = function()
    if proxy then
      return real_files, proxy
    end
    real_files = STATE.ctx.files
    local real = real_files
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
    return real_files, proxy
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
    if report and name then
      report('file ' .. tostring(target.file) .. ' size=' .. tostring(size))
    end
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
  local profiling = false
  local captured_g
  local host_draws = 0

  local pnow = function()
    local ok, v = pcall(function()
      return STATE.ctx.clock:millis()
    end)
    return ok and math.floor(tonumber(v) or 0) or 0
  end

  local heap = function()
    local ok, v = pcall(function()
      return math.floor(STATE.ctx.gc:count())
    end)
    return ok and v or -1
  end

  local measure_until = function(label, start, done_when, finish)
    local h0 = heap()
    local t0 = pnow()
    start()
    local function stop()
      local t1 = pnow()
      local h1 = heap()
      finish(t1 - t0, h0, h1)
    end
    if done_when() then
      stop()
      return
    end
    local function poll()
      if done_when() then
        stop()
      else
        STATE.ctx:after(1, poll)
      end
    end
    STATE.ctx:after(1, poll)
  end

  local profile_phases = {}

  local last_draw_ms, last_draw_heap = 0, -1
  local function request_draw(cb)
    local before = host_draws
    STATE.ctx.invalidate()
    local waits = 0
    local function check()
      if host_draws > before then
        cb()
        return
      end
      waits = waits + 1
      if waits >= 1000 then
        report('prof draw timeout')
        cb()
        return
      end
      STATE.ctx:after(1, check)
    end
    if host_draws > before then
      cb()
    else
      STATE.ctx:after(1, check)
    end
  end

  local add_draw_bench = function(label, n, pre)
    local total, warm_total, cold = 0, 0, 0
    local first_heap, last_heap = -1, -1
    for i = 1, n do
      local is_cold = i == 1
      local is_last = i == n
      profile_phases[#profile_phases + 1] = function(done)
        if pre then
          pre()
        end
        pcall(function()
          STATE.ctx.gc:collect()
        end)
        request_draw(function()
          local ms = math.max(0, last_draw_ms)
          if is_cold then
            first_heap = last_draw_heap
            cold = ms
          else
            warm_total = warm_total + ms
          end
          total = total + ms
          last_heap = last_draw_heap
          if is_last then
            local warm_n = n - 1
            report(
              ('prof draw_%s draws=%d cold_ms=%d warm_n=%d warm_avg_ms=%.2f total_ms=%d heap=%d'):format(
                label,
                n,
                cold,
                warm_n,
                (warm_n > 0 and (warm_total / warm_n) or 0),
                total,
                last_heap
              )
            )
          end
          done()
        end)
      end
    end
  end

  profile_phases[#profile_phases + 1] = function(done)
    local real = install_proxy()
    local const = read_all(real, 'g1.xml') or ''
    local search = read_all(real, 's1.xml') or ''
    local osd = read_all(real, 'osd.xml') or ''
    local bench_parse = function(label, text, base, n)
      if #text == 0 then
        report('prof ' .. label .. ' missing')
        return
      end
      pcall(function()
        STATE.ctx.gc:collect()
      end)
      local h0 = heap()
      local t0 = pnow()
      local feed
      for _ = 1, n do
        feed = OPDS.parse(text, base)
      end
      local t1 = pnow()
      local h1 = heap()
      report(
        ('prof %s n=%d ms=%d avg_ms=%.2f heap=%d->%d entries=%d title=%s'):format(
          label,
          n,
          t1 - t0,
          (t1 - t0) / n,
          h0,
          h1,
          feed and #feed.entries or -1,
          tostring(feed and feed.title)
        )
      )
    end
    bench_parse('opds_constitution', const, 'https://www.gutenberg.org/ebooks/5.opds', 1)
    bench_parse('opds_search', search, 'https://www.gutenberg.org/ebooks/search.opds/', 1)
    local t0 = pnow()
    local tmpl = OPDS.parse_search_description(osd)
    local t1 = pnow()
    report(('prof opds_search_desc ms=%d template=%s'):format(t1 - t0, tostring(tmpl)))
    done()
  end

  profile_phases[#profile_phases + 1] = function(done)
    STATE.feed, STATE.err, STATE.busy = nil, nil, false
    measure_until(
      'feed_open_r2',
      function()
        CATALOG.open('file://r2.xml')
      end,
      function()
        return not STATE.busy and (STATE.feed or STATE.err)
      end,
      function(ms, h0, h1)
        STATE.anim = nil
        local f = STATE.feed
        report(
          ('prof feed_open_r2 ms=%d heap=%d->%d entries=%d pages=%d err=%s title=%s'):format(
            ms,
            h0,
            h1,
            f and #f.entries or -1,
            f and #(f.pages or {}) or -1,
            tostring(STATE.err),
            tostring(f and f.title)
          )
        )
        done()
      end
    )
  end

  add_draw_bench('feed', 5, function()
    STATE.screen = 'feed'
    STATE.err, STATE.busy, STATE.query = nil, false, ''
    STATE.ticker, STATE.anim, STATE.page_from, STATE.cover_full = nil, nil, nil, nil
  end)

  profile_phases[#profile_phases + 1] = function(done)
    local h0 = heap()
    local t0 = pnow()
    CATALOG.page(1)
    local t1 = pnow()
    local h1 = heap()
    STATE.anim = nil
    local f = STATE.feed
    local e = f and f.entries[1]
    report(
      ('prof page_turn ms=%d heap=%d->%d page=%s entries=%d first=%s'):format(
        t1 - t0,
        h0,
        h1,
        tostring(f and f.page),
        f and #f.entries or -1,
        tostring(e and e.title)
      )
    )
    done()
  end

  add_draw_bench('feed_page2', 5, function()
    STATE.screen = 'feed'
  end)

  profile_phases[#profile_phases + 1] = function(done)
    local f = STATE.feed
    local e = f and f.entries[1]
    if not e then
      report('prof book_open missing entry')
      done()
      return
    end
    STATE.book_scroll, STATE.cover_full = 0, nil
    local h0 = heap()
    local t0 = pnow()
    CATALOG.entry(e)
    local t1 = pnow()
    local h1 = heap()
    local b = STATE.book
    report(
      ('prof book_open ms=%d heap=%d->%d screen=%s title=%s'):format(
        t1 - t0,
        h0,
        h1,
        tostring(STATE.screen),
        tostring(b and b.title)
      )
    )
    done()
  end

  add_draw_bench('book', 5, function()
    STATE.screen = 'book'
  end)

  profile_phases[#profile_phases + 1] = function(done)
    local f = STATE.fonts
    local b = STATE.book
    local title, author = b.title, b.author
    local size = BOOKCOVER.measure(STATE.w - 2 * UI_MOD.M, 420)
    local g = captured_g
    local h0 = heap()
    local t0 = pnow()
    for _ = 1, 3 do
      BOOKCOVER.draw(g, nil, 14, 80, size, title, author, false)
    end
    local t1 = pnow()
    report(
      ('prof bookcover_draw n=3 ms=%d avg_ms=%.2f heap=%d->%d'):format(
        t1 - t0,
        (t1 - t0) / 3,
        h0,
        heap()
      )
    )
    local t2 = pnow()
    for _ = 1, 5 do
      PLACEHOLDER.draw(g, f, 14, 100, 38, 52, title, title)
    end
    local t3 = pnow()
    report(('prof placeholder_draw n=5 ms=%d avg_ms=%.2f'):format(t3 - t2, (t3 - t2) / 5))
    local t4 = pnow()
    for i = 1, 5 do
      UI_MOD.short(f.medium, title .. ' ' .. tostring(i) .. ' and some more words to truncate here', 170)
    end
    local t5 = pnow()
    report(('prof text_short_n5 ms=%d avg_ms=%.2f'):format(t5 - t4, (t5 - t4) / 5))
    local t6 = pnow()
    for _ = 1, 50 do
      UI_MOD.width(f.medium, title)
    end
    local t7 = pnow()
    report(('prof text_width_n50 ms=%d'):format(t7 - t6))
    local t8 = pnow()
    for i = 1, 2 do
      UI_MOD.scrolled(f.medium, title, 250, (i - 1) * 2)
    end
    local t9 = pnow()
    report(('prof text_scrolled_n2 ms=%d'):format(t9 - t8))
    done()
  end

  add_draw_bench('settings', 5, function()
    STATE.screen = 'settings'
  end)

  add_draw_bench('home', 5, function()
    STATE.screen = 'home'
  end)

  profile_phases[#profile_phases + 1] = function(done)
    STATE.results, STATE.err, STATE.busy = nil, nil, false
    measure_until(
      'search_open',
      function()
        SEARCHVM.open_results('file://s1.xml')
      end,
      function()
        return not STATE.busy and (STATE.results or STATE.err)
      end,
      function(ms, h0, h1)
        local f = STATE.results
        report(
          ('prof search_open ms=%d heap=%d->%d entries=%d pages=%d err=%s title=%s'):format(
            ms,
            h0,
            h1,
            f and #f.entries or -1,
            f and #(f.pages or {}) or -1,
            tostring(STATE.err),
            tostring(f and f.title)
          )
        )
        done()
      end
    )
  end

  add_draw_bench('search', 5, function()
    STATE.screen = 'search'
    STATE.query = 'alice'
  end)

  add_draw_bench('feed_marquee', 4, function()
    STATE.screen = 'feed'
    local f = STATE.feed
    local e = f and f.entries[1]
    STATE.ticker = { key = e and (e.id or e.title) or 'x', offset = 0, steps = 0 }
    STATE.anim = nil
  end)

  add_draw_bench('feed_marquee_off2', 4, function()
    STATE.screen = 'feed'
    local f = STATE.feed
    local e = f and f.entries[1]
    STATE.ticker = { key = e and (e.id or e.title) or 'x', offset = 2, steps = 0 }
    STATE.anim = nil
  end)

  add_draw_bench('feed_anim', 4, function()
    STATE.screen = 'feed'
    local f = STATE.feed
    local e = f and f.entries[1]
    STATE.ticker = nil
    STATE.anim = { kind = 'page', frame = 1, steps = 3, frame_ms = 400 }
    STATE.page_from = 1
  end)

  profile_phases[#profile_phases + 1] = function(done)
    STATE.feed, STATE.err, STATE.busy = nil, nil, false
    measure_until(
      'feed_open_g1',
      function()
        CATALOG.open('file://g1.xml')
      end,
      function()
        return not STATE.busy and (STATE.feed or STATE.err)
      end,
      function(ms, h0, h1)
        STATE.anim = nil
        local f = STATE.feed
        local e = f and f.entries[1]
        report(
          ('prof feed_open_g1 ms=%d heap=%d->%d entries=%d pages=%d first=%s'):format(
            ms,
            h0,
            h1,
            f and #f.entries or -1,
            f and #(f.pages or {}) or -1,
            tostring(e and e.title)
          )
        )
        if not e then
          done()
          return
        end
        STATE.book_scroll, STATE.cover_full = 0, nil
        local bh0 = heap()
        local bt0 = pnow()
        CATALOG.entry(e)
        local bt1 = pnow()
        report(
          ('prof book_open_g1 ms=%d heap=%d->%d summary_len=%d'):format(
            bt1 - bt0,
            bh0,
            heap(),
            STATE.book and #STATE.book.summary or -1
          )
        )
        done()
      end
    )
  end

  add_draw_bench('book_g1', 5, function()
    STATE.screen = 'book'
    STATE.book_scroll = 0
  end)

  local profile_start = function()
    if not captured_g then
      STATE.ctx:after(100, profile_start)
      return
    end
    profiling = true
    local saved_queue = COVERS.queue
    COVERS.queue = function() end
    local index = 0
    local run_next
    local function advance()
      STATE.ctx:after(30, function()
        run_next()
      end)
    end
    run_next = function()
      index = index + 1
      local fn = profile_phases[index]
      if not fn then
        COVERS.queue = saved_queue
        profiling = false
        pcall(function()
          STATE.ctx.gc:collect()
        end)
        report('prof done heap=' .. tostring(heap()))
        pcall(LOG.flush)
        HOST.invalidate()
        return
      end
      local ok, err = xpcall(function()
        fn(advance)
      end, function(e)
        return tostring(e)
      end)
      if not ok then
        report('prof phase ' .. tostring(index) .. ' EXC ' .. tostring(err))
        COVERS.queue = saved_queue
        profiling = false
        HOST.invalidate()
      end
    end
    report('prof start heap=' .. tostring(heap()))
    advance()
  end


  local bench = function()
    local gc_count = function()
      local ok, v = pcall(function()
        return STATE.ctx.gc:count()
      end)
      return ok and tonumber(v) or -1
    end
    local heap = function()
      local ok, kb = pcall(function()
        STATE.ctx.gc:collect()
        return math.floor(STATE.ctx.gc:count())
      end)
      return ok and kb or -1
    end
    local function rows_of(w, h)
      local rows = {}
      for y = 0, h - 1 do
        local t = {}
        for x = 0, w - 1 do
          t[x + 1] = string.char((x * 7 + y * 13) % 256)
        end
        rows[y + 1] = table.concat(t)
      end
      return rows
    end
    Async.spawn(function()
      local function timed(label, fn)
        local pok, perr = pcall(function()
          local kb0 = heap()
          local peak = 0
          local sample = function()
            local c = gc_count()
            if c > peak then
              peak = c
            end
          end
          local t0 = STATE.ctx.clock:millis()
          local note = fn(sample)
          local t1 = STATE.ctx.clock:millis()
          local kb1 = heap()
          report(
            ('bench %s ms=%d heap=%d->%d peak=%d %s'):format(
              label,
              t1 - t0,
              kb0,
              kb1,
              peak,
              tostring(note or '')
            )
          )
        end)
        if not pok then
          report('bench ' .. label .. ' EXC ' .. tostring(perr))
        end
      end
      local function run(label, file, opener)
        timed(label, function(sample)
          local src = Stream.bytes(STATE.ctx, file)
          local job, err = opener(src)
          if not job then
            return 'err=' .. tostring(err)
          end
          local rows, bytes = 0, 0
          local ok, rerr = job:run(function(row)
            rows = rows + 1
            bytes = bytes + #row
            if rows % 8 == 0 then
              sample()
            end
          end)
          return ('ok=%s err=%s rows=%d bytes=%d dims=%dx%d'):format(
            tostring(ok),
            tostring(rerr),
            rows,
            bytes,
            job.width,
            job.height
          )
        end)
      end
      local function pipe_png(label, file, opts)
        timed(label, function(sample)
          local bytes = 0
          local sink = {
            write = function(_, data)
              bytes = bytes + #data
              return true
            end,
          }
          local o = {}
          for k, v in pairs(opts or {}) do
            o[k] = v
          end
          o.on_row = function(_, y)
            if y % 8 == 0 then
              sample()
            end
          end
          local w, h, err = Codec.to_png(Stream.bytes(STATE.ctx, file), sink, o)
          return ('ok=%s err=%s bytes=%d dims=%dx%d'):format(
            tostring(w ~= nil),
            tostring(err),
            bytes,
            tostring(w),
            tostring(h)
          )
        end)
      end
      run('webp_64', 'w0.webp', function(s)
        return VP8.open(s, { max_pixels = 10000 })
      end)
      run('webp_sm', 'w2.webp', function(s)
        return VP8.open(s, { max_pixels = 100000 })
      end)
      run('jpeg_cover', 'j1.jpg', function(s)
        return JPEG.open(s)
      end)
      run('jpeg_og', 'og1.jpg', function(s)
        return JPEG.open(s)
      end)
      run('gif_static', 'g1.gif', function(s)
        return GIF.open(s, { max_pixels = 100000, max_frames = 1 })
      end)
      run('gif_anim', 'g2.gif', function(s)
        return GIF.open(s, { max_pixels = 100000, max_frames = 16 })
      end)
      run('bmp_8', 'b1.bmp', function(s)
        return BMP.open(s, { max_pixels = 100000 })
      end)
      run('bmp_24', 'b2.bmp', function(s)
        return BMP.open(s, { max_pixels = 100000 })
      end)
      local png_rows = rows_of(170, 255)
      timed('png_enc', function(sample)
        local bytes = 0
        local sink = {
          write = function(_, data)
            bytes = bytes + #data
            return true
          end,
        }
        local enc = PNG.encoder(sink, 170, 255)
        for i, r in ipairs(png_rows) do
          enc:row(r)
          if i % 16 == 0 then
            sample()
          end
        end
        enc:finish()
        return 'bytes=' .. bytes
      end)
      timed('codec_webp_png', function(sample)
        local src = Stream.bytes(STATE.ctx, 'w2.webp')
        local png, w, h = Codec.png_bytes(src, {
          max_pixels = 100000,
          on_row = function(_, y)
            if y % 8 == 0 then
              sample()
            end
          end,
        })
        return 'ok='
          .. tostring(png ~= nil)
          .. ' bytes='
          .. tostring(png and #png)
          .. ' '
          .. tostring(w)
          .. 'x'
          .. tostring(h)
      end)
      timed('codec_jpeg_png', function(sample)
        local src = Stream.bytes(STATE.ctx, 'j1.jpg')
        local png, w, h = Codec.png_bytes(src, {
          on_row = function(_, y)
            if y % 8 == 0 then
              sample()
            end
          end,
        })
        return 'ok='
          .. tostring(png ~= nil)
          .. ' bytes='
          .. tostring(png and #png)
          .. ' '
          .. tostring(w)
          .. 'x'
          .. tostring(h)
      end)
      run('webp_md', 'w1.webp', function(s)
        return VP8.open(s, { max_pixels = 200000 })
      end)
      pipe_png('pipe_webp_md', 'w1.webp', { max_pixels = 200000 })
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
    if text:match('profile=1') then
      profile_start()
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
          STATE.screen = 'feed'
          HOST.invalidate()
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
    if profiling then
      captured_g = g
      local t0 = pnow()
      draw(ctx, g)
      last_draw_ms = pnow() - t0
      last_draw_heap = heap()
      host_draws = host_draws + 1
      return
    end
    captured_g = g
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
