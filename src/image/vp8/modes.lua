local Bool = dofile('src/image/vp8/bool.lua')
local Data = dofile('src/image/vp8/data.lua')

local Modes = {}

local KF_YMODE = { 145, 156, 163, 128 }
local KF_UVMODE = { 142, 114, 183 }
local YMODE_TREE = { -4, 2, 4, 6, 0, -1, -2, -3 }
local UVMODE_TREE = { 0, 2, -1, 4, -2, -3 }
local BMODE_TREE = { 0, 2, -1, 4, -2, 6, 8, 12, -3, 10, -5, -6, -4, 14, -7, 16, -8, -9 }
local MB_TO_B = { 0, 2, 3, 1 }
local B_PRED = 4

Modes.new = function(cols)
  local above = {}
  for i = 1, cols do
    above[i] = { y_mode = 0, bmodes = {} }
  end
  return { above = above, left = { y_mode = 0, bmodes = {} } }
end

local above_mode = function(this, above, b)
  if b < 5 then
    local mode = above.y_mode
    if mode ~= B_PRED then
      return MB_TO_B[mode + 1]
    end
    return above.bmodes[b + 12]
  end
  return this.bmodes[b - 4]
end

local left_mode = function(this, left, b)
  if b % 4 == 1 then
    local mode = left.y_mode
    if mode ~= B_PRED then
      return MB_TO_B[mode + 1]
    end
    return left.bmodes[b + 3]
  end
  return this.bmodes[b - 1]
end

local bmode = function(bool, a, l)
  local base = (a * 10 + l) * 9
  local i = 0
  repeat
    local bit = bool:get(Data.KF_BMODE:byte(base + math.floor(i / 2) + 1))
    i = BMODE_TREE[i + 1 + bit]
  until i <= 0
  return -i
end

Modes.decode = function(self, bool, col)
  local above = self.above[col]
  local left = self.left
  local this = { y_mode = Bool.tree(bool, YMODE_TREE, KF_YMODE), bmodes = {} }
  if this.y_mode == B_PRED then
    for b = 1, 16 do
      this.bmodes[b] = bmode(bool, above_mode(this, above, b), left_mode(this, left, b))
    end
  end
  this.uv_mode = Bool.tree(bool, UVMODE_TREE, KF_UVMODE)
  self.above[col], self.left = this, this
  return this
end

return Modes
