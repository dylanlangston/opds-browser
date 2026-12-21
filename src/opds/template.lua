local URL = dofile('src/opds/url.lua')

local Template = {}

local query_names = {
  query = true,
  q = true,
  searchTerms = true,
  term = true,
  keywords = true,
}

local value_of = function(name, query, params)
  if params and params[name] ~= nil then
    return tostring(params[name])
  end
  if query_names[name] then
    return tostring(query or '')
  end
  return nil
end

local expand_query = function(expr, query, params, existing_query)
  local style = expr:sub(1, 1)
  local sep = style == '?' and (existing_query and '&' or '?') or '&'
  local pairs_out = {}
  for raw_name in expr:sub(2):gmatch('[^,]+') do
    local name = raw_name:match('^%s*(.-)%s*$')
    local explode = name:sub(-1) == '*'
    if explode then
      name = name:sub(1, -2)
    end
    name = name:match('^([^:]+)') or name
    local value = value_of(name, query, params)
    if value ~= nil then
      local encoded_name = URL.urlencode(name)
      if explode and params and type(params[name]) == 'table' then
        for _, item in ipairs(params[name]) do
          pairs_out[#pairs_out + 1] = encoded_name .. '=' .. URL.urlencode(tostring(item))
        end
      else
        pairs_out[#pairs_out + 1] = encoded_name .. '=' .. URL.urlencode(value)
      end
    end
  end
  if #pairs_out == 0 then
    return ''
  end
  return sep .. table.concat(pairs_out, '&')
end

local expand = function(template, query, params)
  local out, at = {}, 1
  while at <= #template do
    local s, e = template:find('{', at, true)
    if not s then
      out[#out + 1] = template:sub(at)
      break
    end
    out[#out + 1] = template:sub(at, s - 1)
    local close = template:find('}', s + 1, true)
    if not close then
      out[#out + 1] = template:sub(s)
      break
    end
    local expr = template:sub(s + 1, close - 1)
    local style = expr:sub(1, 1)
    local before = table.concat(out)
    if style == '?' or style == '&' then
      out[#out + 1] = expand_query(expr, query, params, before:find('?', 1, true) ~= nil)
    else
      local name = expr:match('^([%a_][%w_]*)%*?$')
      if name then
        local value = value_of(name, query, params)
        if value ~= nil then
          out[#out + 1] = URL.urlencode(value)
        end
      else
        out[#out + 1] = template:sub(s, close)
      end
    end
    at = close + 1
  end
  return table.concat(out)
end

Template.search_url = function(template, query, params)
  if type(template) ~= 'string' then
    return nil
  end
  local q = URL.urlencode(query or '')
  if template:find('{searchTerms}', 1, true) then
    return (template:gsub('{searchTerms}', function()
      return q
    end))
  end
  if template:find('{?', 1, true) or template:find('{&', 1, true) then
    return expand(template, query or '', params)
  end
  if template:find('{[%a_]', 1) then
    return expand(template, query or '', params)
  end
  if template:find('%s', 1, true) then
    return (template:gsub('%%s', function()
      return q
    end))
  end
  return template .. q
end

return Template
