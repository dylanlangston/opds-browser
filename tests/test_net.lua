local Net = dofile('src/net.lua')

local function host(response)
  local seen
  local ctx = {
    base64 = {
      encode = function(self, s)
        return 'B64(' .. s .. ')'
      end,
    },
    net = {
      request = function(self, opts, fn)
        seen = opts
        fn(ctx, response)
      end,
    },
  }
  return ctx, function()
    return seen
  end
end

local function fetch(ctx, url, opts)
  local body, err, headers
  Net.get(ctx, url, opts, function(b, e, h)
    body, err, headers = b, e, h
  end)
  return body, err, headers
end

local ctx, sent = host({ status = 200, body = '<feed/>', headers = {} })
local body, err = fetch(ctx, 'https://x.org/opds/', { user = 'u', pass = 'p' })
eq(body, '<feed/>', 'body returned')
eq(err, nil, 'no error')
local o = sent()
eq(o.url, 'https://x.org/opds/', 'url passed')
eq(o.headers['Authorization'], 'Basic B64(u:p)', 'basic auth header')
check(o.headers['Accept']:find('atom', 1, true) ~= nil, 'opds accept header')
check(o.timeout_ms and o.timeout_ms > 0, 'timeout set')

local ctx2, sent2 = host({ status = 200, body = 'x' })
fetch(ctx2, 'https://x.org/')
eq(sent2().headers['Authorization'], nil, 'no auth without a user')

local ctx3 = host({ status = 401, body = '' })
local b3, e3 = fetch(ctx3, 'https://x.org/')
eq(b3, nil, '401 body dropped')
eq(e3, 'auth', '401 is auth')

local ctx3b = host({ status = 403, body = '' })
eq(select(2, fetch(ctx3b, 'https://x.org/')), 'auth', '403 is auth')

local ctx4 = host({ status = 500, body = 'boom' })
local b4, e4 = fetch(ctx4, 'https://x.org/')
eq(b4, nil, '500 body dropped')
eq(e4, 'http_500', 'status code kept')

local ctx5 = host(nil)
local b5, e5 = fetch(ctx5, 'https://x.org/')
eq(b5, nil, 'no body on failure')
eq(e5, 'network', 'network error')

local blob = '\0\1\2\255'
local ctx6 = host({ status = 200, body = blob })
eq(fetch(ctx6, 'https://x.org/f.epub'), blob, 'binary body')

local ctx7, sent7 = host({ status = 206, body = 'part', headers = { ['content-range'] = 'bytes 0-3/10' } })
local b7, e7, h7 = fetch(ctx7, 'https://x.org/f', { headers = { Range = 'bytes=0-3' } })
eq(b7, 'part', 'part body')
eq(sent7().headers.Range, 'bytes=0-3', 'custom header forwarded')
eq(h7['content-range'], 'bytes 0-3/10', 'response headers returned')

local ctx8 = {
  base64 = {
    encode = function(self, s)
      return s
    end,
  },
  net = {
    request = function(self, opts, fn)
      error('boom')
    end,
  },
}
local b8, e8 = fetch(ctx8, 'https://x.org/')
eq(b8, nil, 'no body when the transport fails')
eq(e8, 'network', 'transport failure is a network error')

local ctx9 = host({ status = 200, body = 'x' })
local ok9 = pcall(function()
  Net.get(ctx9, 'https://x.org/', {}, function()
    error('app bug')
  end)
end)
eq(ok9, false, 'callback errors propagate')

local content = string.rep('ab', 100000)
local reads = {}
local ctx13 = host({ status = 200, headers = {} })
ctx13.files = {
  size = function()
    return #content
  end,
  read = function(self, name, offset, len)
    reads[#reads + 1] = { offset, len }
    offset = offset or 0
    len = math.min(len or 65536, 65536)
    return content:sub(offset + 1, offset + len)
  end,
  remove = function() end,
}
eq(
  fetch(ctx13, 'https://x.org/f', { save = { to = 'files', name = 'f.tmp' } }),
  content,
  'saved file read in full'
)
check(#reads > 1, 'saved file read in chunks')
check(reads[1][2] <= 65536, 'each read is bounded')

local removed = false
ctx13.files.remove = function()
  removed = true
end
local kept
Net.get(
  ctx13,
  'https://x.org/f',
  { save = { to = 'files', name = 'f.tmp', keep = true } },
  function(_, _, _, n)
    kept = n
  end
)
eq(kept, #content, 'a kept file reports its size')
eq(removed, false, 'a kept file is not removed')
