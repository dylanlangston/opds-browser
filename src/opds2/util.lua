local Util = {}

Util.MAX_FIELD = 16384
Util.MAX_SUMMARY = 65536

Util.get = function(t, key, null)
  if type(t) ~= 'table' or t == null then
    return nil
  end
  local value = t[key]
  if value == nil or value == null then
    return nil
  end
  return value
end

Util.has = function(t, key, null)
  if type(t) ~= 'table' or t == null then
    return false
  end
  local value = t[key]
  return value ~= nil and value ~= null
end

Util.object = function(value, null)
  if type(value) ~= 'table' or value == null then
    return nil
  end
  return value
end

Util.array = function(value, null)
  if type(value) ~= 'table' or value == null then
    return {}
  end
  return value
end

Util.trim = function(value)
  if type(value) ~= 'string' then
    return ''
  end
  return (value:match('^%s*(.-)%s*$')) or ''
end

Util.clip = function(value, limit)
  if type(value) ~= 'string' then
    return ''
  end
  if limit and #value > limit then
    return value:sub(1, limit)
  end
  return value
end

Util.string = function(value, null, limit)
  if type(value) ~= 'string' or value == null then
    return nil
  end
  return Util.clip(value, limit)
end

Util.scalar = function(value, null)
  if type(value) == 'string' then
    return Util.clip(value, Util.MAX_FIELD)
  end
  if type(value) == 'number' then
    return tostring(value)
  end
  if value == nil or value == null then
    return nil
  end
  return nil
end

Util.number = function(value, null)
  if type(value) == 'number' then
    if value ~= value or value == math.huge or value == -math.huge then
      return nil
    end
    return value
  end
  if type(value) == 'string' and value ~= null then
    local n = tonumber(value)
    if n and n == n and n ~= math.huge and n ~= -math.huge then
      return n
    end
  end
  return nil
end

Util.boolean = function(value)
  return value == true
end

return Util
