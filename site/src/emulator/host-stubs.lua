ctx = {}
ctx.api = { major = 2, minor = 41 }
ctx.screen = {
  width = 480,
  height = 800,
  orientation = 'portrait',
  gray_levels = 2,
  gray_still = 2,
  occlusion = { top = 0, right = 0, bottom = 0, left = 0 },
}
ctx.capabilities = {
  pointer = true,
  dialog = true,
  image_decode = true,
  image_transform = true,
  ui = true,
  reader = true,
  frontlight = true,
  pattern = true,
  ttf = false,
}
ctx.i18n = { locale = 'en' }
ctx.state = {}

local function make_font(name, px, lh)
  return {
    name = name,
    px = px,
    line_height = lh,
    measure = function(self, s)
      return py_measure(self.px, tostring(s or ''))
    end,
  }
end

ctx.fonts = {
  small = make_font('small', 17, 20),
  medium = make_font('medium', 20, 24),
  large = make_font('large', 26, 30),
}

function ctx.fonts:size(n)
  local px = math.floor(tonumber(n) or 20)
  return make_font('size', px, px)
end

function make_image(key, w, h)
  return {
    key = key,
    width = tonumber(w) or 0,
    height = tonumber(h) or 0,
    release = function(self)
      py_image_release(self.key)
    end,
  }
end

ctx.image = {
  decode = function(self, data, opts)
    if opts ~= nil and type(opts) ~= 'table' then
      error("bad argument #2 to 'decode' (table expected, got " .. type(opts) .. ')')
    end
    local key, w, h = py_image_decode(data, tonumber(opts and opts.max_w) or 0, tonumber(opts and opts.max_h) or 0)
    if not key then
      return nil, w
    end
    return make_image(key, w, h)
  end,
}

local function make_space(space)
  local api = {}
  function api:read(name, offset, len)
    return py_fs_read(space, '', tostring(name or ''), tonumber(offset) or 0, tonumber(len) or 65536)
  end
  function api:write(name, data)
    return py_fs_write(space, '', tostring(name or ''), data or '')
  end
  function api:append(name, data)
    return py_fs_append(space, '', tostring(name or ''), data or '')
  end
  function api:exists(name)
    return py_fs_exists(space, '', tostring(name or ''))
  end
  function api:remove(name)
    return py_fs_remove(space, '', tostring(name or ''))
  end
  function api:list()
    return py_fs_list(space, '')
  end
  function api:size(name)
    return py_fs_size(space, '', tostring(name or ''))
  end
  function api:folder(name)
    local prefix = tostring(name or '')
    local f = {}
    function f:read(n, offset, len)
      return py_fs_read(space, prefix, tostring(n or ''), tonumber(offset) or 0, tonumber(len) or 65536)
    end
    function f:write(n, data)
      return py_fs_write(space, prefix, tostring(n or ''), data or '')
    end
    function f:append(n, data)
      return py_fs_append(space, prefix, tostring(n or ''), data or '')
    end
    function f:exists(n)
      return py_fs_exists(space, prefix, tostring(n or ''))
    end
    function f:remove(n)
      return py_fs_remove(space, prefix, tostring(n or ''))
    end
    function f:list()
      return py_fs_list(space, prefix)
    end
    function f:size(n)
      return py_fs_size(space, prefix, tostring(n or ''))
    end
    return f
  end
  return api
end

ctx.storage = make_space('storage')
ctx.files = make_space('files')
ctx.files.path = '/AppFiles/opdsbrowser'

function make_response(status, body, headers, nbytes, err, saved, ok)
  return {
    ok = ok ~= false and status ~= nil,
    status = status,
    body = body or '',
    headers = headers or {},
    bytes = nbytes or #(body or ''),
    err = err,
    saved = saved,
  }
end

local function parse_headers(blob)
  local out = {}
  local at = 1
  local n = #blob
  while at <= n do
    local z = blob:find('\0', at, true)
    if not z then
      break
    end
    local k = blob:sub(at, z - 1)
    at = z + 1
    z = blob:find('\0', at, true)
    if not z then
      break
    end
    local v = blob:sub(at, z - 1)
    at = z + 1
    out[k] = v
  end
  return out
end

ctx.net = {
  request = function(self, opts, fn)
    opts = opts or {}
    local parts, np = {}, 0
    for k, v in pairs(opts.headers or {}) do
      np = np + 1
      parts[np] = tostring(k) .. '\0' .. tostring(v) .. '\0'
    end
    local save = opts.save
    local dispatch = function(transport_err, status, body, headers_blob, nbytes, saved, field_err)
      local headers = parse_headers(headers_blob or '')
      if transport_err then
        fn(ctx, make_response(nil, nil, headers, 0, field_err or 'network', false, false))
      else
        fn(ctx, make_response(status, body, headers, nbytes, field_err, saved, true))
      end
    end
    py_net_request(
      tostring(opts.url or ''),
      tostring(opts.method or 'GET'),
      opts.body or '',
      table.concat(parts, '', 1, np),
      save ~= nil,
      tostring(save and save.to or 'files'),
      tostring(save and save.name or ''),
      save and save.keep == true or false,
      tonumber(save and save.max_bytes) or 786432,
      dispatch
    )
    return { cancel = function() end }
  end,
  keep_wifi = function(self, ms) end,
}

