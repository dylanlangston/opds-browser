local Plane = dofile('src/image/vp8/plane.lua')
local Transform = dofile('src/image/vp8/transform.lua')
local Predict = dofile('src/image/vp8/predict.lua')

local Recon = {}

local get, put = Plane.get, Plane.put

local dequant = function(block, f)
  local out = {}
  for i = 1, 16 do
    out[i] = (block[i] or 0) * (i == 1 and f[1] or f[2])
  end
  return out
end

local add = function(P, x0, y0, residual)
  local out = Transform.idct(residual)
  for y = 0, 3 do
    for x = 0, 3 do
      put(P, x0 + x, y0 + y, get(P, x0 + x, y0 + y) + out[y * 4 + x + 1])
    end
  end
end

Recon.mb = function(P, x0, y0, mode, bmodes, coeffs, factor)
  coeffs = coeffs or {}
  if mode ~= 4 then
    local blocks = {}
    for i = 1, 16 do
      blocks[i] = dequant(coeffs[i] or {}, factor.y1)
    end
    local y2 = Transform.walsh(dequant(coeffs[25] or {}, factor.y2))
    for i = 1, 16 do
      blocks[i][1] = y2[i]
    end
    Predict.mb(P, x0, y0, mode, bmodes, function(bx, by, b)
      add(P, bx, by, blocks[b])
    end)
  else
    Predict.mb(P, x0, y0, 4, bmodes, function(bx, by, b)
      add(P, bx, by, dequant(coeffs[b] or {}, factor.y1))
    end)
  end
end

return Recon
