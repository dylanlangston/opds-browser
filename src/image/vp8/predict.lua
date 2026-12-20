local Plane = dofile('src/image/vp8/plane.lua')
local Sub = dofile('src/image/vp8/submodes.lua')

local Predict = {}

local get, put = Plane.get, Plane.put

local fixup_left = function(P, y0, mode)
  if mode == 0 and y0 > 0 then
    for i = 0, 15 do
      put(P, -1, y0 + i, get(P, i, y0 - 1))
    end
  else
    for i = -1, 15 do
      put(P, -1, y0 + i, 129)
    end
  end
end

local fixup_above = function(P, x0, mode)
  if mode == 0 and x0 > 0 then
    for i = 0, 15 do
      put(P, x0 + i, -1, get(P, x0 - 1, i))
    end
  else
    for i = -1, 15 do
      put(P, x0 + i, -1, 127)
    end
  end
  for i = 16, 19 do
    put(P, x0 + i, -1, 127)
  end
end

local dc = function(P, x0, y0)
  local sum = 0
  for i = 0, 15 do
    sum = sum + get(P, x0 - 1, y0 + i) + get(P, x0 + i, y0 - 1)
  end
  local v = math.floor((sum + 16) / 32)
  for y = 0, 15 do
    for x = 0, 15 do
      put(P, x0 + x, y0 + y, v)
    end
  end
end

local vertical = function(P, x0, y0)
  for y = 0, 15 do
    for x = 0, 15 do
      put(P, x0 + x, y0 + y, get(P, x0 + x, y0 - 1))
    end
  end
end

local horizontal = function(P, x0, y0)
  for y = 0, 15 do
    for x = 0, 15 do
      put(P, x0 + x, y0 + y, get(P, x0 - 1, y0 + y))
    end
  end
end

local tm = function(P, x0, y0)
  local p = get(P, x0 - 1, y0 - 1)
  for y = 0, 15 do
    for x = 0, 15 do
      put(P, x0 + x, y0 + y, get(P, x0 + x, y0 - 1) + get(P, x0 - 1, y0 + y) - p)
    end
  end
end

local MODES = { dc, vertical, horizontal, tm }

local copy_down = function(P, x0, y0)
  for i = 0, 3 do
    local x = x0 + 16 + i
    local v = get(P, x, y0 - 1)
    put(P, x, y0 + 3, v)
    put(P, x, y0 + 7, v)
    put(P, x, y0 + 11, v)
  end
end

Predict.mb = function(P, x0, y0, mode, bmodes, add)
  if x0 == 0 then
    fixup_left(P, y0, mode)
  end
  if y0 == 0 then
    fixup_above(P, x0, mode)
  end
  if mode ~= 4 then
    MODES[mode + 1](P, x0, y0)
    for b = 1, 16 do
      add(x0 + ((b - 1) % 4) * 4, y0 + math.floor((b - 1) / 4) * 4, b)
    end
    return
  end
  copy_down(P, x0, y0)
  for r = 0, 3 do
    for c = 0, 3 do
      local b = r * 4 + c + 1
      local bx, by = x0 + c * 4, y0 + r * 4
      Sub.predict(P, bx, by, bmodes[b] or 0)
      add(bx, by, b)
    end
  end
end

return Predict
