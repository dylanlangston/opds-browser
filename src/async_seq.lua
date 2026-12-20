-- F#-style async sequence combinators over pull producers (a function that
-- returns the next item or nil). Consumers call Async.checkpoint so long
-- pipelines yield to the scheduler and cancel cleanly.
local Async = dofile('src/async.lua')

local AsyncSeq = {}

AsyncSeq.of_array = function(items)
  local i = 0
  return function()
    i = i + 1
    return items[i]
  end
end

AsyncSeq.range = function(first, last)
  local i = first - 1
  return function()
    i = i + 1
    if i <= last then
      return i
    end
  end
end

local cancelled = function(opts)
  return opts and opts.token and opts.token.cancelled
end

AsyncSeq.map = function(src, f)
  return function()
    local item = src()
    if item == nil then
      return nil
    end
    return f(item)
  end
end

AsyncSeq.filter = function(src, pred)
  return function()
    while true do
      local item = src()
      if item == nil then
        return nil
      end
      if pred(item) then
        return item
      end
    end
  end
end

AsyncSeq.choose = function(src, chooser)
  return function()
    while true do
      local item = src()
      if item == nil then
        return nil
      end
      local out = chooser(item)
      if out ~= nil then
        return out
      end
    end
  end
end

AsyncSeq.take = function(src, count)
  local i = 0
  return function()
    if i >= count then
      return nil
    end
    i = i + 1
    return src()
  end
end

AsyncSeq.takeWhile = function(src, pred)
  local done = false
  return function()
    if done then
      return nil
    end
    local item = src()
    if item == nil or not pred(item) then
      done = true
      return nil
    end
    return item
  end
end

AsyncSeq.chunkBytes = function(src, size)
  local buf = ''
  return function()
    while #buf < size do
      local item = src()
      if item == nil then
        break
      end
      buf = buf .. item
    end
    if buf == '' then
      return nil
    end
    local out = buf:sub(1, size)
    buf = buf:sub(size + 1)
    return out
  end
end

AsyncSeq.fold = function(src, acc, f, opts)
  while true do
    if cancelled(opts) then
      return nil, 'cancelled'
    end
    Async.checkpoint()
    local item = src()
    if item == nil then
      return acc
    end
    acc = f(acc, item)
  end
end

AsyncSeq.iter = function(src, f, opts)
  local i = 0
  while true do
    if cancelled(opts) then
      return nil, 'cancelled'
    end
    Async.checkpoint()
    local item = src()
    if item == nil then
      return i
    end
    i = i + 1
    if f(item, i) == false then
      return i
    end
  end
end

AsyncSeq.collect = function(src, opts)
  return AsyncSeq.fold(src, {}, function(parts, item)
    parts[#parts + 1] = item
    return parts
  end, opts)
end

AsyncSeq.to_writer = function(src, writer, opts)
  local total = 0
  while true do
    if cancelled(opts) then
      return nil, 'cancelled'
    end
    Async.checkpoint()
    local item = src()
    if item == nil then
      break
    end
    if not writer:write(item) then
      return nil, 'write_failed'
    end
    total = total + #item
  end
  if not writer:close() then
    return nil, 'write_failed'
  end
  return total
end

AsyncSeq.pipe = function(value, ...)
  for i = 1, select('#', ...) do
    value = (select(i, ...))(value)
  end
  return value
end

return AsyncSeq
