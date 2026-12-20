-- Append-only two-pack record store with a compact LRU index.
-- The host file API has no random write or truncate, so records are appended
-- to one pack file and the index maps keys to (offset, length) in flat arrays.
-- Compaction streams live records into the other pack, writes the index, then
-- removes the old pack.
local Async = dofile('src/async.lua')
local Stream = dofile('src/stream.lua')

local PackStore = {}
local Store = {}
Store.__index = Store

local function chunked_write(files, name, data)
  local at, fresh = 1, true
  if #data == 0 then
    local ok, res = pcall(function()
      return files:write(name, '')
    end)
    return ok and res ~= false and res ~= nil
  end
  while at <= #data do
    local part = data:sub(at, math.min(#data, at + 32767))
    local ok, res = pcall(function()
      if fresh then
        return files:write(name, part)
      end
      return files:append(name, part)
    end)
    if not ok or res == false or res == nil then
      return false
    end
    fresh = false
    at = at + #part
  end
  return true
end

local function read_range(ctx, name, offset, len)
  local files = ctx.files
  local parts, at = {}, 0
  while at < len do
    Async.checkpoint()
    local ok, data = pcall(function()
      return files:read(name, offset + at, math.min(Stream.CHUNK, len - at))
    end)
    if not ok or type(data) ~= 'string' or data == '' then
      break
    end
    parts[#parts + 1] = data
    at = at + #data
  end
  return table.concat(parts)
end

local function read_text(ctx, name)
  local files = ctx.files
  local size = 0
  pcall(function()
    size = tonumber(files:size(name) or 0)
  end)
  if size <= 0 then
    return nil
  end
  local parts, at = {}, 0
  while at < size do
    Async.checkpoint()
    local ok, data = pcall(function()
      return files:read(name, at, math.min(Stream.CHUNK, size - at))
    end)
    if not ok or type(data) ~= 'string' or data == '' then
      break
    end
    parts[#parts + 1] = data
    at = at + #data
  end
  return table.concat(parts)
end

local function lower_bound(keys, key)
  local lo, hi = 1, #keys
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local k = keys[mid]
    if k == key then
      return mid, true
    elseif k < key then
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return lo, false
end

local function parse_index(text)
  if not text then
    return nil
  end
  local nl = text:find('\n', 1, true)
  local head = nl and text:sub(1, nl - 1) or text
  local g, s = head:match('^CPK1 (%d+) (%d+)$')
  if not g then
    return nil
  end
  local active, stamp = tonumber(g), tonumber(s)
  if active ~= 1 and active ~= 2 then
    return nil
  end
  local keys, offsets, lengths, stamps = {}, {}, {}, {}
  local prev
  for line in nl and text:sub(nl + 1):gmatch('[^\n]+') or '' do
    local key, off, len, st = line:match('^(%S+) (%d+) (%d+) (%d+)$')
    if not key then
      return nil
    end
    if prev and key <= prev then
      return nil
    end
    prev = key
    off, len, st = tonumber(off), tonumber(len), tonumber(st)
    keys[#keys + 1] = key
    offsets[#offsets + 1] = off
    lengths[#lengths + 1] = len
    stamps[#stamps + 1] = st
    if st > stamp then
      stamp = st
    end
  end
  return { active = active, stamp = stamp, keys = keys, offsets = offsets, lengths = lengths, stamps = stamps }
end

PackStore.new = function(ctx, opts)
  local self = setmetatable({}, Store)
  self.ctx = ctx
  self.packs = opts.packs
  self.index_name = opts.index
  self.max_entries = opts.max_entries or 2048
  self.max_bytes = opts.max_bytes or 32 * 1024 * 1024
  self.max_total_files = opts.max_total_files or 480
  self.max_total_bytes = opts.max_total_bytes or 120 * 1024 * 1024
  self.compact_min = opts.compact_min or 262144
  self.compact_pct = opts.compact_pct or 40
  self.max_record = opts.max_record or 1048576
  self.index = nil
  self.dirty = false
  return self
end

function Store:file_size(name)
  local n = 0
  pcall(function()
    n = tonumber(self.ctx.files:size(name) or 0)
  end)
  return n
end

function Store:pack_name(gen)
  return self.packs[gen or self.index.active]
end

function Store:ensure()
  if self.index then
    return
  end
  local files = self.ctx.files
  local parsed = parse_index(read_text(self.ctx, self.index_name))
  if not parsed then
    pcall(function()
      files:remove(self.packs[1])
      files:remove(self.packs[2])
      files:remove(self.index_name)
    end)
    self.index = {
      active = 1,
      stamp = 0,
      keys = {},
      offsets = {},
      lengths = {},
      stamps = {},
    }
  else
    self.index = parsed
  end
  self.dirty = false
  local other = 3 - self.index.active
  if self:file_size(self.packs[other]) > 0 then
    pcall(function()
      files:remove(self.packs[other])
    end)
  end
end

function Store:put(key, offset, length, stamp)
  local idx = self.index
  local pos, found = lower_bound(idx.keys, key)
  if found then
    idx.offsets[pos], idx.lengths[pos], idx.stamps[pos] = offset, length, stamp
  else
    table.insert(idx.keys, pos, key)
    table.insert(idx.offsets, pos, offset)
    table.insert(idx.lengths, pos, length)
    table.insert(idx.stamps, pos, stamp)
  end
end

function Store:find(key)
  local pos, found = lower_bound(self.index.keys, key)
  if found then
    return pos
  end
end

function Store:write_index()
  local idx = self.index
  local lines = { 'CPK1 ' .. idx.active .. ' ' .. idx.stamp }
  for i = 1, #idx.keys do
    lines[#lines + 1] = idx.keys[i] .. ' ' .. idx.offsets[i] .. ' ' .. idx.lengths[i] .. ' ' .. idx.stamps[i]
  end
  if chunked_write(self.ctx.files, self.index_name, table.concat(lines, '\n') .. '\n') then
    self.dirty = false
    return true
  end
  return false
end

function Store:flush()
  if self.dirty then
    return self:write_index()
  end
  return true
end

function Store:touch(key, size)
  self:ensure()
  local pos = self:find(key)
  if not pos then
    return nil
  end
  self.index.stamp = self.index.stamp + 1
  self.index.stamps[pos] = self.index.stamp
  if size then
    self.index.lengths[pos] = size
  end
  self.dirty = true
  return true
end

local function open_append(store, gen)
  local files = store.ctx.files
  local pack = store:pack_name(gen)
  local size = store:file_size(pack)
  local w = {
    pack = pack,
    offset = size,
    written = 0,
    parts = {},
    len = 0,
    chunk = Stream.CHUNK,
    fresh = size == 0,
  }
  function w.flush(me)
    if me.len == 0 then
      return true
    end
    local data = table.concat(me.parts)
    me.parts, me.len = {}, 0
    local ok, res
    if me.fresh then
      ok, res = pcall(function()
        return files:write(me.pack, data)
      end)
    else
      ok, res = pcall(function()
        return files:append(me.pack, data)
      end)
    end
    if not ok or res == false or res == nil then
      return nil, 'write_failed'
    end
    me.fresh = false
    me.written = me.written + #data
    return true
  end
  function w.write(me, data)
    if type(data) ~= 'string' or data == '' then
      return true
    end
    me.parts[#me.parts + 1] = data
    me.len = me.len + #data
    if me.len >= me.chunk then
      return me:flush()
    end
    return true
  end
  function w.close(me)
    return me:flush()
  end
  return w
end

local function commit(self, key, writer)
  self:ensure()
  self.index.stamp = self.index.stamp + 1
  self:put(key, writer.offset, writer.written, self.index.stamp)
  self.dirty = true
end

function Store:save(key, data)
  self:ensure()
  if #data > self.max_record then
    return nil, 'too_large'
  end
  local w = open_append(self)
  local at = 1
  while at <= #data do
    local part = data:sub(at, math.min(#data, at + Stream.CHUNK - 1))
    local ok, err = w:write(part)
    if not ok then
      return nil, err
    end
    at = at + #part
  end
  local ok, err = w:close()
  if not ok then
    return nil, err
  end
  commit(self, key, w)
  self:prune()
  return true
end

function Store:writer(key)
  self:ensure()
  local owner = self
  local w = open_append(owner)
  local api = { written = 0, aborted = false }
  function api.write(me, data)
    if me.aborted then
      return nil, 'cancelled'
    end
    if type(data) == 'string' and w.written + w.len + #data > owner.max_record then
      return nil, 'too_large'
    end
    local ok, err = w:write(data)
    me.written = w.written
    return ok, err
  end
  function api.close(me)
    if me.aborted then
      return nil, 'cancelled'
    end
    local ok, err = w:close()
    me.written = w.written
    if not ok then
      return nil, err
    end
    commit(owner, key, w)
    return true
  end
  function api.abort(me)
    me.aborted = true
    return true
  end
  return api
end

function Store:load(key)
  self:ensure()
  local idx = self.index
  local pos = self:find(key)
  if not pos then
    return nil
  end
  local length = idx.lengths[pos]
  if length < 1 or length > self.max_record then
    table.remove(idx.keys, pos)
    table.remove(idx.offsets, pos)
    table.remove(idx.lengths, pos)
    table.remove(idx.stamps, pos)
    self.dirty = true
    return nil
  end
  local data = read_range(self.ctx, self:pack_name(), idx.offsets[pos], length)
  if #data ~= length or data == '' then
    table.remove(idx.keys, pos)
    table.remove(idx.offsets, pos)
    table.remove(idx.lengths, pos)
    table.remove(idx.stamps, pos)
    self.dirty = true
    return nil
  end
  self:touch(key, #data)
  return data
end

function Store:totals(own)
  local ok, list = pcall(function()
    return self.ctx.files:list()
  end)
  local files, bytes, own_files, own_bytes = 0, 0, 0, 0
  if ok and type(list) == 'table' then
    for _, entry in ipairs(list) do
      local n = type(entry) == 'table' and entry.name or entry
      if type(n) == 'string' then
        local size = self:file_size(n)
        files = files + 1
        bytes = bytes + size
        if own and own[n] then
          own_files = own_files + 1
          own_bytes = own_bytes + size
        end
      end
    end
  end
  return files, bytes, own_files, own_bytes
end

function Store:stats()
  local idx = self.index
  local live = 0
  for i = 1, #idx.lengths do
    live = live + idx.lengths[i]
  end
  local size = self:file_size(self:pack_name())
  return live, size, math.max(0, size - live)
end

function Store:compact()
  local idx = self.index
  local old_gen = idx.active
  local new_gen = 3 - old_gen
  local old_pack, new_pack = self.packs[old_gen], self.packs[new_gen]
  pcall(function()
    self.ctx.files:remove(new_pack)
  end)
  local w = open_append(self, new_gen)
  local keys, offsets, lengths, stamps = {}, {}, {}, {}
  for i = 1, #idx.keys do
    Async.checkpoint()
    local data = read_range(self.ctx, old_pack, idx.offsets[i], idx.lengths[i])
    if #data == idx.lengths[i] and #data > 0 then
      local start_off = w.offset + w.written + w.len
      local at = 1
      local ok = true
      while at <= #data do
        local part = data:sub(at, math.min(#data, at + Stream.CHUNK - 1))
        ok = w:write(part)
        if not ok then
          break
        end
        at = at + #part
      end
      if ok and w:flush() then
        keys[#keys + 1] = idx.keys[i]
        offsets[#offsets + 1] = start_off
        lengths[#lengths + 1] = #data
        stamps[#stamps + 1] = idx.stamps[i]
      end
    end
  end
  if not w:close() then
    pcall(function()
      self.ctx.files:remove(new_pack)
    end)
    return false
  end
  self.index = {
    active = new_gen,
    stamp = idx.stamp,
    keys = keys,
    offsets = offsets,
    lengths = lengths,
    stamps = stamps,
  }
  self.dirty = true
  if not self:flush() then
    return false
  end
  pcall(function()
    self.ctx.files:remove(old_pack)
  end)
  return true
end

function Store:prune()
  self:ensure()
  local idx = self.index
  local n = #idx.keys
  local live = 0
  for i = 1, n do
    live = live + idx.lengths[i]
  end
  local own = { [self.packs[1]] = true, [self.packs[2]] = true, [self.index_name] = true }
  local total_files, total_bytes, own_files, own_bytes = self:totals(own)
  local other_files = total_files - own_files
  local other_bytes = total_bytes - own_bytes
  local index_size = self:file_size(self.index_name)
  local index_reserve = math.max(index_size, 64 + n * 24)
  local file_budget = self.max_total_files - other_files
  local byte_budget = self.max_total_bytes - other_bytes
  local quota_possible = file_budget >= 1 and byte_budget >= index_reserve
  local quota_evicted = false
  local function quota_over(remaining, live_bytes)
    if not quota_possible then
      return false
    end
    if file_budget < 1 + (live_bytes > 0 and 1 or 0) then
      return true
    end
    return byte_budget < index_reserve + live_bytes
  end
  if n > 0 then
    local order = {}
    for i = 1, n do
      order[i] = i
    end
    table.sort(order, function(a, b)
      return idx.stamps[a] < idx.stamps[b]
    end)
    local removed, remaining = {}, n
    for oi = 1, n do
      local pos = order[oi]
      local over_quota = quota_over(remaining, live)
      if not (remaining > self.max_entries or live > self.max_bytes or over_quota) then
        break
      end
      removed[pos] = true
      remaining = remaining - 1
      live = live - idx.lengths[pos]
      if over_quota then
        quota_evicted = true
      end
      self.dirty = true
    end
    if self.dirty then
      local keys, offsets, lengths, stamps = {}, {}, {}, {}
      for i = 1, n do
        if not removed[i] then
          keys[#keys + 1] = idx.keys[i]
          offsets[#offsets + 1] = idx.offsets[i]
          lengths[#lengths + 1] = idx.lengths[i]
          stamps[#stamps + 1] = idx.stamps[i]
        end
      end
      idx.keys, idx.offsets, idx.lengths, idx.stamps = keys, offsets, lengths, stamps
    end
  end
  local size = self:file_size(self:pack_name())
  local dead = math.max(0, size - live)
  local threshold = math.max(self.compact_min, math.floor(size * self.compact_pct / 100))
  local quota_compact = quota_possible
    and (quota_evicted or file_budget < 1 + (size > 0 and 1 or 0) or byte_budget < index_reserve + size)
  if (#idx.keys == 0 and size > 0) or dead >= threshold or size > self.max_bytes * 2 or quota_compact then
    if not self:compact() then
      self:flush()
    end
  elseif self.dirty then
    self:flush()
  end
end

function Store:count()
  self:ensure()
  return #self.index.keys
end

function Store:clear()
  self:ensure()
  local files = self.ctx.files
  pcall(function()
    files:remove(self.packs[1])
    files:remove(self.packs[2])
    files:remove(self.index_name)
  end)
  self.index = {
    active = 1,
    stamp = 0,
    keys = {},
    offsets = {},
    lengths = {},
    stamps = {},
  }
  self.dirty = false
end

return PackStore
