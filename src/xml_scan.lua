local Scan = {}

local ATTR_D = '([%w-:_]+)%s*=%s*"([^"]*)"'
local ATTR_S = "([%w-:_]+)%s*=%s*'([^']*)'"

local attrs_of = function(s)
  if not s:find('=', 1, true) then
    return nil
  end
  local attrs
  if s:find('"', 1, true) then
    for k, v in s:gmatch(ATTR_D) do
      attrs = attrs or {}
      attrs[k] = v
    end
  end
  if s:find("'", 1, true) then
    for k, v in s:gmatch(ATTR_S) do
      attrs = attrs or {}
      attrs[k] = v
    end
  end
  return attrs
end

local tag_end = function(s, at, len)
  local i = at
  while i <= len do
    local _, e = s:find('^[^"\'>]*', i)
    i = e + 1
    local b = s:byte(i)
    if b == 62 then
      return i
    elseif b == 34 or b == 39 then
      i = s:find(b == 34 and '"' or "'", i + 1, true)
      if not i then
        return nil
      end
      i = i + 1
    else
      return nil
    end
  end
end

local skip_decl = function(s, at, len)
  local i, depth = at, 0
  while i <= len do
    local b = s:byte(i)
    if b == 34 or b == 39 then
      i = s:find(b == 34 and '"' or "'", i + 1, true)
      if not i then
        return nil
      end
    elseif b == 91 then
      depth = depth + 1
    elseif b == 93 and depth > 0 then
      depth = depth - 1
    elseif b == 62 and depth == 0 then
      return i
    end
    i = i + 1
  end
end

function Scan.parse(s, handler)
  local len = #s
  local pos = 1
  local text_fn, start_fn, end_fn, cdata_fn = handler.text, handler.starttag, handler.endtag, handler.cdata
  local tag = { name = '', attrs = nil }
  while pos <= len do
    local lt = s:find('<', pos, true)
    if not lt then
      local raw = s:sub(pos)
      if raw ~= '' and text_fn then
        handler:text(raw)
      end
      break
    end
    if lt > pos then
      local raw = s:sub(pos, lt - 1)
      if text_fn then
        handler:text(raw)
      end
    end
    local b1 = s:byte(lt + 1)
    if not b1 then
      error('malformed')
    end
    if b1 == 47 then
      local gt = s:find('>', lt + 2, true)
      if not gt then
        error('malformed')
      end
      local name = s:sub(lt + 2, gt - 1):match('^%s*([^%s/>]+)')
      if not name then
        error('malformed')
      end
      if end_fn then
        tag.name, tag.attrs = name, nil
        handler:endtag(tag)
      end
      pos = gt + 1
    elseif b1 == 33 then
      if s:sub(lt, lt + 3) == '<!--' then
        local close = s:find('-->', lt + 4, true)
        if not close then
          error('malformed')
        end
        pos = close + 3
      elseif s:sub(lt, lt + 8) == '<![CDATA[' then
        local close = s:find(']]>', lt + 9, true)
        if not close then
          error('malformed')
        end
        if cdata_fn then
          handler:cdata(s:sub(lt + 9, close - 1))
        end
        pos = close + 3
      else
        local close = skip_decl(s, lt + 2, len)
        if not close then
          error('malformed')
        end
        pos = close + 1
      end
    elseif b1 == 63 then
      local close = s:find('?>', lt + 2, true)
      if not close then
        error('malformed')
      end
      pos = close + 2
    else
      local gt = tag_end(s, lt + 1, len)
      if not gt then
        error('malformed')
      end
      local body = s:sub(lt + 1, gt - 1)
      pos = gt + 1
      local last = #body
      while last > 0 and body:byte(last) <= 32 do
        last = last - 1
      end
      local closed = last > 0 and body:byte(last) == 47
      if closed then
        last = last - 1
      end
      body = body:sub(1, last)
      local name, rest = body:match('^%s*([^%s/>]+)(.*)$')
      if not name then
        error('malformed')
      end
      local attrs = attrs_of(rest)
      tag.name, tag.attrs = name, attrs
      if start_fn then
        handler:starttag(tag)
      end
      if closed and end_fn then
        handler:endtag(tag)
      end
    end
  end
end

return Scan
