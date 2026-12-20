local AsyncSeq = dofile('src/async_seq.lua')

local src = AsyncSeq.of_array({ 1, 2, 3, 4, 5 })
local mapped = AsyncSeq.map(src, function(x)
  return x * 2
end)
eq(
  AsyncSeq.fold(mapped, 0, function(acc, x)
    return acc + x
  end),
  30,
  'map then fold'
)

local evens = AsyncSeq.filter(AsyncSeq.range(1, 10), function(x)
  return x % 2 == 0
end)
local got = {}
AsyncSeq.iter(evens, function(x)
  got[#got + 1] = x
end)
eq(table.concat(got, ','), '2,4,6,8,10', 'range filter iter')

local chosen = AsyncSeq.choose(AsyncSeq.range(1, 6), function(x)
  if x % 3 == 0 then
    return x * 10
  end
end)
eq(
  AsyncSeq.fold(chosen, 0, function(acc, x)
    return acc + x
  end),
  90,
  'choose keeps only mapped values'
)

local first3 = AsyncSeq.take(AsyncSeq.range(1, 100), 3)
eq(#assert(AsyncSeq.collect(first3)), 3, 'take stops at three')

local below = AsyncSeq.takeWhile(AsyncSeq.range(1, 100), function(x)
  return x < 4
end)
eq(#assert(AsyncSeq.collect(below)), 3, 'takeWhile stops at the predicate')

local chunks = AsyncSeq.chunkBytes(AsyncSeq.of_array({ 'ab', 'cd', 'ef', 'gh' }), 5)
local out = {}
for chunk in chunks do
  out[#out + 1] = chunk
end
eq(table.concat(out, '|'), 'abcde|fgh', 'chunkBytes groups by byte size')

local writer = {
  parts = {},
  written = 0,
  write = function(self, data)
    self.parts[#self.parts + 1] = data
    self.written = self.written + #data
    return true
  end,
  close = function(self)
    self.closed = true
    return true
  end,
}
local n = AsyncSeq.to_writer(AsyncSeq.of_array({ 'one', 'two' }), writer)
eq(n, 6, 'to_writer reports bytes')
eq(table.concat(writer.parts), 'onetwo', 'to_writer writes every item')
check(writer.closed, 'to_writer closes the writer')

local doubled = AsyncSeq.pipe(AsyncSeq.of_array({ 1, 2, 3 }), function(s)
  return AsyncSeq.map(s, function(x)
    return x * 2
  end)
end)
eq(#assert(AsyncSeq.collect(doubled)), 3, 'pipe composes stages')

local token = { cancelled = true }
local cancelled_acc, cancelled_err = AsyncSeq.fold(AsyncSeq.of_array({ 1, 2, 3 }), 0, function(acc, x)
  return acc + x
end, { token = token })
eq(cancelled_acc, nil, 'a cancelled fold returns nil')
eq(cancelled_err, 'cancelled', 'and says cancelled')

local count = AsyncSeq.iter(AsyncSeq.range(1, 100), function(x, i)
  if i == 2 then
    return false
  end
end)
eq(count, 2, 'iter stops when the callback returns false')
local stop_token = { cancelled = false }
local cancel_count, cancel_err = AsyncSeq.iter(AsyncSeq.range(1, 100), function(x, i)
  if i == 2 then
    stop_token.cancelled = true
  end
end, { token = stop_token })
eq(cancel_count, nil, 'iter returns nil when cancelled during a callback')
eq(cancel_err, 'cancelled', 'iter reports cancellation')
