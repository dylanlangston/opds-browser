-- Cookie-jar login for Calibre-Web style servers, used for original covers.
local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local NET = dofile('src/net.lua')
local OPDS = dofile('src/opds.lua')
local LOG = dofile('src/log.lua')
local Async = dofile('src/async.lua')

local Session = {}

Session.origin = function(url)
  return (tostring(url):match('^(https?://[^/]+)'))
end

local merge = function(jar, headers)
  local raw = NET.header(headers, 'set-cookie')
  for _, line in ipairs(type(raw) == 'table' and raw or { raw }) do
    local k, v
    if type(line) == 'string' then
      k, v = line:match('^%s*([%w_%-]+)=([^;]*)')
    end
    if k and v then
      jar[k] = v
    end
  end
end

local jar_text = function(jar)
  local parts = {}
  for k, v in pairs(jar) do
    parts[#parts + 1] = k .. '=' .. v
  end
  table.sort(parts)
  return table.concat(parts, '; ')
end

local csrf_of = function(html)
  return html:match('name="csrf_token"[^>]-value="([^"]+)"')
    or html:match('value="([^"]+)"[^>]-name="csrf_token"')
end

Session.request = function(url, headers, save, method, body, follow)
  return Async.await(function(resolve)
    return H.request(url, function(resp_body, err, resp_headers, nbytes, status)
      resolve(resp_body, err, resp_headers, nbytes, status)
    end, headers, save, method, body, follow)
  end)
end

-- Returns the cookie header or nil; suspends the caller task while awaiting.
Session.login = function(source, base)
  if not source or source.user == '' or not base then
    return nil
  end
  S.web = S.web or {}
  local cached = S.web[source]
  if cached and cached.base == base then
    return cached.cookie
  end
  LOG.info('web', 'login ' .. base)
  local body, err, headers = Session.request(base .. '/login')
  local csrf = not err and body and csrf_of(body)
  if not csrf then
    return nil
  end
  local jar = {}
  merge(jar, headers)
  local form = table.concat({
    'username=' .. OPDS.urlencode(source.user),
    'password=' .. OPDS.urlencode(source.pass or ''),
    'csrf_token=' .. OPDS.urlencode(csrf),
    'next=%2F',
    'remember_me=on',
  }, '&')
  local _, err2, headers2 = Session.request(base .. '/login', {
    ['Content-Type'] = 'application/x-www-form-urlencoded',
    ['Cookie'] = jar_text(jar),
  }, nil, 'POST', form, false)
  if err2 then
    return nil
  end
  merge(jar, headers2)
  LOG.debug('web', 'posted credentials')
  local _, _, headers3 = Session.request(source.url, { ['Cookie'] = jar_text(jar) })
  merge(jar, headers3)
  local cookie = jar_text(jar) ~= '' and jar_text(jar) or nil
  if cookie then
    S.web[source] = { base = base, cookie = cookie }
  end
  return cookie
end

return Session
