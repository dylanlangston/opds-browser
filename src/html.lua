local XML = dofile('src/xml.lua')

local Html = {}

local NAMED = {
  amp = '&',
  lt = '<',
  gt = '>',
  quot = '"',
  apos = "'",
  nbsp = ' ',
  thinsp = ' ',
  ensp = ' ',
  emsp = ' ',
  shy = '',
  zwj = '',
  zwnj = '',
  mdash = '—',
  ndash = '–',
  minus = '−',
  hellip = '…',
  lsquo = '‘',
  rsquo = '’',
  ldquo = '“',
  rdquo = '”',
  sbquo = '‚',
  bdquo = '„',
  laquo = '«',
  raquo = '»',
  lsaquo = '‹',
  rsaquo = '›',
  bull = '•',
  middot = '·',
  copy = '©',
  reg = '®',
  trade = '™',
  deg = '°',
  plusmn = '±',
  micro = 'µ',
  para = '¶',
  sect = '§',
  times = '×',
  divide = '÷',
  frac12 = '½',
  frac14 = '¼',
  frac34 = '¾',
  sup2 = '²',
  sup3 = '³',
  curren = '¤',
  cent = '¢',
  pound = '£',
  yen = '¥',
  euro = '€',
  larr = '←',
  rarr = '→',
  uarr = '↑',
  darr = '↓',
  harr = '↔',
  le = '≤',
  ge = '≥',
  ne = '≠',
  asymp = '≈',
  infin = '∞',
  sum = '∑',
  prod = '∏',
  radic = '√',
  part = '∂',
  nabla = '∇',
  isin = '∈',
  alpha = 'α',
  beta = 'β',
  gamma = 'γ',
  delta = 'δ',
  epsilon = 'ε',
  theta = 'θ',
  lambda = 'λ',
  mu = 'μ',
  pi = 'π',
  sigma = 'σ',
  tau = 'τ',
  phi = 'φ',
  omega = 'ω',
  Delta = 'Δ',
  Omega = 'Ω',
  spades = '♠',
  clubs = '♣',
  hearts = '♥',
  diams = '♦',
  check = '✓',
  cross = '✗',
  star = '☆',
}

local BLOCK = {
  p = true,
  div = true,
  section = true,
  article = true,
  header = true,
  footer = true,
  aside = true,
  blockquote = true,
  pre = true,
  table = true,
  ul = true,
  ol = true,
  dl = true,
  hr = true,
  figure = true,
  figcaption = true,
}
for i = 1, 6 do
  BLOCK['h' .. i] = true
end

local decode = function(s)
  if not s:find('&', 1, true) then
    return s
  end
  return (
    s:gsub('&([#%w]+);', function(name)
      if name:byte(1) == 35 then
        return XML.unescape('&' .. name .. ';')
      end
      return NAMED[name] or XML.unescape('&' .. name .. ';')
    end)
  )
end

local builder = function()
  local parts, pending, lists = {}, 0, {}
  local b = {}

  local function flush()
    if pending > 0 then
      parts[#parts + 1] = string.rep('\n', pending)
      pending = 0
    end
  end

  function b:text(s)
    if type(s) ~= 'string' or s == '' then
      return
    end
    s = s:gsub('\r\n', '\n'):gsub('\r', '\n')
    if s:match('^%s*$') then
      return
    end
    s = s:gsub('[ \t\f\v]+', ' ')
    s = s:gsub(' *\n *', '\n')
    s = s:gsub('\n\n\n+', '\n\n')
    local pos = 1
    while pos <= #s do
      local cut = s:find('\n\n', pos, true)
      local chunk = s:sub(pos, cut and cut - 1 or #s):gsub('\n', ' ')
      if chunk ~= '' then
        flush()
        parts[#parts + 1] = chunk
      end
      if not cut then
        break
      end
      pending = math.max(pending, 2)
      pos = cut + 2
    end
  end

  function b:brk(n)
    if #parts == 0 and pending == 0 then
      return
    end
    if n > pending then
      pending = n
    end
  end

  function b:marker(s)
    flush()
    parts[#parts + 1] = s
  end

  function b:tag(name, closing)
    if name == 'br' then
      if not closing then
        self:brk(1)
      end
    elseif name == 'ul' or name == 'ol' then
      if closing then
        lists[#lists] = nil
        self:brk(2)
      else
        self:brk(2)
        lists[#lists + 1] = { kind = name, n = 0 }
      end
    elseif name == 'li' then
      if closing then
        self:brk(1)
      else
        self:brk(1)
        local list = lists[#lists]
        if list and list.kind == 'ol' then
          list.n = list.n + 1
          self:marker(list.n .. '. ')
        else
          self:marker('• ')
        end
      end
    elseif BLOCK[name] then
      self:brk(2)
    end
  end

  function b:finish()
    local s = table.concat(parts)
    s = s:gsub('[ \t]*\n[ \t]*', '\n')
    s = s:gsub('\n\n\n+', '\n\n')
    s = s:gsub(' +', ' ')
    return (s:match('^%s*(.-)%s*$')) or ''
  end

  return b
end

Html.builder = builder

local function tag_end(s, at)
  local quote = nil
  for i = at + 1, #s do
    local c = s:byte(i)
    if quote then
      if c == quote then
        quote = nil
      end
    elseif c == 34 or c == 39 then
      quote = c
    elseif c == 62 then
      return i
    end
  end
end

Html.to_text = function(s)
  if type(s) ~= 'string' or s == '' then
    return ''
  end
  local lower = s:lower()
  local b = builder()
  local pos = 1
  local skip = nil
  while pos <= #s do
    if skip then
      local at = lower:find('</' .. skip, pos, true)
      if not at then
        break
      end
      local close = s:find('>', at, true)
      if not close then
        break
      end
      pos = close + 1
      skip = nil
    else
      local lt = s:find('<', pos, true)
      if not lt then
        b:text(decode(s:sub(pos)))
        break
      end
      if lt > pos then
        b:text(decode(s:sub(pos, lt - 1)))
      end
      if s:sub(lt, lt + 3) == '<!--' then
        local close = s:find('-->', lt + 4, true)
        pos = close and (close + 3) or (#s + 1)
      elseif lower:sub(lt, lt + 8) == '<![cdata[' then
        local close = s:find(']]>', lt + 9, true)
        b:text(s:sub(lt + 9, close and close - 1 or #s))
        pos = close and (close + 3) or (#s + 1)
      elseif s:sub(lt, lt + 1) == '<!' or s:sub(lt, lt + 1) == '<?' then
        local close = s:find('>', lt + 2, true)
        pos = close and (close + 1) or (#s + 1)
      else
        local close = tag_end(s, lt)
        if not close then
          b:text(decode(s:sub(lt)))
          break
        end
        local raw = s:sub(lt + 1, close - 1)
        local closing = raw:match('^/') ~= nil
        local name = raw:match('^/?([A-Za-z][%w:_%-]*)')
        if name then
          name = name:lower()
          local self_closing = raw:match('/%s*$') ~= nil
          if not closing and not self_closing and (name == 'script' or name == 'style') then
            skip = name
          else
            b:tag(name, closing)
          end
        else
          b:text(decode(s:sub(lt, close)))
        end
        pos = close + 1
      end
    end
  end
  return b:finish()
end

return Html
