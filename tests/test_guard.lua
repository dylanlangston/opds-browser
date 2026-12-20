local Log = dofile('src/log.lua')
local Guard = dofile('src/guard.lua')

local files_store = {}
Log.init({
  files = {
    exists = function(self, n)
      return files_store[n] ~= nil
    end,
    size = function(self, n)
      return files_store[n] and #files_store[n] or 0
    end,
    write = function(self, n, d)
      files_store[n] = d
      return true
    end,
    append = function(self, n, d)
      files_store[n] = (files_store[n] or '') .. d
      return true
    end,
    remove = function(self, n)
      files_store[n] = nil
      return true
    end,
  },
  clock = {
    millis = function()
      return 1
    end,
  },
})
Log.set_level('info')

eq(
  Guard.run(function(a, b)
    return a + b
  end, 2, 3),
  5,
  'results pass through'
)

local ok, err = pcall(Guard.run, function()
  error('boom')
end)
eq(ok, false, 'the error is re-raised')
check(tostring(err):find('boom', 1, true) ~= nil, 'the original message survives')
check(tostring(err):find('test_guard', 1, true) ~= nil, 'the traceback is included')

local safe_ok = Guard.safe(function()
  return 7
end)
eq(safe_ok, 7, 'safe returns values')
local soft_ok, soft_res = pcall(Guard.safe, function()
  error('soft boom')
end)
eq(soft_ok, true, 'safe does not re-raise errors')
eq(soft_res, nil, 'safe returns nil on error')
