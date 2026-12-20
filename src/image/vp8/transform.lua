local Transform = {}

local COS = 20091
local SIN = 35468

Transform.walsh = function(input)
  local tmp, out = {}, {}
  for i = 0, 3 do
    local a1 = input[i + 1] + input[i + 13]
    local b1 = input[i + 5] + input[i + 9]
    local c1 = input[i + 5] - input[i + 9]
    local d1 = input[i + 1] - input[i + 13]
    tmp[i + 1], tmp[i + 5] = a1 + b1, c1 + d1
    tmp[i + 9], tmp[i + 13] = a1 - b1, d1 - c1
  end
  for i = 0, 3 do
    local base = i * 4
    local a1 = tmp[base + 1] + tmp[base + 4]
    local b1 = tmp[base + 2] + tmp[base + 3]
    local c1 = tmp[base + 2] - tmp[base + 3]
    local d1 = tmp[base + 1] - tmp[base + 4]
    out[base + 1] = math.floor((a1 + b1 + 3) / 8)
    out[base + 2] = math.floor((c1 + d1 + 3) / 8)
    out[base + 3] = math.floor((a1 - b1 + 3) / 8)
    out[base + 4] = math.floor((d1 - c1 + 3) / 8)
  end
  return out
end

Transform.idct = function(coeffs)
  local tmp, out = {}, {}
  for i = 0, 3 do
    local p = i
    local a1 = coeffs[p + 1] + coeffs[p + 9]
    local b1 = coeffs[p + 1] - coeffs[p + 9]
    local t1 = math.floor(coeffs[p + 5] * SIN / 65536)
    local t2 = coeffs[p + 13] + math.floor(coeffs[p + 13] * COS / 65536)
    local c1 = t1 - t2
    t1 = coeffs[p + 5] + math.floor(coeffs[p + 5] * COS / 65536)
    t2 = math.floor(coeffs[p + 13] * SIN / 65536)
    local d1 = t1 + t2
    tmp[p + 1], tmp[p + 13] = a1 + d1, a1 - d1
    tmp[p + 5], tmp[p + 9] = b1 + c1, b1 - c1
  end
  for i = 0, 3 do
    local base = i * 4
    local a1 = tmp[base + 1] + tmp[base + 3]
    local b1 = tmp[base + 1] - tmp[base + 3]
    local t1 = math.floor(tmp[base + 2] * SIN / 65536)
    local t2 = tmp[base + 4] + math.floor(tmp[base + 4] * COS / 65536)
    local c1 = t1 - t2
    t1 = tmp[base + 2] + math.floor(tmp[base + 2] * COS / 65536)
    t2 = math.floor(tmp[base + 4] * SIN / 65536)
    local d1 = t1 + t2
    out[base + 1] = math.floor((a1 + d1 + 4) / 8)
    out[base + 4] = math.floor((a1 - d1 + 4) / 8)
    out[base + 2] = math.floor((b1 + c1 + 4) / 8)
    out[base + 3] = math.floor((b1 - c1 + 4) / 8)
  end
  return out
end

return Transform
