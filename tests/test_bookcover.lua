local Frame = dofile('src/views/bookframe.lua')
local Bookcover = dofile('src/views/bookcover.lua')

local u32 = function(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local bytes = function(hex)
  hex = hex:gsub('%s+', '')
  return (hex:gsub('%x%x', function(pair)
    return string.char(tonumber(pair, 16))
  end))
end

for name, hex in pairs({
  ltr = Frame.LTR,
  rtl = Frame.RTL,
  dark_ltr = Frame.DARK_LTR,
  dark_rtl = Frame.DARK_RTL,
}) do
  local png = bytes(hex)
  eq(png:sub(1, 8), '\137PNG\r\n\26\n', name .. ' png signature')
  eq(u32(png, 17), Frame.W, name .. ' width')
  eq(u32(png, 21), Frame.H, name .. ' height')
  eq(png:byte(25), 8, name .. ' is 8-bit')
  eq(png:byte(26), 0, name .. ' is grayscale without alpha')
end

local window = Frame.WINDOW
for _, s in ipairs({ { 300, 398 }, { 452, 420 }, { 200, 200 }, { 480, 800 }, { 120, 160 } }) do
  local size = Bookcover.measure(s[1], s[2])
  check(size.width <= s[1] and size.height <= s[2], 'measure fits ' .. s[1] .. 'x' .. s[2])
  for _, rtl in ipairs({ false, true }) do
    local win = Bookcover.window({ x = 10, y = 20, width = size.width, height = size.height }, rtl)
    local l, r = window[1], window[3]
    if rtl then
      l, r = 1 - r, 1 - l
    end
    local eps = 1e-6
    check(win.x <= 10 + l * size.width + eps, 'window left is covered')
    check(win.x + win.w >= 10 + r * size.width - eps, 'window right is covered')
    check(win.y <= 20 + window[2] * size.height + eps, 'window top is covered')
    check(win.y + win.h >= 20 + window[4] * size.height - eps, 'window bottom is covered')
    check(win.w > 0 and win.h > 0, 'window is not empty')
  end
end

local size = Bookcover.measure(300, 398)
local ltr = Bookcover.window({ x = 0, y = 0, width = size.width, height = size.height }, false)
local rtl = Bookcover.window({ x = 0, y = 0, width = size.width, height = size.height }, true)
eq(ltr.w, rtl.w, 'mirrored window width')
eq(ltr.x + ltr.w, size.width - rtl.x, 'mirrored window x')
