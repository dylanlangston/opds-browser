local Acquisition = {}

local PREFIX = 'http://opds-spec.org/acquisition'

local starts = function(s, prefix)
  return s:sub(1, #prefix) == prefix
end

local kind_of = function(rel)
  rel = rel or ''
  if not starts(rel, PREFIX .. '/') then
    return 'generic'
  end
  local suffix = rel:sub(#PREFIX + 2)
  if suffix == 'open-access' then
    return 'open'
  end
  if suffix == 'buy' then
    return 'buy'
  end
  if suffix == 'borrow' then
    return 'borrow'
  end
  if suffix == 'subscribe' then
    return 'subscribe'
  end
  if suffix == 'sample' or suffix == 'preview' then
    return 'sample'
  end
  return 'generic'
end

local RANK = {
  open = 0,
  generic = 0,
  buy = 1,
  borrow = 1,
  subscribe = 1,
  sample = 2,
}

local type_base = function(link)
  local raw = tostring(link and link.type or '')
  local base = raw:match('^([^;]*)') or ''
  return base:lower():match('^%s*(.-)%s*$')
end

local html_like = function(link)
  local base = type_base(link)
  if base == 'text/html' or base == 'application/xhtml+xml' then
    return true
  end
  if base ~= '' then
    return false
  end
  local path = tostring(link and link.href or ''):match('^[^?#]*') or ''
  local ext = path:match('%.([%w]+)$')
  ext = ext and ext:lower()
  return ext == 'html' or ext == 'htm' or ext == 'xhtml'
end

local has_indirect = function(link)
  if not link then
    return false
  end
  if link.indirect == true then
    return true
  end
  local list = link.indirect_acquisitions or link.indirect_acquisition or link.indirect
  return type(list) == 'table' and #list > 0
end

Acquisition.is = function(link)
  return link ~= nil and starts(link.rel or '', PREFIX)
end

Acquisition.kind = function(link)
  return kind_of(link and link.rel)
end

Acquisition.rank = function(link)
  return RANK[kind_of(link and link.rel)] or 1
end

Acquisition.unsupported = function(link)
  if not link or has_indirect(link) then
    return true
  end
  local kind = kind_of(link.rel)
  return kind ~= 'open' and kind ~= 'generic' and html_like(link)
end

Acquisition.filter = function(links)
  local rows, has_free = {}, false
  for _, link in ipairs(links or {}) do
    if Acquisition.is(link) and not Acquisition.unsupported(link) then
      local rank = Acquisition.rank(link)
      if rank == 0 then
        has_free = true
      end
      rows[#rows + 1] = { link = link, rank = rank, i = #rows + 1 }
    end
  end
  local kept = {}
  for _, row in ipairs(rows) do
    if not has_free or row.rank == 0 then
      kept[#kept + 1] = row
    end
  end
  table.sort(kept, function(a, b)
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    return a.i < b.i
  end)
  local out = {}
  for i, row in ipairs(kept) do
    out[i] = row.link
  end
  return out
end

return Acquisition
