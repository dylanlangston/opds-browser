local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local Json = dofile('src/opds/json.lua')
local Util = dofile('src/opds2/util.lua')
local Html = dofile('src/html.lua')
local LOG = dofile('src/log.lua')

local Summary = {}

local gen = 0
local job = nil

local trim = function(s)
  return (tostring(s or ''):match('^%s*(.-)%s*$')) or ''
end

local text_of = function(value, null)
  if type(value) == 'string' then
    return trim(value)
  end
  if type(value) == 'table' and value ~= null then
    local text = value.value
    if type(text) == 'string' then
      return trim(text)
    end
  end
  return ''
end

Summary.cancel = function()
  gen = gen + 1
  if job then
    pcall(job)
    job = nil
  end
  S.book_summary_loading = false
end

Summary.load = function(url)
  Summary.cancel()
  if not url or url == '' or not S.book then
    return
  end
  local mygen = gen
  S.book_summary_loading = true
  job = H.request(url, function(body, err)
    if mygen ~= gen then
      return
    end
    job = nil
    S.book_summary_loading = false
    if not err and type(body) == 'string' and S.book then
      local value, _, null = Json.decode(body, S.ctx)
      if type(value) == 'table' and value ~= null then
        local raw = value.description
        if raw == nil or raw == null then
          raw = value.summary
        end
        local text = Html.to_text(Util.clip(text_of(raw, null), Util.MAX_SUMMARY))
        if text ~= '' then
          S.book.summary = Util.clip(text, Util.MAX_SUMMARY)
          LOG.debug('booksummary', 'loaded ' .. url)
        end
      end
    end
    H.invalidate()
  end, { ['Accept'] = 'application/json' }, nil, 'GET', nil, true)
end

return Summary
