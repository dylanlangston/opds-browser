local Reader = {}

Reader.CHUNK = 65536

Reader.new = function(backend, name)
  local ok, size = pcall(function()
    return tonumber(backend:size(name) or 0)
  end)
  if not ok then
    return nil
  end
  return setmetatable({ backend = backend, name = name, size = size, at = 0 }, { __index = Reader })
end

Reader.seek = function(self, at)
  self.at = math.max(0, math.min(tonumber(at) or 0, self.size))
  return self
end

Reader.read = function(self, len)
  len = math.min(tonumber(len) or Reader.CHUNK, Reader.CHUNK)
  if self.at >= self.size or len < 1 then
    return nil
  end
  local ok, data = pcall(function()
    return self.backend:read(self.name, self.at, len)
  end)
  if not ok or type(data) ~= 'string' or data == '' then
    return nil
  end
  self.at = self.at + #data
  return data
end

Reader.range = function(self, first, last)
  self:seek(first)
  local stop = math.min(tonumber(last) or self.size, self.size)
  local parts = {}
  while self.at < stop do
    local data = self:read(stop - self.at)
    if not data then
      break
    end
    parts[#parts + 1] = data
  end
  return table.concat(parts)
end

return Reader
