-- Settings file: versioned key=value lines, percent-escaped. Fields come from
-- the Caelum structs, so adding a field to Settings or Source persists it.
local MODELS = dofile('src/models.lua')
local I18N = dofile('src/i18n.lua')

local Store = {}

local DEFAULT_URL = 'https://www.gutenberg.org/ebooks.opds/'

Store.VERSION = 2
Store.MAX_SOURCES = 64

Store.valid_folder = function(value)
  if type(value) ~= 'string' or value == '' or value == '.' or value == '..' or #value > 64 then
    return false
  end
  if value:find('/', 1, true) or value:find(string.char(92), 1, true) then
    return false
  end
  return value:find(string.char(0), 1, true) == nil
end

local MIGRATIONS = {}

MIGRATIONS[1] = function(kv)
  if not kv['s.1.url'] and kv.url then
    kv['s.1.url'], kv['s.1.user'], kv['s.1.pass'] = kv.url, kv.user, kv.pass
  end
end

local migrate = function(kv, version)
  while version < Store.VERSION do
    if MIGRATIONS[version] then
      MIGRATIONS[version](kv)
    end
    version = version + 1
  end
end

local escape = function(v)
  return (tostring(v):gsub('%%', '%%25'):gsub('\r', '%%0D'):gsub('\n', '%%0A'))
end

local unescape = function(v)
  return (v:gsub('%%(%x%x)', function(h)
    return string.char(tonumber(h, 16))
  end))
end

local KEY = 'opds-browser/settings'

local bxor = function(a, b)
  local out, bit = 0, 1
  while a > 0 or b > 0 do
    if a % 2 ~= b % 2 then
      out = out + bit
    end
    a, b, bit = math.floor(a / 2), math.floor(b / 2), bit * 2
  end
  return out
end

local scramble = function(v)
  local out = {}
  for i = 1, #v do
    local k = KEY:byte((i - 1) % #KEY + 1)
    out[i] = string.format('%02x', bxor(v:byte(i), k))
  end
  return 'x1:' .. table.concat(out)
end

local unscramble = function(v)
  if type(v) ~= 'string' or v:sub(1, 3) ~= 'x1:' then
    return v
  end
  local hex, out, at = v:sub(4), {}, 0
  for i = 1, #hex, 2 do
    local b = tonumber(hex:sub(i, i + 1), 16)
    if not b then
      return v
    end
    local k = KEY:byte(at % #KEY + 1)
    out[#out + 1] = string.char(bxor(b, k))
    at = at + 1
  end
  return table.concat(out)
end

local source_name = function(url, T)
  return url:match('^%w+://([^/]+)') or T('settings.catalog')
end

local SETTING_FIELDS = MODELS.fields(MODELS.Settings)
local SOURCE_FIELDS = MODELS.fields(MODELS.Source)

local names = function(fields)
  local out = {}
  for name in pairs(fields) do
    out[#out + 1] = name
  end
  table.sort(out)
  return out
end

local SETTINGS = names(SETTING_FIELDS)
local SOURCES = names(SOURCE_FIELDS)

Store.load = function(ctx)
  local out = { sources = {} }
  for name, meta in pairs(SETTING_FIELDS) do
    out[name] = meta.default_value
  end
  local kv = {}
  local ok, text = pcall(function()
    return ctx.storage:read('settings.txt')
  end)
  if ok and type(text) == 'string' then
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
      local k, v = line:match('^([%w_.]+)=(.*)$')
      if k then
        kv[k] = unescape(v)
      end
    end
  end
  local version = tonumber(kv.v)
  if not version or version ~= version or version < 1 then
    version = 1
  elseif version > 1000000 then
    version = 1000000
  end
  out.version = math.floor(version)
  out.future = out.version > Store.VERSION
  migrate(kv, out.version)
  local T = I18N.new({ setting = kv.lang, locale = I18N.locale_of(ctx) })

  for n = 1, Store.MAX_SOURCES do
    if kv['s.' .. n .. '.url'] == nil then
      break
    end
    local src = {}
    for name, meta in pairs(SOURCE_FIELDS) do
      src[name] = kv['s.' .. n .. '.' .. name] or meta.default_value
    end
    src.user, src.pass = unscramble(src.user), unscramble(src.pass)
    if src.name == '' then
      src.name = source_name(src.url, T)
    end
    out.sources[n] = src
  end
  if #out.sources == 0 then
    local src = {}
    for name, meta in pairs(SOURCE_FIELDS) do
      src[name] = meta.default_value
    end
    src.url, src.name = DEFAULT_URL, source_name(DEFAULT_URL, T)
    out.sources[1] = src
  end

  for name in pairs(SETTING_FIELDS) do
    if kv[name] ~= nil then
      out[name] = kv[name]
    end
  end
  out.active = math.floor(tonumber(out.active) or 1)
  if out.active < 1 or out.active > #out.sources then
    out.active = 1
  end
  if not Store.valid_folder(out.folder) then
    out.folder = SETTING_FIELDS.folder.default_value
  end
  return out
end

Store.save = function(ctx, settings, sources)
  local lines = { 'v=' .. Store.VERSION }
  for _, name in ipairs(SETTINGS) do
    if settings[name] ~= nil and tostring(settings[name]) ~= '' then
      lines[#lines + 1] = name .. '=' .. escape(settings[name])
    end
  end
  for n, src in ipairs(sources or {}) do
    for _, name in ipairs(SOURCES) do
      local value = src[name] or ''
      if (name == 'user' or name == 'pass') and value ~= '' then
        value = scramble(value)
      end
      lines[#lines + 1] = 's.' .. n .. '.' .. name .. '=' .. escape(value)
    end
  end
  local ok, result = pcall(function()
    return ctx.storage:write('settings.txt', table.concat(lines, '\n'))
  end)
  return ok and result ~= false and result ~= nil
end

Store.DEFAULT_URL = DEFAULT_URL

return Store
