local S = dofile('src/viewmodels/state.lua')
local Covercache = dofile('src/viewmodels/covercache.lua')

local store = {}
local files = {
  size = function(_, n)
    return store[n] and #store[n] or 0
  end,
  read = function(_, n, at, len)
    local d = store[n]
    if not d or len > 65536 then
      return nil
    end
    return d:sub((at or 0) + 1, (at or 0) + len)
  end,
  write = function(_, n, d)
    store[n] = d
    return true
  end,
  append = function(_, n, d)
    store[n] = (store[n] or '') .. d
    return true
  end,
  exists = function(_, n)
    return store[n] ~= nil
  end,
  remove = function(_, n)
    store[n] = nil
    return true
  end,
  list = function(_)
    local out = {}
    for n in pairs(store) do
      out[#out + 1] = n
    end
    table.sort(out)
    return out
  end,
}
S.ctx = { files = files }

Covercache.MAX = 2
Covercache.MAX_BYTES = 1024
Covercache.MAX_TOTAL_FILES = 480
Covercache.MAX_TOTAL_BYTES = 120 * 1024 * 1024

check(Covercache.save('k1', 'AAAAAA'), 'save k1')
check(Covercache.save('k2', 'BBBBBB'), 'save k2')
eq(store['cover_k1.png'], 'AAAAAA', 'k1 written')
eq(store['cover_k2.png'], 'BBBBBB', 'k2 written')

local got = Covercache.load('k1')
eq(got, 'AAAAAA', 'load returns the cached bytes')
check(Covercache.save('k3', 'CCCCCC'), 'save k3')
eq(store['cover_k2.png'], nil, 'the least recently used (k2) is evicted first')
eq(store['cover_k1.png'], 'AAAAAA', 'the recently touched k1 survives')
eq(store['cover_k3.png'], 'CCCCCC', 'the new k3 is kept')

Covercache.MAX_BYTES = 10
check(Covercache.save('k4', '12345'), 'save k4 (5 bytes)')
check(Covercache.save('k5', '67890'), 'save k5 (5 bytes)')
check(store['cover_k1.png'] == nil and store['cover_k3.png'] == nil, 'byte cap evicts older covers')
eq(store['cover_k4.png'], '12345', 'k4 kept within the byte cap')
eq(store['cover_k5.png'], '67890', 'k5 kept within the byte cap')

Covercache.MAX_BYTES = 1024
Covercache.MAX = 10
Covercache.flush()
local idx = store['cidx.txt']
check(idx and idx:find('k5 ', 1, true), 'the LRU index is persisted')
local stamp5 = tonumber(idx:match('k5 (%d+)'))
check(Covercache.load('k4') ~= nil, 'loading k4 touches it')
Covercache.flush()
local idx2 = store['cidx.txt']
check(tonumber(idx2:match('k4 (%d+)')) > stamp5, 'a load moves the item to the newest stamp')

local fresh = dofile('src/viewmodels/covercache.lua')
fresh.MAX = 10
fresh.MAX_BYTES = 1024
eq(fresh.load('k4'), '12345', 'a new session loads through the persisted index')

store['feed1.tmp'] = 'x'
store['feed22.tmp'] = 'x'
store['cover.tmp'] = 'x'
store['o7.tmp'] = 'x'
store['user.txt'] = 'keep'
store['cover_k4.png'] = '12345'
local removed = Covercache.sweep()
eq(removed, 4, 'sweep removes stale temp files')
check(store['feed1.tmp'] == nil and store['cover.tmp'] == nil and store['o7.tmp'] == nil, 'temps are gone')
eq(store['user.txt'], 'keep', 'user files are untouched')
eq(store['cover_k4.png'], '12345', 'cached covers are untouched by the sweep')

Covercache.MAX_TOTAL_FILES = 2
store['other1'] = 'x'
store['other2'] = 'y'
Covercache.touch('k4', 5)
Covercache.prune()
check(store['cover_k4.png'] == nil, 'the quota guard evicts covers when the app folder is crowded')
