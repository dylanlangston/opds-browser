local peak = 0

local function sample(label)
  collectgarbage('collect')
  local now = collectgarbage('count')
  if now > peak then
    peak = now
  end
  print(string.format('%-36s %9.1f KB', label, now))
end

local file = arg[1] or 'build/index.min.lua'

sample('baseline')

local chunk = assert(loadfile(file))
sample('loaded ' .. file)
chunk = nil
collectgarbage('collect')
sample('released')

VENDOR = dofile('src/vendor/init.lua')
local XML = dofile('src/xml.lua')
local OPDS = dofile('src/opds.lua')
sample('modules')

local fh = assert(io.open('fixtures/gutenberg_search.opds', 'rb'))
local text = fh:read('a')
fh:close()
sample('feed text (' .. #text .. ' B)')

local feed = assert(OPDS.parse(text, 'https://www.gutenberg.org/ebooks/search.opds/'))
sample('feed parsed (' .. #feed.entries .. ' entries)')

local entry = text:match('<entry>.-</entry>') or ''
local many = '<feed><title>Big</title>' .. string.rep(entry, 100) .. '</feed>'
local big = assert(OPDS.parse(many, 'https://x.org/'))
sample('100 entries parsed (' .. #big.entries .. ')')

print(string.format('PEAK %9.1f KB', peak))
