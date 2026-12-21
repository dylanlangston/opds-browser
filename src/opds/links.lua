local Links = {}

local starts = function(s, prefix)
  return s:sub(1, #prefix) == prefix
end

local first = function(t, pred)
  for _, v in ipairs(t) do
    if pred(v) then
      return v
    end
  end
end

local host_of = function(url)
  local auth = tostring(url or ''):match('^%a[%w+.-]*://([^/?#]+)')
  if not auth then
    return nil
  end
  return (auth:gsub('^.*@', ''):lower():gsub('^www%.', ''))
end

local same_host = function(a, b)
  local ha, hb = host_of(a), host_of(b)
  return ha ~= nil and ha == hb
end

local type_base = function(t)
  local base = tostring(t or ''):match('^([^;]*)') or ''
  return base:lower():match('^%s*(.-)%s*$')
end

local feed_type = function(t)
  if type(t) ~= 'string' or t == '' then
    return false
  end
  local base = type_base(t)
  if base == 'application/atom+xml' or base == 'application/xml' or base == 'text/xml' then
    return true
  end
  return t:lower():find('opds-catalog', 1, true) ~= nil
end

local OPDS_NAV = {
  ['http://opds-spec.org/featured'] = true,
  ['http://opds-spec.org/recommended'] = true,
  ['http://opds-spec.org/shelf'] = true,
  ['http://opds-spec.org/subscriptions'] = true,
}

local ATOM_NAV = {
  related = true,
  alternate = true,
  start = true,
  up = true,
  next = true,
  previous = true,
  prev = true,
  collection = true,
}

local excluded_rel = function(rel)
  return rel == 'self'
    or rel == 'search'
    or rel == 'enclosure'
    or starts(rel, 'http://opds-spec.org/image')
    or starts(rel, 'http://opds-spec.org/acquisition')
    or rel == 'http://opds-spec.org/crawlable'
    or rel == 'http://opds-spec.org/facet'
end

local nav_link = function(l)
  local rel = l.rel or ''
  if rel == 'subsection' then
    return true
  end
  if excluded_rel(rel) then
    return false
  end
  if rel == '' then
    return feed_type(l.type)
  end
  if starts(rel, 'http://opds-spec.org/sort/') or OPDS_NAV[rel] or ATOM_NAV[rel] then
    return l.type == nil or l.type == '' or feed_type(l.type)
  end
  return feed_type(l.type)
end

Links.navigation = function(links, base)
  local local_link = function(l)
    return l.href ~= nil and same_host(base, l.href)
  end
  local sub = first(links, function(l)
    return l.rel == 'subsection' and local_link(l)
  end)
  if sub then
    return sub.href
  end
  local cat = first(links, function(l)
    return (l.rel or '') == '' and feed_type(l.type) and local_link(l)
  end)
  if cat then
    return cat.href
  end
  local nav = first(links, function(l)
    local rel = l.rel or ''
    return rel ~= '' and rel ~= 'subsection' and nav_link(l) and local_link(l)
  end)
  return nav and nav.href
end

return Links
