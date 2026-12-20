-- HTTP client over ctx.net: headers, redirects, saved files and cancellation.
local URL = dofile('src/opds/url.lua')
local LOG = dofile('src/log.lua')

local Net = {}

Net.ACCEPT = 'application/atom+xml, application/xml;q=0.9, image/jpeg, */*;q=0.8'
Net.MAX_REDIRECTS = 5
Net.CHUNK = 65536

function Net.auth(ctx, user, pass)
  if not user or user == '' then
    return nil
  end
  return 'Basic ' .. ctx.base64:encode(user .. ':' .. (pass or ''))
end

Net.header = function(headers, name)
  if not headers then
    return nil
  end
  for k, v in pairs(headers) do
    if tostring(k):lower() == name:lower() then
      return v
    end
  end
end

local origin = function(url)
  return (tostring(url):match('^%a+://[^/]+'))
end
local read_all = function(reader, name, size)
  local parts, at = {}, 0
  while at < size do
    local data = reader:read(name, at, math.min(Net.CHUNK, size - at))
    if not data or data == '' then
      break
    end
    parts[#parts + 1] = data
    at = at + #data
  end
  return table.concat(parts)
end
local saved_file = function(ctx, save, headers, status, done)
  local reader = save.to == 'storage' and ctx.storage or ctx.files
  local ok, size = pcall(function()
    return tonumber(reader:size(save.name) or 0)
  end)
  if not ok then
    return done(nil, 'io_error')
  end
  if size > (save.max_bytes or 786432) then
    pcall(function()
      reader:remove(save.name)
    end)
    return done(nil, 'too_large')
  end
  if save.keep then
    return done(nil, nil, headers, size, status)
  end
  local fine, data = pcall(read_all, reader, save.name, size)
  pcall(function()
    reader:remove(save.name)
  end)
  if not fine or data == '' then
    return done(nil, 'io_error')
  end
  done(data, nil, headers, nil, status)
end

function Net.get(ctx, url, opts, cb)
  opts = opts or {}
  local headers = { ['Accept'] = Net.ACCEPT }
  for k, v in pairs(opts.headers or {}) do
    headers[k] = v
  end
  local auth = Net.auth(ctx, opts.user, opts.pass)
  if auth then
    headers['Authorization'] = auth
  end
  local settled, hops, cancelled, job = false, 0, false, nil
  local function done(body, err, resp_headers, nbytes, status)
    if settled or cancelled then
      return
    end
    settled = true
    if cb then
      cb(body, err, resp_headers, nbytes, status)
    end
  end
  local request
  request = function(target)
    local req = { url = target, headers = headers, timeout_ms = opts.timeout_ms or 30000 }
    if opts.method then
      req.method = opts.method
    end
    if opts.body then
      req.body = opts.body
    end
    if opts.save then
      req.save = opts.save
    end
    job = ctx.net:request(req, function(_, resp)
      if settled or cancelled then
        return
      end
      if not resp then
        LOG.error('net', 'no response ' .. target)
        return done(nil, 'network')
      end
      local st = tonumber(resp.status) or 0
      local loc = st >= 300 and st < 400 and Net.header(resp.headers, 'location')
      if loc and opts.follow ~= false then
        LOG.debug('net', 'redirect ' .. target .. ' -> ' .. loc)
        if hops >= Net.MAX_REDIRECTS then
          return done(nil, 'too_many_redirects')
        end
        hops = hops + 1
        local next_url = URL.resolve(target, loc)
        if origin(next_url) ~= origin(target) then
          headers['Authorization'] = nil
          headers['Cookie'] = nil
        end
        return request(next_url)
      end
      if st == 401 or st == 403 then
        LOG.warn('net', 'auth ' .. st .. ' ' .. target)
        return done(nil, 'auth')
      end
      if st >= 400 then
        LOG.warn('net', 'http ' .. st .. ' ' .. target)
        return done(nil, 'http_' .. st)
      end
      if opts.save then
        return saved_file(ctx, opts.save, resp.headers, st, done)
      end
      done(resp.body or '', nil, resp.headers, resp.bytes, st)
    end)
  end
  local ok, err = pcall(request, url)
  if not ok then
    if settled then
      error(err, 0)
    end
    done(nil, 'network')
  end
  return function()
    cancelled = true
    if job and job.cancel then
      pcall(job.cancel, job)
    end
    job = nil
  end
end

return Net
