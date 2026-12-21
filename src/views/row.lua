local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local MODELS = dofile('src/models.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local MARQUEE = dofile('src/viewmodels/marquee.lua')

local Row = {}

local short_id = function(e)
  local id = tostring(e.id or '')
  local n = id:match('/(%d+)%.opds$') or id:match('/(%d+)/?$')
  if n then
    return '#' .. n
  end
  local u = id:match('urn:uuid:(%x%x%x%x)')
  if u then
    return u
  end
  local tail = id:match('([^/:]+)$')
  return tail and tail:sub(1, 8) or nil
end

local DETAILS = setmetatable({}, { __mode = 'k' })

Row.details = function(entries)
  local cached = entries and DETAILS[entries]
  if cached then
    return cached
  end
  local count, out = {}, {}
  for _, e in ipairs(entries or {}) do
    local key = e.title or ''
    count[key] = (count[key] or 0) + 1
  end
  for _, e in ipairs(entries or {}) do
    if count[e.title or ''] > 1 then
      out[e] = short_id(e)
    end
  end
  if entries then
    DETAILS[entries] = out
  end
  return out
end

Row.draw = function(g, fonts, top, e, scroll, detail, band)
  local downloadable = #(e.acquisitions or {}) > 0
  local tag = downloadable and MODELS.type_label(e.acquisitions[1].type) or nil
  local open_access = type(e.open_access) == 'table' and #e.open_access > 0
  if not downloadable and not e.navigation and not open_access then
    tag = H.T('book.no_file')
  end
  local sub = e.author ~= '' and e.author or (e.summary or ''):gsub('%s+', ' ')
  if detail and detail ~= '' then
    sub = (sub and sub ~= '' and (sub .. '  ·  ') or '') .. detail
  end
  UI.row(g, fonts, top, 76, {
    title = e.title,
    subtitle = sub,
    tag = tag,
    chevron = e.navigation ~= nil,
    scroll = scroll,
    image = e.cover and S.covers[e.cover],
    cover_slot = e.cover ~= nil or #(e.acquisitions or {}) > 0,
    author = e.author,
    band = band,
  })
  return {
    x = 0,
    y = top,
    w = S.w,
    h = 76,
    action = function()
      CATALOG.entry(e)
    end,
    long = function()
      MARQUEE.start(e)
    end,
  }
end

return Row
