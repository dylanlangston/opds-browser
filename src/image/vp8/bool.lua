local Bool = {}

Bool.new = function(data, at, len)
  local self = setmetatable({
    data = data,
    pos = at,
    stop = at + (len or ((data.size and data:size() or #data) - at + 1)),
    range = 255,
    value = 0,
    count = 0,
  }, { __index = Bool })
  if self.stop - at >= 2 then
    self.value = data:byte(at) * 256 + data:byte(at + 1)
    self.pos = at + 2
  else
    self.pos = self.stop
  end
  return self
end

Bool.get = function(self, prob)
  local split = 1 + math.floor((self.range - 1) * prob / 256)
  local big = split * 256
  local bit
  if self.value >= big then
    bit = 1
    self.range = self.range - split
    self.value = self.value - big
  else
    bit = 0
    self.range = split
  end
  while self.range < 128 do
    self.value = self.value * 2
    self.range = self.range * 2
    local count = self.count + 1
    if count == 8 then
      count = 0
      if self.pos < self.stop then
        self.value = self.value + self.data:byte(self.pos)
        self.pos = self.pos + 1
      end
    end
    self.count = count
  end
  return bit
end

Bool.bit = function(self)
  return self:get(128)
end

Bool.uint = function(self, bits)
  local z = 0
  for _ = 1, bits do
    z = z * 2 + self:bit()
  end
  return z
end

Bool.int = function(self, bits)
  local z = self:uint(bits)
  return self:bit() == 1 and -z or z
end

Bool.maybe_int = function(self, bits)
  return self:bit() == 1 and self:int(bits) or 0
end

Bool.tree = function(self, tree, probs)
  local i = 0
  repeat
    i = tree[i + 1 + self:get(probs[math.floor(i / 2) + 1])]
  until i <= 0
  return -i
end

return Bool
