local Values = {}

local COLOR_NAMES = {
  black = 0x000000,
  silver = 0xc0c0c0,
  gray = 0x808080,
  grey = 0x808080,
  white = 0xffffff,
  maroon = 0x800000,
  red = 0xff0000,
  purple = 0x800080,
  fuchsia = 0xff00ff,
  magenta = 0xff00ff,
  green = 0x008000,
  lime = 0x00ff00,
  olive = 0x808000,
  yellow = 0xffff00,
  navy = 0x000080,
  blue = 0x0000ff,
  teal = 0x008080,
  aqua = 0x00ffff,
  cyan = 0x00ffff,
  orange = 0xffa500,
}

local function trim(s)
  return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function hue(p, q, t)
  if t < 0 then
    t = t + 1
  elseif t > 1 then
    t = t - 1
  end
  if t < 1 / 6 then
    return p + (q - p) * 6 * t
  elseif t < 1 / 2 then
    return q
  elseif t < 2 / 3 then
    return p + (q - p) * (2 / 3 - t) * 6
  end
  return p
end

local function parse_fn_color(fn, body)
  local parts = {}
  for part in body:gmatch('[^,]+') do
    parts[#parts + 1] = trim(part)
  end
  if #parts < 3 then
    parts = {}
    for tok in body:gmatch('%S+') do
      parts[#parts + 1] = tok
    end
  end
  if fn == 'rgb' or fn == 'rgba' then
    if #parts < 3 then
      return nil
    end
    local out = { a = 1 }
    for i = 1, 3 do
      local v = parts[i]
      local n = tonumber(v:match('^([+-]?%d*%.?%d+)%%?$'))
      if not n then
        return nil
      end
      if v:sub(-1) == '%' then
        n = n * 255 / 100
      end
      out[({ 'r', 'g', 'b' })[i]] = math.max(0, math.min(1, n / 255))
    end
    if #parts >= 4 then
      local a = parts[4]
      local n = tonumber(a:match('^([+-]?%d*%.?%d+)%%?$'))
      if not n then
        return nil
      end
      if a:sub(-1) == '%' then
        n = n / 100
      end
      out.a = math.max(0, math.min(1, n))
    end
    return out
  end
  if fn == 'hsl' or fn == 'hsla' then
    if #parts < 3 then
      return nil
    end
    local h = tonumber(parts[1]:match('^([+-]?%d*%.?%d+)'))
    local s = tonumber(parts[2]:match('^([+-]?%d*%.?%d+)%%$'))
    local l = tonumber(parts[3]:match('^([+-]?%d*%.?%d+)%%$'))
    if not (h and s and l) then
      return nil
    end
    local hh, ss, ll = h / 360, s / 100, l / 100
    local q = ll < 0.5 and ll * (1 + ss) or ll + ss - ll * ss
    local p = 2 * ll - q
    local out = {
      r = hue(p, q, hh + 1 / 3),
      g = hue(p, q, hh),
      b = hue(p, q, hh - 1 / 3),
      a = 1,
    }
    if #parts >= 4 then
      local al = parts[4]
      local n = tonumber(al:match('^([+-]?%d*%.?%d+)%%?$'))
      if not n then
        return nil
      end
      if al:sub(-1) == '%' then
        n = n / 100
      end
      out.a = math.max(0, math.min(1, n))
    end
    return out
  end
  return nil
end

local function parse_color(value)
  value = trim(value):lower()
  if value == '' or value == 'transparent' then
    return nil
  end
  local named = COLOR_NAMES[value]
  local hex
  if named then
    hex = string.format('%06x', named)
  else
    hex = value:match('^#(%x%x%x%x%x%x)$') or value:match('^#(%x%x%x)$')
  end
  if hex then
    if #hex == 3 then
      hex = hex:sub(1, 1):rep(2) .. hex:sub(2, 2):rep(2) .. hex:sub(3, 3):rep(2)
    end
    return {
      r = tonumber(hex:sub(1, 2), 16) / 255,
      g = tonumber(hex:sub(3, 4), 16) / 255,
      b = tonumber(hex:sub(5, 6), 16) / 255,
      a = 1,
    }
  end
  local fn, body = value:match('^([a-z]+)%s*%((.-)%)$')
  if fn then
    return parse_fn_color(fn, body)
  end
  return nil
end
Values.parse_color = parse_color

return Values
