local Data = dofile('src/image/vp8/data.lua')

local Tokens = {}

local BANDS = Data.BANDS
local ZIGZAG = Data.ZIGZAG
local TREE = { -1, 2, -2, 4, -3, 6, 8, 12, -4, 10, -5, -6, 14, 16, -7, -8, 18, 20, -9, -10, -11, -12 }
local LEFT_CTX = { 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9 }
local ABOVE_CTX = { 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 5, 6, 5, 6, 7, 8, 7, 8, 9 }
local CAT_BASE = { 5, 7, 11, 19, 35, 67 }
local PCAT = { Data.PCAT1, Data.PCAT2, Data.PCAT3, Data.PCAT4, Data.PCAT5, Data.PCAT6 }

local extra = function(bool, cat)
  local v = 0
  for _, p in ipairs(PCAT[cat]) do
    v = v * 2 + bool:get(p)
  end
  return v
end

local block = function(bool, probs, kind, left, above, at, out)
  local t = left[LEFT_CTX[at + 1]] + above[ABOVE_CTX[at + 1]]
  local c = kind == 0 and 1 or 0
  local prev = false
  while c < 16 do
    local base = ((kind * 8 + BANDS[c + 1]) * 3 + t) * 11
    local i = prev and 2 or 0
    local token
    while true do
      local bit = bool:get(probs[base + math.floor(i / 2) + 1])
      i = TREE[i + 1 + bit]
      if i <= 0 then
        token = -i
        break
      end
    end
    if token == 1 then
      break
    end
    if token ~= 2 then
      local value
      if token <= 6 then
        value = token - 2
      else
        local cat = token - 6
        value = CAT_BASE[cat] + extra(bool, cat)
      end
      if bool:get(128) == 1 then
        value = -value
      end
      out[ZIGZAG[c + 1] + 1] = value
    end
    if token == 2 then
      t, prev = 0, true
    elseif token == 3 then
      t, prev = 1, false
    else
      t, prev = 2, false
    end
    c = c + 1
  end
  return c ~= (kind == 0 and 1 or 0)
end

Tokens.mb = function(bool, mode, probs, left, above)
  local coeffs = {}
  local i, stop, kind
  if mode ~= 4 then
    i, stop, kind = 24, 24, 1
  else
    i, stop, kind = 0, 16, 3
  end
  while true do
    local out = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    local nz = block(bool, probs, kind, left, above, i, out)
    coeffs[i + 1] = out
    left[LEFT_CTX[i + 1]], above[ABOVE_CTX[i + 1]] = nz and 1 or 0, nz and 1 or 0
    i = i + 1
    if i == 25 then
      kind, i, stop = 0, 0, 16
    elseif i == 16 then
      kind, stop = 2, 24
    elseif i >= stop then
      return coeffs
    end
  end
end

Tokens.reset = function(left, above, mode)
  for i = 1, 8 do
    left[i], above[i] = 0, 0
  end
  if mode ~= 4 then
    left[9], above[9] = 0, 0
  end
end

return Tokens
