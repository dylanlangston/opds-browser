local S = dofile('src/viewmodels/state.lua')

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

local default_covercache = dofile('src/viewmodels/covercache.lua')
eq(default_covercache.MAX_ENTRIES, 2048, 'default entry cap matches docs')

local function fresh(overrides)
  local C = dofile('src/viewmodels/covercache.lua')
  C.MAX_ENTRIES = 2048
  C.MAX_BYTES = 1024
  C.MAX_TOTAL_FILES = 480
  C.MAX_TOTAL_BYTES = 120 * 1024 * 1024
  C.COMPACT_MIN = 262144
  C.COMPACT_PCT = 40
  for k, v in pairs(overrides or {}) do
    C[k] = v
  end
  return C
end

local C = fresh({ MAX_ENTRIES = 3 })
check(C.save('k1', 'AAAAAA'), 'save k1')
check(C.save('k2', 'BBBBBB'), 'save k2')
check(C.save('k3', 'CCCCCC'), 'save k3')
eq(C.count(), 3, 'three entries in the pack store')
check(store['pack1.bin'] ~= nil, 'records are appended to the active pack file')
check(not store['cover_k1.png'], 'no individual cover files are created')
check(store['cpack.idx']:find('^CPK1 1 ', 1) ~= nil, 'the index has the pack header')
eq(C.load('k1'), 'AAAAAA', 'load returns the cached bytes')
check(C.save('k4', 'DDDDDD'), 'save k4 evicts the least recently used')
eq(C.count(), 3, 'entry cap enforced')
eq(C.load('k2'), nil, 'the oldest untouched entry is evicted')
eq(C.load('k1'), 'AAAAAA', 'the recently touched k1 survives')
eq(C.load('k3'), 'CCCCCC', 'k3 survives')
eq(C.load('k4'), 'DDDDDD', 'k4 survives')
C.flush()

local C2 = fresh({ MAX_ENTRIES = 10 })
eq(C2.load('k4'), 'DDDDDD', 'a new session reads the index and pack')
eq(C2.load('k2'), nil, 'evicted entries stay evicted across sessions')
eq(C2.count(), 3, 'entry count survives a reload')
C2.flush()

store = {}
eq(C.sweep and type(C.sweep), 'function', 'sweep is exposed')

local C3 = fresh({ MAX_ENTRIES = 100, MAX_BYTES = 12, COMPACT_MIN = 1, COMPACT_PCT = 1 })
check(C3.save('a', '12345'), 'save a')
check(C3.save('b', '67890'), 'save b')
check(C3.save('c', 'abcde'), 'save c triggers the byte cap')
eq(C3.load('a'), nil, 'the oldest entry is evicted by the byte cap')
eq(C3.load('b'), '67890', 'b survives the byte cap')
eq(C3.load('c'), 'abcde', 'c survives the byte cap')
eq(C3.count(), 2, 'two entries remain under the byte cap')
check(store['pack1.bin'] == nil, 'compaction drops the old pack file')
check(store['pack2.bin'] ~= nil, 'compaction writes the alternate pack file')
check(store['cpack.idx']:find('^CPK1 2 ', 1) ~= nil, 'the index points at the new pack')
check(C3.save('d', 'vw'), 'append after compaction')
eq(C3.load('b'), '67890', 'records survive compaction and later appends')
eq(C3.load('d'), 'vw', 'the entry appended after compaction is readable')

