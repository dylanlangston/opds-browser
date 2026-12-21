local S = dofile('src/viewmodels/state.lua')
local NET = dofile('src/net.lua')
local LOG = dofile('src/log.lua')
local ANIM = dofile('src/viewmodels/anim.lua')
local GUARD = dofile('src/guard.lua')

local H = {}

H.state = S

H.source = function()
  return S.sources[S.settings.active] or S.sources[1] or { url = '', user = '', pass = '', name = '' }
end

H.T = function(key, vars)
  return S.t and S.t(key, vars) or key
end

H.error_text = function(err)
  local T = H.T
  if err == 'auth' then
    return T('nav.auth')
  end
  if err == 'too_large' then
    return T('nav.too_large')
  end
  if err == 'network' or err == 'too_many_redirects' then
    return T('nav.network')
  end
  if err == 'no_url' then
    return T('nav.no_url')
  end
  if err == 'io_error' then
    return T('nav.io')
  end
  if err == 'empty' then
    return T('nav.empty')
  end
  if err == 'malformed' or err == 'not_feed' or err == 'bad_feed' then
    return T('nav.not_feed')
  end
  local code = type(err) == 'string' and err:match('^http_(%d+)$')
  if code then
    return T('nav.http', { status = code })
  end
  return T('nav.error', { err = err })
end

H.invalidate = function()
  if S.ctx then
    pcall(S.ctx.invalidate, S.ctx)
  end
end

H.collect = function()
  local ctx = S.ctx
  local gc = ctx and ctx.gc
  if gc and type(gc.collect) == 'function' then
    pcall(gc.collect, gc)
  end
end

H.NOTE_MS = 3000

H.show_note = function()
  if S.toast then
    return
  end
  local note = table.remove(S.notes or {}, 1)
  if not note then
    return
  end
  S.toast, S.toast_id = note.text, note.id
  ANIM.begin('note', 120, 3)
  if S.ctx then
    S.ctx:after(H.NOTE_MS, function()
      if S.toast_id == note.id then
        H.dismiss()
      end
    end)
  end
end

H.invalidate_full = function()
  if S.ctx then
    pcall(function()
      S.ctx:invalidate('full')
    end)
  end
end

H.toast = function(msg)
  S.notes = S.notes or {}
  S.note_id = (S.note_id or 0) + 1
  S.notes[#S.notes + 1] = { text = msg, id = S.note_id }
  H.show_note()
end

H.dismiss = function()
  if S.anim and S.anim.kind == 'note' then
    S.anim = nil
  end
  S.toast, S.toast_id = nil, nil
  H.show_note()
  H.invalidate()
end

H.request = function(url, cb, headers, save, method, body, follow)
  if not url or url == '' then
    if cb then
      cb(nil, 'no_url')
    end
    return
  end
  local src = H.source()
  local origin = function(u)
    return (tostring(u or ''):match('^%a+://[^/]+'))
  end
  local trusted = origin(url) == origin(src.url)
  LOG.debug('net', (method or 'GET') .. ' ' .. url)
  if save then
    LOG.verbose('net', 'save ' .. tostring(save.name))
  end
  local guarded = cb and function(...)
    return GUARD.safe(cb, ...)
  end or nil
  return NET.get(S.ctx, url, {
    user = trusted and src.user or nil,
    pass = trusted and src.pass or nil,
    headers = headers,
    save = save,
    method = method,
    body = body,
    follow = follow,
  }, guarded)
end

return H
