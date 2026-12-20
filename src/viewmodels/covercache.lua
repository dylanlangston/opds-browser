-- Disk cache of downscaled cover PNGs backed by an append-only pack store:
-- LRU index, byte/entry caps, storage-quota guard and legacy cleanup.
local S = dofile('src/viewmodels/state.lua')
local PackStore = dofile('src/packstore.lua')

local Covercache = {}

Covercache.MAX_ENTRIES = 2048
Covercache.MAX_BYTES = 32 * 1024 * 1024
Covercache.MAX_RECORD = 262144
Covercache.MAX_TOTAL_FILES = 480
Covercache.MAX_TOTAL_BYTES = 120 * 1024 * 1024
Covercache.INDEX = 'cpack.idx'
Covercache.COMPACT_MIN = 262144
Covercache.COMPACT_PCT = 40

Covercache.key = function(origin, id)
  local h = 7
  for i = 1, #origin do
    h = (h * 31 + origin:byte(i)) % 1000003
  end
  return h .. '_' .. tostring(id)
end

local store
local swept_legacy = false

local clean_legacy = function()
  if swept_legacy then
    return
  end
  swept_legacy = true
  local ok, list = pcall(function()
    return S.ctx.files:list()
  end)
  if not ok or type(list) ~= 'table' then
    return
  end
  for _, entry in ipairs(list) do
    local n = type(entry) == 'table' and entry.name or entry
    if type(n) == 'string' and (n:match('^cover_[%w_]+%.png$') or n == 'cidx.txt') then
      pcall(function()
        S.ctx.files:remove(n)
      end)
    end
  end
end

local get_store = function()
  if store and store.ctx == S.ctx then
    return store
  end
  clean_legacy()
  store = PackStore.new(S.ctx, {
    packs = { 'pack1.bin', 'pack2.bin' },
    index = Covercache.INDEX,
    max_entries = Covercache.MAX_ENTRIES,
    max_bytes = Covercache.MAX_BYTES,
    max_total_files = Covercache.MAX_TOTAL_FILES,
    max_total_bytes = Covercache.MAX_TOTAL_BYTES,
    compact_min = Covercache.COMPACT_MIN,
    compact_pct = Covercache.COMPACT_PCT,
    max_record = Covercache.MAX_RECORD,
  })
  return store
end

Covercache.touch = function(key, size)
  get_store():touch(key, size)
end

Covercache.load = function(key)
  return get_store():load(key)
end

Covercache.writer = function(key)
  return get_store():writer(key)
end

Covercache.save = function(key, data)
  return get_store():save(key, data)
end

Covercache.prune = function()
  get_store():prune()
end

Covercache.flush = function()
  get_store():flush()
end

Covercache.count = function()
  return get_store():count()
end

Covercache.clear = function()
  get_store():clear()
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
      and (
        n:match('^feed%d+%.tmp$')
        or n == 'cover.tmp'
        or n == 'search.tmp'
        or n:match('^o%d+%.tmp$')
        or n:match('^s%d+%.tmp$')
        or n:match('^k%d+%.tmp$')
        or n:match('^h%d+%.tmp$')
      )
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
