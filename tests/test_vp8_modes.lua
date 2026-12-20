-- 4x4 intra prediction vectors from the RFC 6386 reference decoder (predict.c).
-- Edge: above 100..190, above-left 100, left 50 60 70 80.
local Plane = dofile('src/image/vp8/plane.lua')
local Sub = dofile('src/image/vp8/submodes.lua')

local EXPECT = {
  [0] = '95 95 95 95 95 95 95 95 95 95 95 95 95 95 95 95',
  [1] = '60 70 80 90 70 80 90 100 80 90 100 110 90 100 110 120',
  [2] = '110 120 130 140 110 120 130 140 110 120 130 140 110 120 130 140',
  [3] = '65 65 65 65 60 60 60 60 70 70 70 70 78 78 78 78',
  [4] = '120 130 140 150 130 140 150 160 140 150 160 170 150 160 170 178',
  [5] = '90 110 120 130 65 90 110 120 60 65 90 110 70 60 65 90',
  [6] = '105 115 125 135 90 110 120 130 65 105 115 125 60 90 110 120',
  [7] = '115 125 135 145 120 130 140 150 125 135 145 160 130 140 150 170',
  [8] = '75 90 110 120 55 65 75 90 65 60 55 65 75 70 65 60',
  [9] = '55 60 65 70 65 70 75 78 75 78 80 80 80 80 80 80',
}

local P = Plane.new(32, 32)
local x0, y0 = 8, 8
local above = { 100, 110, 120, 130, 140, 150, 160, 170, 180, 190 }
local left = { 50, 60, 70, 80 }
Plane.put(P, x0 - 1, y0 - 1, above[1])
for i = 0, 7 do
  Plane.put(P, x0 + i, y0 - 1, above[i + 2])
end
for i = 0, 3 do
  Plane.put(P, x0 - 1, y0 + i, left[i + 1])
end

for mode = 0, 9 do
  Sub.predict(P, x0, y0, mode)
  local out = {}
  for y = 0, 3 do
    for x = 0, 3 do
      out[#out + 1] = tostring(Plane.get(P, x0 + x, y0 + y))
    end
  end
  eq(table.concat(out, ' '), EXPECT[mode], 'mode ' .. mode)
end
