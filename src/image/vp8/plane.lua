local Plane = {}

local EXTRA = 4

Plane.new = function(w, h)
  local stride = w + 1 + EXTRA
  local plane = { w = w, h = h, stride = stride, px = {} }
  for x = 0, stride - 1 do
    plane.px[x + 1] = 127
  end
  for y = 0, h - 1 do
    plane.px[(y + 1) * stride + 1] = 129
  end
  return plane
end

Plane.get = function(P, x, y)
  return P.px[(y + 1) * P.stride + x + 2]
end

Plane.put = function(P, x, y, v)
  if v < 0 then
    v = 0
  elseif v > 255 then
    v = 255
  end
  P.px[(y + 1) * P.stride + x + 2] = v
end

return Plane