ctx.base64 = {
  encode = function(self, s)
    return py_b64_encode(s)
  end,
}

ctx.json = {
  null = {},
  decode = function(self, text)
    if type(text) ~= 'string' then
      error("bad argument #2 to 'decode' (string expected, got " .. type(text) .. ')', 2)
    end
    return py_json_decode(text, self.null)
  end,
}

ctx.input = {
  text = function(self, opts, fn)
    opts = opts or {}
    py_input_text(tostring(opts.title or ''), tostring(opts.text or ''), function(value)
      fn(ctx, value)
    end)
  end,
}

ctx.dialog = {
  confirm = function(self, opts, fn)
    opts = opts or {}
    py_confirm(tostring(opts.title or ''), tostring(opts.message or ''), function(ok)
      fn(ctx, ok == true)
    end)
  end,
  toast = function(self, s)
    py_toast(tostring(s or ''))
  end,
}

ctx.clock = {
  millis = function(self)
    return py_millis()
  end,
}

ctx.device = {
  battery = function(self)
    return { percent = 82, charging = false }
  end,
  display = function(self)
    return { dark = py_system_dark() }
  end,
}

ctx.system = {
  can_open = function()
    return false
  end,
  open = function() end,
}

ctx.invalidate = function()
  py_invalidate()
end
ctx.save_state = function() end
ctx.set_tick = function(self, ms) end
ctx.defer_full_refresh = function(self, n) end
ctx.after = function(self, ms, fn)
  py_after(tonumber(ms) or 0, function()
    fn(ctx)
  end)
end
ctx.longtask = {
  start = function() end,
  feed = function() end,
  stop = function() end,
}
ctx.watchdog = ctx.longtask
ctx.budget = { extend = function() end }
ctx.gc = {
  collect = function() end,
  count = function()
    return 0
  end,
}
ctx.quit = function() end
ctx.log = function() end

g = {}

local function font_px(o)
  local f = o and o.font
  if type(f) == 'table' and tonumber(f.px) then
    return tonumber(f.px)
  end
  return 20
end

local function color_of(o)
  if type(o) == 'table' then
    return o.color
  end
  return nil
end

function g:clear(v)
  py_g_clear(tonumber(v) or 0)
end

function g:text(x, y, s, o)
  py_g_text(tonumber(x) or 0, tonumber(y) or 0, tostring(s or ''), font_px(o), color_of(o))
end

function g:text_box(x, y, w, h, s, o)
  py_g_text_box(
    tonumber(x) or 0,
    tonumber(y) or 0,
    tonumber(w) or 0,
    tonumber(h) or 0,
    tostring(s or ''),
    font_px(o),
    color_of(o)
  )
end

function g:rect(x, y, w, h, o)
  o = o or {}
  py_g_rect(
    tonumber(x) or 0,
    tonumber(y) or 0,
    tonumber(w) or 0,
    tonumber(h) or 0,
    tonumber(o.radius) or 0,
    o.fill == true,
    tonumber(o.line_width) or 1,
    color_of(o)
  )
end

function g:line(x1, y1, x2, y2, o)
  o = o or {}
  py_g_line(
    tonumber(x1) or 0,
    tonumber(y1) or 0,
    tonumber(x2) or 0,
    tonumber(y2) or 0,
    tonumber(o.line_width) or 1,
    color_of(o)
  )
end

function g:circle(x, y, r, o)
  o = o or {}
  py_g_circle(
    tonumber(x) or 0,
    tonumber(y) or 0,
    tonumber(r) or 0,
    o.fill == true,
    tonumber(o.line_width) or 1,
    color_of(o)
  )
end

function g:pattern(x, y, w, h, o)
  o = o or {}
  py_g_pattern(
    tonumber(x) or 0,
    tonumber(y) or 0,
    tonumber(w) or 0,
    tonumber(h) or 0,
    tonumber(o.density) or 50,
    color_of(o)
  )
end

function g:image(img, x, y, o)
  o = o or {}
  local key = type(img) == 'table' and tostring(img.key or '') or ''
  local w = tonumber(o.w) or (type(img) == 'table' and tonumber(img.width)) or 0
  local h = tonumber(o.h) or (type(img) == 'table' and tonumber(img.height)) or 0
  py_g_image(key, tonumber(x) or 0, tonumber(y) or 0, w, h, o.invert == true)
end

function g:size()
  return py_width(), py_height()
end

function g:measure(font, s)
  local px = type(font) == 'table' and tonumber(font.px) or 20
  return py_measure(px, tostring(s or ''))
end

function g:measure_text(font, s)
  return g:measure(font, s)
end

function g:polyline() end
function g:polygon() end
function g:fill_pattern() end
function g:pattern_rect() end
function g:arc() end
