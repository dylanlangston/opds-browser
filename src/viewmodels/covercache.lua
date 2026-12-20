-- Disk cache of downscaled cover PNGs: LRU index, byte/file caps and a
-- storage-quota guard. Touch on use; evict the least recently used first.
local S = dofile('src/viewmodels/state.lua')
local Reader = dofile('src/opds/reader.lua')
local Stream = dofile('src/stream.lua')

local Covercache = {}

Covercache.MAX = 64
Covercache.MAX_BYTES = 4 * 1024 * 1024
Covercache.MAX_TOTAL_FILES = 480
Covercache.MAX_TOTAL_BYTES = 120 * 1024 * 1024
Covercache.CHUNK = 32768
Covercache.INDEX = 'cidx.txt'

Covercache.name = function(key)
  return 'cover_' .. tostring(key) .. '.png'
end

Covercache.key = function(origin, id)
  local h = 7
  for i = 1, #origin do
    h = (h * 31 + origin:byte(i)) % 1000003
  end
  return h .. '_' .. tostring(id)
end

local index, stamp, dirty

local next_stamp = function()
  stamp = (stamp or 0) + 1
  return stamp
end

local parse_index = function(text)
  local map = {}
  local top = 0
  for line in tostring(text or ''):gmatch('[^\n]+') do
    local key, s, size = line:match('^(%S+) (%d+) (%d+)$')
    if key then
      s = tonumber(s)
      map[key] = { stamp = s, size = tonumber(size) or 0 }
      if s > top then
        top = s
      end
    end
  end
  stamp = top
  return map
end

local ensure = function()
  if index then
    return
  end
  local text
  pcall(function()
    local size = tonumber(S.ctx.files:size(Covercache.INDEX) or 0)
    if size > 0 then
      text = S.ctx.files:read(Covercache.INDEX, 0, math.min(size, 65536))
    end
  end)
  index = parse_index(text)
  dirty = false
end

local write_index = function()
  if not index then
    return
  end
  local lines = {}
  for key, e in pairs(index) do
    lines[#lines + 1] = key .. ' ' .. e.stamp .. ' ' .. e.size
  end
  table.sort(lines)
  pcall(function()
    S.ctx.files:write(Covercache.INDEX, table.concat(lines, '\n') .. (#lines > 0 and '\n' or ''))
  end)
  dirty = false
end

local remove_key = function(key)
  pcall(function()
    S.ctx.files:remove(Covercache.name(key))
  end)
  if index then
    index[key] = nil
  end
end

Covercache.touch = function(key, size)
  ensure()
  local e = index[key]
  if not e then
    e = { stamp = 0, size = 0 }
    index[key] = e
  end
  e.stamp = next_stamp()
  if size then
    e.size = size
  end
  dirty = true
end

Covercache.load = function(key)
  ensure()
  local reader = Reader.new(S.ctx.files, Covercache.name(key))
  if not reader or reader.size == 0 then
    if index[key] then
      index[key] = nil
      dirty = true
    end
    return nil
  end
  local data = reader:range(0, reader.size)
  if not data or data == '' then
    return nil
  end
  Covercache.touch(key, #data)
  return data
end

Covercache.writer = function(key)
  return Stream.writer(S.ctx, Covercache.name(key), { chunk = 8192 })
end

Covercache.save = function(key, data)
  local writer = Covercache.writer(key)
  local ok = pcall(function()
    local at = 1
    while at <= #data do
      writer:write(data:sub(at, math.min(#data, at + Covercache.CHUNK - 1)))
      at = at + Covercache.CHUNK
    end
    writer:close()
  end)
  if not ok then
    return false
  end
  Covercache.touch(key, #data)
  Covercache.prune()
  return true
end

local names = function()
  local ok, list = pcall(function()
    return S.ctx.files:list()
  end)
  local out = {}
  if ok and type(list) == 'table' then
    for _, entry in ipairs(list) do
      local n = type(entry) == 'table' and entry.name or entry
      if type(n) == 'string' and n:match('^cover_[%w_]+%.png$') then
        out[#out + 1] = n
      end
    end
  end
  return out
end

local totals = function()
  local ok, list = pcall(function()
    return S.ctx.files:list()
  end)
  local files, bytes = 0, 0
  if ok and type(list) == 'table' then
    for _, entry in ipairs(list) do
      local n = type(entry) == 'table' and entry.name or entry
      if type(n) == 'string' then
        files = files + 1
        local s = 0
        pcall(function()
          s = tonumber(S.ctx.files:size(n) or 0)
        end)
        bytes = bytes + s
      end
    end
  end
  return files, bytes
end

local by_age = function()
  ensure()
  local keys = {}
  for k in pairs(index) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b)
    return (index[a].stamp or 0) < (index[b].stamp or 0)
  end)
  return keys
end

Covercache.prune = function()
  ensure()
  for _, n in ipairs(names()) do
    local key = n:match('^cover_(.+)%.png$')
    if key and not index[key] then
      index[key] = { stamp = 0, size = 0 }
    end
  end
  local keys = by_age()
  local count, bytes = #keys, 0
  for _, k in ipairs(keys) do
    bytes = bytes + (index[k].size or 0)
  end
  local total_files, total_bytes = totals()
  local at = 1
  while at <= #keys do
    local over = count > Covercache.MAX
      or bytes > Covercache.MAX_BYTES
      or total_files > Covercache.MAX_TOTAL_FILES
      or total_bytes > Covercache.MAX_TOTAL_BYTES
    if not over then
      break
    end
    local k = keys[at]
    local s = index[k].size or 0
    remove_key(k)
    count, bytes = count - 1, bytes - s
    total_files, total_bytes = total_files - 1, total_bytes - s
    dirty = true
    at = at + 1
  end
  if dirty then
    write_index()
  end
end

Covercache.flush = function()
  if dirty then
    write_index()
  end
end

Covercache.count = function()
  return #names()
end

Covercache.clear = function()
  for _, n in ipairs(names()) do
    pcall(function()
      S.ctx.files:remove(n)
    end)
  end
  index, stamp, dirty = {}, 0, false
  pcall(function()
    S.ctx.files:remove(Covercache.INDEX)
  end)
  return #names()
end

Covercache.sweep = function()
  local ok, list = pcall(function()
    return S.ctx.files:list()
  end)
  if not ok or type(list) ~= 'table' then
    return 0
  end
  local removed = 0
  for _, entry in ipairs(list) do
    local n = type(entry) == 'table' and entry.name or entry
    if
      type(n) == 'string'
      and (n:match('^feed%d+%.tmp$') or n == 'cover.tmp' or n:match('^o%d+%.tmp$') or n:match('^s%d+%.tmp$'))
    then
      pcall(function()
        S.ctx.files:remove(n)
      end)
      removed = removed + 1
    end
  end
  return removed
end

return Covercache
