-- Entropy bit reader for baseline JPEG.
-- 0xFF00 stuffing is handled while filling the reservoir. An 8-bit lookup
-- covers almost every Huffman code; the canonical walk handles longer ones.

local Bits = {}

local POW = {}
for i = 0, 32 do
  POW[i] = 2 ^ i
end
Bits.POW = POW

Bits.fast_table = function(t)
  local sym, len = {}, {}
  for l = 1, 8 do
    local code = t.first[l]
    for k = 0, t.counts[l] - 1 do
      local s = t.symbols[t.index[l] + k]
      local base = code * POW[8 - l]
      for pad = 0, POW[8 - l] - 1 do
        sym[base + pad] = s
        len[base + pad] = l
      end
      code = code + 1
    end
  end
  return sym, len
end

Bits.new = function(data, at)
  return setmetatable({ data = data, pos = at, buf = 0, count = 0 }, { __index = Bits })
end

Bits.fill = function(self)
  if self.count >= 8 then
    return
  end
  local b = self.data:byte(self.pos)
  if not b then
    return
  end
  local nextb = b == 0xFF and self.data:byte(self.pos + 1) or nil
  if b == 0xFF and nextb ~= 0 then
    return
  end
  self.pos = self.pos + (b == 0xFF and 2 or 1)
  self.buf = self.buf * 256 + b
  self.count = self.count + 8
end

Bits.read_bit = function(self)
  self:fill()
  if self.count == 0 then
    return 0
  end
  self.count = self.count - 1
  local mask = POW[self.count]
  if self.buf >= mask then
    self.buf = self.buf - mask
    return 1
  end
  return 0
end

Bits.receive = function(self, n)
  local v = 0
  for _ = 1, n do
    v = v * 2 + self:read_bit()
  end
  return v
end

Bits.drop = function(self, n)
  while n > 0 and self.count > 0 do
    local take = n < self.count and n or self.count
    self.count = self.count - take
    self.buf = self.buf % POW[self.count]
    n = n - take
  end
  if n > 0 then
    self:receive(n)
  end
end

Bits.slow = function(self, t)
  local code, l = 0, 0
  while l < 16 do
    code = code * 2 + self:read_bit()
    l = l + 1
    local off = code - t.first[l]
    if off >= 0 and off < t.counts[l] then
      return t.symbols[t.index[l] + off]
    end
  end
  return 0
end

Bits.symbol = function(self, sym, len, t)
  self:fill()
  local at = self.count >= 8 and math.floor(self.buf / POW[self.count - 8]) % 256
    or math.floor(self.buf * POW[8 - self.count]) % 256
  local l = len[at]
  if not l then
    return self:slow(t)
  end
  self.count = self.count > l and self.count - l or 0
  self.buf = self.buf % POW[self.count]
  return sym[at]
end

Bits.restart = function(self)
  self.buf, self.count = 0, 0
  local size = self.data.size and self.data:size() or #self.data
  while self.pos <= size do
    if self.data:byte(self.pos) == 0xFF then
      local n = self.data:byte(self.pos + 1)
      if n and n >= 0xD0 and n <= 0xD7 then
        self.pos = self.pos + 2
        return
      end
    end
    self.pos = self.pos + 1
  end
end

return Bits
