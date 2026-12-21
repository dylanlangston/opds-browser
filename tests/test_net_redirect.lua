local Net = dofile('src/net.lua')

local multi = function(routes)
  local seen = {}
  local mctx = {
    base64 = {
      encode = function(self, s)
        return s
      end,
    },
    net = {
      request = function(self, opts, fn)
        seen[#seen + 1] = { url = opts.url, headers = { Authorization = opts.headers.Authorization } }
        fn(mctx, routes[opts.url] or { status = 404, headers = {} })
      end,
    },
  }
  return mctx, seen
end

local fetch = function(ctx, url, opts)
  local body, err
  Net.get(ctx, url, opts, function(b, e)
    body, err = b, e
  end)
  return body, err
end

local ctx10, seen10 = multi({
  ['https://x.org/a'] = { status = 302, headers = { Location = '/b' } },
  ['https://x.org/b'] = { status = 200, body = 'real' },
})
eq(fetch(ctx10, 'https://x.org/a'), 'real', 'a redirect is followed')
eq(seen10[2].url, 'https://x.org/b', 'a relative location resolves')
local final_url
Net.get(ctx10, 'https://x.org/a', {}, function(_, _, _, _, _, final)
  final_url = final
end)
eq(final_url, 'https://x.org/b', 'the final url after redirects is exposed')
local direct_final
Net.get(ctx10, 'https://x.org/b', {}, function(_, _, _, _, _, final)
  direct_final = final
end)
eq(direct_final, 'https://x.org/b', 'the final url without redirects is exposed')

local ctx11, seen11 = multi({
  ['https://x.org/a'] = { status = 301, headers = { Location = 'https://y.org/b' } },
  ['https://y.org/b'] = { status = 200, body = 'other' },
})
fetch(ctx11, 'https://x.org/a', { user = 'u', pass = 'p' })
eq(seen11[1].headers.Authorization, 'Basic u:p', 'auth on the first hop')
eq(seen11[2].headers.Authorization, nil, 'auth dropped across hosts')

local ctx13, seen13 = multi({
  ['https://x.org/a'] = { status = 302, headers = { Location = 'http://x.org/b' } },
  ['http://x.org/b'] = { status = 200, body = 'plain' },
})
fetch(ctx13, 'https://x.org/a', { user = 'u', pass = 'p' })
eq(seen13[1].headers.Authorization, 'Basic u:p', 'auth on the first hop')
eq(seen13[2].headers.Authorization, nil, 'auth dropped when https redirects to plain http')

local loop = {}
for i = 1, 8 do
  loop['https://x.org/' .. i] = { status = 302, headers = { Location = 'https://x.org/' .. (i + 1) } }
end
local ctx12 = multi(loop)
eq(select(2, fetch(ctx12, 'https://x.org/1')), 'too_many_redirects', 'redirects are bounded')

local cancelled = false
local pending
local ctx14 = {
  base64 = {
    encode = function(self, s)
      return s
    end,
  },
  net = {
    request = function(self, opts, fn)
      pending = fn
      return {
        cancel = function()
          cancelled = true
        end,
      }
    end,
  },
}
local got
local cancel = Net.get(ctx14, 'https://x.org/', {}, function(b)
  got = b
end)
cancel()
pending(ctx14, { status = 200, body = 'late' })
eq(cancelled, true, 'the in-flight job is cancelled')
eq(got, nil, 'a cancelled callback is dropped')
