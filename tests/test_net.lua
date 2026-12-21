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
check(o.headers['Accept']:find('application/opds+json', 1, true) ~= nil, 'opds2 json accept header')
check(
  o.headers['Accept']:find('application/opds-publication+json', 1, true) ~= nil,
  'opds2 publication accept'
)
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

local retry_timers, retry_seen = {}, 0
local retry_ctx = {
  after = function(_, ms, fn)
    retry_timers[#retry_timers + 1] = { ms = ms, fn = fn }
  end,
  net = {
    request = function(self, opts, fn)
      retry_seen = retry_seen + 1
      if retry_seen <= 2 then
        return nil, 'busy'
      end
      fn(retry_ctx, { ok = true, status = 200, body = 'ready', headers = {}, bytes = 5 })
      return { cancel = function() end }
    end,
  },
}
local retry_body, retry_err
Net.get(retry_ctx, 'https://x.org/', {}, function(b, e)
  retry_body, retry_err = b, e
end)
eq(retry_body, nil, 'busy schedules a retry instead of failing')
eq(#retry_timers, 1, 'one retry is scheduled')
while #retry_timers > 0 do
  local t = table.remove(retry_timers, 1)
  check(t.ms > 0, 'retry delay is positive')
  t.fn()
end
eq(retry_body, 'ready', 'a busy transport recovers')
eq(retry_err, nil, 'no error after retrying')
eq(retry_seen, 3, 'two busy answers then success')

local failed_err
local fail_ctx = host({ ok = false, err = 'timeout', status = nil, headers = {} })
Net.get(fail_ctx, 'https://x.org/', {}, function(_, e)
  failed_err = e
end)
eq(failed_err, 'network', 'a failed transport response reports network')

local limit_err
local limit_ctx = host({ ok = true, err = 'limit_exceeded', status = 200, body = 'x', headers = {} })
Net.get(limit_ctx, 'https://x.org/', {}, function(_, e)
  limit_err = e
end)
eq(limit_err, 'too_large', 'a truncated body reports too_large')

local save_ctx = {
  files = {
    size = function()
      return 4
    end,
    read = function(_, _, at, len)
      return ('data'):sub(at + 1, at + len)
    end,
    remove = function() end,
  },
  net = {
    request = function(self, opts, fn)
      fn(save_ctx, {
        ok = true,
        status = 200,
        headers = {},
        bytes = 4,
        saved = false,
        err = nil,
      })
      return { cancel = function() end }
    end,
  },
}
local save_err
Net.get(save_ctx, 'https://x.org/', { save = { to = 'files', name = 'x' } }, function(_, e)
  save_err = e
end)
eq(save_err, 'io_error', 'an unsaved response is not read from a stale file')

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