local C4 = fresh({ MAX_BYTES = 200000 })
local w = C4.writer('w1')
check(w:write('hello '), 'writer accepts chunks')
check(w:write('world'), 'writer accepts more chunks')
check(w:close(), 'writer closes')
eq(w.written, 11, 'writer reports the byte count')
eq(C4.load('w1'), 'hello world', 'streamed writer record is readable')
local w2 = C4.writer('w2')
w2:write('partial')
w2:abort()
eq(w2:close(), nil, 'an aborted writer cannot commit')
eq(C4.load('w2'), nil, 'aborted writer left no index entry')
local big = string.rep('0123456789', 7000)
check(C4.save('big', big), 'save a record larger than one read chunk')
eq(#C4.load('big'), #big, 'large record length preserved')
eq(C4.load('big'), big, 'large record bytes preserved')

store['feed1.tmp'] = 'x'
store['feed22.tmp'] = 'x'
store['cover.tmp'] = 'x'
store['o7.tmp'] = 'x'
store['s2.tmp'] = 'x'
store['k3.tmp'] = 'x'
store['search.tmp'] = 'x'
store['user.txt'] = 'keep'
local removed = C4.sweep()
eq(removed, 7, 'sweep removes stale temp files')
check(store['feed1.tmp'] == nil and store['s2.tmp'] == nil, 'temps are gone')
check(store['k3.tmp'] == nil and store['search.tmp'] == nil, 'cover and search temps are swept')
eq(store['user.txt'], 'keep', 'user files are untouched')
check(store['pack1.bin'] ~= nil or store['pack2.bin'] ~= nil, 'pack files are untouched by the sweep')

local legacy_store = { ['cover_old.png'] = 'x', ['cidx.txt'] = 'old', ['packx'] = 'y' }
S.ctx = {
  files = setmetatable({
    list = function(_)
      local out = {}
      for n in pairs(legacy_store) do
        out[#out + 1] = n
      end
      return out
    end,
    remove = function(_, n)
      legacy_store[n] = nil
      return true
    end,
  }, { __index = files }),
}
local C5 = fresh({})
C5.count()
check(legacy_store['cover_old.png'] == nil, 'legacy per-file covers are cleaned up')
check(legacy_store['cidx.txt'] == nil, 'the legacy index is cleaned up')
eq(legacy_store['packx'], 'y', 'unrelated files are kept')

local quota_store = { ['pack1.bin'] = 'xx', ['cpack.idx'] = 'CPK1 1 0\n', ['u1'] = 'a', ['u2'] = 'b' }
S.ctx = { files = files }
store = quota_store
files.list = function(_)
  local out = {}
  for n in pairs(store) do
    out[#out + 1] = n
  end
  table.sort(out)
  return out
end
local C6 = fresh({ MAX_TOTAL_FILES = 3, COMPACT_MIN = 1, COMPACT_PCT = 1 })
C6.save('q', 'hello')
eq(C6.count(), 0, 'the quota guard evicts cached covers when the folder is crowded')
check(store['pack1.bin'] == nil, 'quota compaction removes the emptied pack')
check(store['u1'] == 'a' and store['u2'] == 'b', 'unrelated files survive quota compaction')

local C7 = fresh({ MAX_BYTES = 1024 })
C7.save('clear1', 'data')
check(C7.count() == 1, 'entry before clear')
C7.clear()
eq(C7.count(), 0, 'clear drops all entries')
check(store['pack1.bin'] == nil and store['pack2.bin'] == nil, 'clear removes pack files')
check(store['cpack.idx'] == nil, 'clear removes the index')

local many = fresh({ MAX_ENTRIES = 2048, MAX_BYTES = 1000000, MAX_TOTAL_FILES = 480 })
for i = 1, 200 do
  assert(many.save(string.format('key%04d', i), string.format('%05d', i)))
end
eq(many.count(), 200, 'two hundred keys fit in the compact index')
eq(many.load('key0001'), '00001', 'first key lookup')
eq(many.load('key0100'), '00100', 'middle key lookup')
eq(many.load('key0200'), '00200', 'last key lookup')
eq(many.load('missing'), nil, 'missing key lookup')
many.flush()
local many2 = fresh({ MAX_ENTRIES = 2048, MAX_BYTES = 1000000 })
eq(many2.count(), 200, 'sorted flat index reloads')
eq(many2.load('key0150'), '00150', 'binary search works after reload')

store = {
  ['pack1.bin'] = 'xx',
  ['cpack.idx'] = 'CPK1 1 0\n',
  u1 = 'a',
  u2 = 'b',
  u3 = 'c',
  u4 = 'd',
}
local Cq = fresh({ MAX_TOTAL_FILES = 3, COMPACT_MIN = 1000, COMPACT_PCT = 1 })
check(Cq.save('keep', 'hello'), 'save while unrelated files already exceed the quota')
eq(Cq.count(), 1, 'the cache is not wiped when unrelated files own the quota overage')

store = {}
local Ct = fresh({ MAX_ENTRIES = 10 })
eq(Ct.touch('ghost', 4), nil, 'touching a missing key is refused')
eq(Ct.load('ghost'), nil, 'touching a missing key does not fabricate a record')

local Cr = fresh({ MAX_ENTRIES = 10, MAX_RECORD = 10 })
local rsaved, rerr = Cr.save('big', '12345678901')
eq(rsaved, nil, 'oversized record is refused')
eq(rerr, 'too_large', 'oversized record reports too_large')
eq(Cr.load('big'), nil, 'oversized record is not stored')
local rw = Cr.writer('big')
local rok, rwerr = rw:write('12345678901')
eq(rok, nil, 'oversized writer chunk is refused')
eq(rwerr, 'too_large', 'oversized writer reports too_large')

store = {}
local real_write = files.write
files.write = function()
  return nil, 'disk full'
end
local Cf = fresh({ MAX_ENTRIES = 10 })
local fsaved, ferr = Cf.save('fail', 'data')
eq(fsaved, nil, 'host write failure is not reported as success')
eq(ferr, 'write_failed', 'host write failure reports write_failed')
eq(Cf.count(), 0, 'failed write leaves no index entry')
files.write = real_write
