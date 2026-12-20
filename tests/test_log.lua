local Log = dofile('src/log.lua')

local files_store = {}
local files = {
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
}
Log.init({ files = files, clock = {
  millis = function()
    return 42
  end,
} })

Log.set_level('off')
Log.info('app', 'hidden')
eq(#Log.lines(), 0, 'off logs nothing')
eq(files_store[Log.FILE], nil, 'off writes nothing')

Log.set_level('info')
Log.info('app', 'hello')
eq(#Log.lines(), 1, 'info is kept')
check(
  Log.lines()[1]:find('INFO', 1, true) ~= nil and Log.lines()[1]:find('app: hello', 1, true) ~= nil,
  'line has level and tag'
)
eq(files_store[Log.FILE], nil, 'lines are batched, not written one by one')

Log.debug('app', 'detail')
eq(#Log.lines(), 1, 'debug hidden at info')

Log.set_level('debug')
Log.debug('app', 'detail')
eq(#Log.lines(), 2, 'debug kept at debug')
for i = 1, Log.FLUSH_LINES do
  Log.info('batch', 'line ' .. i)
end
check(files_store[Log.FILE] ~= nil, 'a batch reaches the file')
check(files_store[Log.FILE]:find('hello', 1, true) ~= nil, 'the batch starts with the oldest line')
check(files_store[Log.FILE]:find('detail', 1, true) ~= nil, 'debug line is in the batch')

eq(Log.FILE, 'opds.log', 'log file name fits 8.3 FAT')
eq(Log.export(), Log.FILE, 'export returns the file name')
check(files_store[Log.FILE]:find('hello', 1, true) ~= nil, 'export contains the lines')
Log.info('pend', 'one')
Log.export()
Log.flush()
local count = 0
for _ in files_store[Log.FILE]:gmatch('pend: one') do
  count = count + 1
end
eq(count, 1, 'export clears pending lines so later flushes do not duplicate them')

for i = 1, Log.MAX_LINES + 10 do
  Log.info('loop', 'line ' .. i)
end
eq(#Log.lines(), Log.MAX_LINES, 'ring buffer capped')
check(Log.lines()[#Log.lines()]:find('line 410', 1, true) ~= nil, 'newest line kept')

Log.clear()
eq(#Log.lines(), 0, 'clear empties the buffer')
eq(files_store[Log.FILE], nil, 'clear removes the file')
