local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local OPDS = dofile('src/opds.lua')
local URL = dofile('src/opds/url.lua')
local Json = dofile('src/opds/json.lua')
local MODELS = dofile('src/models.lua')
local LOG = dofile('src/log.lua')

local Booklinks = {}

Booklinks.MAX_URLS = 4

local gen = 0
local job = nil

Booklinks.cancel = function()
  gen = gen + 1
  if job then
    pcall(job)
    job = nil
  end
  S.book_links_loading = false
end

local pick = function(entry)
  local candidates = {}
  for _, acq in ipairs(entry.acquisitions or {}) do
    if acq.direct then
      candidates[#candidates + 1] = acq
    end
  end
  return MODELS.prefer(candidates)
end

local is_epub = function(acq)
  return acq ~= nil and tostring(acq.type or ''):lower():find('epub', 1, true) ~= nil
end

local archive_id = function(url)
  if type(url) ~= 'string' or not url:find('archive%.org') then
    return nil
  end
  local raw = url:match('[%?&]identifier=([^&#]+)')
  if not raw then
    return nil
  end
  return (raw:gsub('%%(%x%x)', function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local FILE_TYPES = {
  epub = 'application/epub+zip',
  pdf = 'application/pdf',
}

local archive_result = function(body)
  local value, _, null = Json.decode(body, S.ctx)
  if type(value) ~= 'table' or value == null then
    return nil
  end
  local result = value.result
  if type(result) ~= 'table' or result == null then
    return nil
  end
  return result
end

local archive_open = function(body)
  local meta = archive_result(body)
  if not meta then
    return false
  end
  local restricted = meta['access-restricted-item']
  return not (restricted == true or (type(restricted) == 'string' and restricted:lower() == 'true'))
end

local archive_file = function(body, id)
  local files = archive_result(body)
  if not files then
    return nil
  end
  local best, best_rank
  for _, file in ipairs(files) do
    if type(file) == 'table' and file ~= nil then
      local name = file.name
      local low = type(name) == 'string' and name:lower() or ''
      local ext = low:match('%.(%a+)$')
      local kind = ext and FILE_TYPES[ext]
      local hidden = file.private == true or file.private == 'true'
      if kind and not hidden and not low:find('_lcp', 1, true) and not low:find('_encrypted', 1, true) then
        local rank = ext == 'epub' and 2 or 1
        if ext == 'epub' and low == (id .. '.epub'):lower() then
          rank = 3
        end
        if not best or rank > best_rank then
          best_rank = rank
          best = {
            href = 'https://archive.org/download/' .. URL.urlencode(id) .. '/' .. URL.urlencode(name),
            type = kind,
            length = file.size,
          }
        end
      end
    end
  end
  return best
end

local better = function(a, b)
  if not a then
    return b
  end
  if not b then
    return a
  end
  if MODELS.prefer({ a, b }) == b then
    return b
  end
  return a
end

Booklinks.load = function(urls)
  Booklinks.cancel()
  if type(urls) ~= 'table' or #urls == 0 or not S.book then
    return
  end
  local mygen = gen
  local archive, other = {}, {}
  for _, url in ipairs(urls) do
    if archive_id(url) then
      archive[#archive + 1] = url
    else
      other[#other + 1] = url
    end
  end
  local list = {}
  for _, group in ipairs({ archive, other }) do
    for _, url in ipairs(group) do
      if #list < Booklinks.MAX_URLS then
        list[#list + 1] = url
      end
    end
  end
  local index, best = 1, nil
  S.book_links_loading = true
  H.invalidate()
  local request, finish, next
  request = function(url, headers, cb)
    if mygen ~= gen then
      return
    end
    local replied, canceller = false, nil
    canceller = H.request(url, function(body, err, resp_headers, _, _, final_url)
      if mygen ~= gen then
        return
      end
      replied = true
      job = nil
      cb(body, err, resp_headers, final_url)
    end, headers)
    if not replied then
      job = canceller
    end
  end
  finish = function()
    job = nil
    S.book_links_loading = false
    if best and S.book and mygen == gen then
      S.book.href = best.href or ''
      S.book.type = best.type or ''
      S.book.length = math.floor(tonumber(best.length) or 0)
      LOG.info('booklinks', 'found ' .. tostring(S.book.href))
    end
    H.invalidate()
  end
  next = function()
    if mygen ~= gen then
      return
    end
    if index > #list then
      return finish()
    end
    local url = list[index]
    index = index + 1
    local id = archive_id(url)
    if id then
      return request(
        'https://archive.org/metadata/' .. URL.urlencode(id) .. '/metadata',
        { ['Accept'] = 'application/json' },
        function(meta_body, meta_err)
          if meta_err or type(meta_body) ~= 'string' or not archive_open(meta_body) then
            return next()
          end
          request(
            'https://archive.org/metadata/' .. URL.urlencode(id) .. '/files',
            { ['Accept'] = 'application/json' },
            function(files_body, files_err)
              if not files_err and type(files_body) == 'string' then
                local found = archive_file(files_body, id)
                if found then
                  best = better(best, found)
                  return finish()
                end
              end
              next()
            end
          )
        end
      )
    end
    request(
      url,
      { ['Accept'] = 'application/opds-publication+json, application/opds+json' },
      function(body, err, _, final_url)
        local found
        if not err and type(body) == 'string' and body ~= '' then
          local feed = OPDS.parse_json(body, final_url or url, S.ctx, { publication = true })
          local entry = feed and feed.entries and feed.entries[1]
          found = entry and pick(entry)
        end
        if found then
          best = better(best, found)
        end
        if is_epub(best) then
          return finish()
        end
        next()
      end
    )
  end
  next()
end

return Booklinks
