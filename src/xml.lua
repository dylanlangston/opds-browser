local Scan = dofile('src/xml_scan.lua')
local XML = {}

local ENTITIES = { amp = '&', lt = '<', gt = '>', quot = '"', apos = "'" }

XML.MAX_DEPTH = 64
XML.MAX_NODES = 4096

local valid_code = function(code)
  return code == 9
    or code == 10
    or code == 13
    or (code >= 32 and code <= 0xD7FF)
    or (code >= 0xE000 and code <= 0xFFFD)
    or (code >= 0x10000 and code <= 0x10FFFF)
end
local entity = function(name)
  if name:byte(1) == 35 then
    local num, base = name:sub(2), 10
    if num:byte(1) == 120 or num:byte(1) == 88 then
      num, base = num:sub(2), 16
    end
    local code = tonumber(num, base)
    if code and code % 1 == 0 and valid_code(code) then
      local ok, ch = pcall(utf8.char, code)
      if ok then
        return ch
      end
    end
    return '&' .. name .. ';'
  end
  return ENTITIES[name] or ('&' .. name .. ';')
end

function XML.unescape(s)
  if not s:find('&', 1, true) then
    return s
  end
  return (s:gsub('&([#%w]+);', entity))
end

function XML.parse(s)
  if type(s) ~= 'string' then
    return nil, 'malformed'
  end
  local stack, root = {}, nil
  local count = 0

  local handler = {}
  function handler:starttag(tag)
    count = count + 1
    if count > XML.MAX_NODES or #stack >= XML.MAX_DEPTH then
      error('document too large')
    end
    local node = { name = tag.name, attrs = {}, children = {}, text = '' }
    for k, v in pairs(tag.attrs or {}) do
      node.attrs[k] = XML.unescape(v)
    end
    local parent = stack[#stack]
    if parent then
      parent.children[#parent.children + 1] = node
    elseif root then
      error('more than one root element')
    else
      root = node
    end
    stack[#stack + 1] = node
  end
  function handler:endtag(tag)
    local top = stack[#stack]
    if not top or top.name ~= tag.name then
      error('unmatched tag ' .. tostring(tag.name))
    end
    stack[#stack] = nil
  end
  function handler:text(t)
    local top = stack[#stack]
    if top then
      top.text = top.text .. XML.unescape(t)
    elseif t:match('%S') then
      error('text outside the root element')
    end
  end
  function handler:cdata(t)
    local top = stack[#stack]
    if top then
      top.text = top.text .. t
    end
  end

  local ok = pcall(Scan.parse, s, handler)
  if not ok or not root or #stack > 0 then
    return nil, 'malformed'
  end
  return root
end

local function local_name(name)
  if not name:find(':', 1, true) then
    return name
  end
  return (name:gsub('^.*:', ''))
end

function XML.child(node, name)
  if not node then
    return nil
  end
  for _, c in ipairs(node.children) do
    if local_name(c.name) == name then
      return c
    end
  end
  return nil
end

function XML.children(node, name)
  local out = {}
  if not node then
    return out
  end
  for _, c in ipairs(node.children) do
    if local_name(c.name) == name then
      out[#out + 1] = c
    end
  end
  return out
end

function XML.text(node, name)
  local c = XML.child(node, name)
  return c and c.text:match('^%s*(.-)%s*$') or nil
end

XML.local_name = local_name

return XML
