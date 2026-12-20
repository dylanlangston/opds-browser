local Plane = dofile('src/image/vp8/plane.lua')

local Sub = {}

local get, put = Plane.get, Plane.put

local avg2 = function(a, b)
  return math.floor((a + b + 1) / 2)
end

local avg3 = function(a, b, c)
  return math.floor((a + b + b + c + 2) / 4)
end

local clamp = function(v)
  if v < 0 then
    return 0
  elseif v > 255 then
    return 255
  end
  return v
end

-- 4x4 luma intra prediction. A is the above row (A[-1] is above-left),
-- L is the left column (L[-1] is above-left too). Modes follow the VP8
-- enum: 0 DC, 1 TM, 2 VE, 3 HE, 4 LD, 5 RD, 6 VR, 7 VL, 8 HD, 9 HU.
Sub.predict = function(P, x0, y0, mode)
  local A, L, o = {}, {}, {}
  A[-1] = get(P, x0 - 1, y0 - 1)
  L[-1] = A[-1]
  for i = 0, 7 do
    A[i] = get(P, x0 + i, y0 - 1)
  end
  for i = 0, 3 do
    L[i] = get(P, x0 - 1, y0 + i)
  end
  local row = function(y, a, b, c, d)
    o[y * 4], o[y * 4 + 1], o[y * 4 + 2], o[y * 4 + 3] = a, b, c, d
  end
  if mode == 0 then
    local v = 4
    for i = 0, 3 do
      v = v + A[i] + L[i]
    end
    v = math.floor(v / 8)
    for i = 0, 15 do
      o[i] = v
    end
  elseif mode == 1 then
    for y = 0, 3 do
      row(
        y,
        clamp(L[y] + A[0] - A[-1]),
        clamp(L[y] + A[1] - A[-1]),
        clamp(L[y] + A[2] - A[-1]),
        clamp(L[y] + A[3] - A[-1])
      )
    end
  elseif mode == 2 then
    local v = {}
    for i = 0, 3 do
      v[i] = avg3(A[i - 1], A[i], A[i + 1])
    end
    for y = 0, 3 do
      row(y, v[0], v[1], v[2], v[3])
    end
  elseif mode == 3 then
    for y = 0, 3 do
      local v = y < 3 and avg3(L[y - 1], L[y], L[y + 1]) or avg3(L[2], L[3], L[3])
      row(y, v, v, v, v)
    end
  elseif mode == 4 then
    local p = {}
    for i = 0, 5 do
      p[i] = avg3(A[i], A[i + 1], A[i + 2])
    end
    p[6] = avg3(A[6], A[7], A[7])
    row(0, p[0], p[1], p[2], p[3])
    row(1, p[1], p[2], p[3], p[4])
    row(2, p[2], p[3], p[4], p[5])
    row(3, p[3], p[4], p[5], p[6])
  elseif mode == 5 then
    local p0 = avg3(L[0], A[-1], A[0])
    local p1 = avg3(A[-1], A[0], A[1])
    local p2 = avg3(A[0], A[1], A[2])
    local p3 = avg3(A[1], A[2], A[3])
    local p4 = avg3(L[1], L[0], A[-1])
    local p5 = avg3(L[2], L[1], L[0])
    local p6 = avg3(L[3], L[2], L[1])
    row(0, p0, p1, p2, p3)
    row(1, p4, p0, p1, p2)
    row(2, p5, p4, p0, p1)
    row(3, p6, p5, p4, p0)
  elseif mode == 6 then
    local r0 = {}
    local r1 = {}
    for i = 0, 3 do
      r0[i] = avg2(A[i - 1], A[i])
      r1[i] = avg3(A[i - 1], A[i], A[i + 1])
    end
    row(1, avg3(L[0], A[-1], A[0]), r1[0], r1[1], r1[2])
    row(0, r0[0], r0[1], r0[2], r0[3])
    row(2, avg3(L[1], L[0], A[-1]), r0[0], r0[1], r0[2])
    row(3, avg3(L[2], L[1], L[0]), avg3(L[0], A[-1], A[0]), r1[0], r1[1])
  elseif mode == 7 then
    local r0 = {}
    local r1 = {}
    for i = 0, 3 do
      r0[i] = avg2(A[i], A[i + 1])
      r1[i] = avg3(A[i], A[i + 1], A[i + 2])
    end
    row(0, r0[0], r0[1], r0[2], r0[3])
    row(1, r1[0], r1[1], r1[2], r1[3])
    row(2, r0[1], r0[2], r0[3], avg3(A[4], A[5], A[6]))
    row(3, r1[1], r1[2], r1[3], avg3(A[5], A[6], A[7]))
  elseif mode == 8 then
    local p = {}
    p[0], p[1] = avg2(L[0], A[-1]), avg3(L[0], A[-1], A[0])
    p[2], p[3] = avg3(A[-1], A[0], A[1]), avg3(A[0], A[1], A[2])
    p[4], p[5] = avg2(L[1], L[0]), avg3(L[1], L[0], A[-1])
    p[6], p[7] = avg2(L[2], L[1]), avg3(L[2], L[1], L[0])
    p[8], p[9] = avg2(L[3], L[2]), avg3(L[3], L[2], L[1])
    row(0, p[0], p[1], p[2], p[3])
    row(1, p[4], p[5], p[0], p[1])
    row(2, p[6], p[7], p[4], p[5])
    row(3, p[8], p[9], p[6], p[7])
  else
    local l0, l1, l2, l3 = L[0], L[1], L[2], L[3]
    row(0, avg2(l0, l1), avg3(l0, l1, l2), avg2(l1, l2), avg3(l1, l2, l3))
    row(1, avg2(l1, l2), avg3(l1, l2, l3), avg2(l2, l3), avg3(l2, l3, l3))
    row(2, avg2(l2, l3), avg3(l2, l3, l3), l3, l3)
    row(3, l3, l3, l3, l3)
  end
  for y = 0, 3 do
    for x = 0, 3 do
      put(P, x0 + x, y0 + y, o[y * 4 + x])
    end
  end
end

return Sub
