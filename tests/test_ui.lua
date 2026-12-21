local UI = dofile('src/ui.lua')

local font = {
  line_height = 20,
  measure = function(self, s)
    return #s * 10
  end,
}

eq(UI.short(font, 'abcdef', 60), 'abcdef', 'exactly fits')
eq(UI.short(font, 'abcdef', 55), 'ab…', 'cut at a whole character')
eq(UI.short(font, 'abc', 55), 'abc', 'short enough')

local mute = {
  line_height = 20,
  measure = function()
    return nil
  end,
}
eq(UI.width(mute, 'abc'), 0, 'a font that cannot measure falls back to zero')
eq(UI.short(mute, 'abcdef', 30), 'abcdef', 'short survives an unmeasurable font')
eq(#UI.wrap(mute, 'aa bb', 30), 1, 'wrap survives an unmeasurable font')
check(type(UI.scrolled(mute, 'abcdef', 30, 0)) == 'string', 'scrolled survives an unmeasurable font')
local drawn = {}
local surface_text = {
  text = function(_, x, _, s)
    drawn[#drawn + 1] = { x = x, s = s }
  end,
}
UI.text(surface_text, mute, 100, 0, 'hi', true)
eq(drawn[1].x, 100, 'right alignment is safe when the font cannot measure')

local lines = UI.wrap(font, 'aa bb cc', 50)
eq(#lines, 2, 'wrapped into two lines')
eq(lines[1], 'aa bb', 'first line')
eq(lines[2], 'cc', 'second line')
local paragraphs = UI.wrap(font, 'aa bb\n\ncc dd', 100)
eq(#paragraphs, 3, 'paragraph break adds a blank line')
eq(paragraphs[1], 'aa bb', 'first paragraph')
eq(paragraphs[2], '', 'blank separator line')
eq(paragraphs[3], 'cc dd', 'second paragraph')

eq(UI.scrolled(font, 'abcdef', 30, 0), 'abc', 'scroll start')
eq(UI.scrolled(font, 'abcdef', 30, 2), 'cde', 'scroll shifted')
local wrapped = UI.scrolled(font, 'abcd', 1000, 5)
check(wrapped:find('abcd', 1, true) ~= nil, 'scroll wraps into the next copy')
eq(UI.scrolled(font, '', 30, 3), '', 'empty is safe')

local a = function() end
local b = function() end
local hits = { { x = 0, y = 0, w = 10, h = 10, action = a }, { x = 20, y = 0, w = 10, h = 10, action = b } }
eq(UI.hit(hits, 5, 5).action, a, 'first hit')
eq(UI.hit(hits, 25, 5).action, b, 'second hit')
eq(UI.hit(hits, 15, 5), nil, 'gap')
eq(UI.hit(hits, 5, 50), nil, 'outside vertically')

local rects = {}
local surface = {
  size = function()
    return 100, 200
  end,
  rect = function(_, _, _, _, _, o)
    rects[#rects + 1] = o or {}
  end,
}
eq(UI.canvas(surface, false), surface, 'light mode draws on the raw surface')
local right = UI.canvas(surface, false, { left = 0, top = 0, right = 10, bottom = 5 })
ne(right, surface, 'a right or bottom inset still needs the proxy')
local rw, rh = right:size()
eq(rw, 90, 'the proxy width drops the right inset')
eq(rh, 195, 'the proxy height drops the bottom inset')
local dark = UI.canvas(surface, true)
dark:rect(0, 0, 10, 10)
eq(rects[1].color, 0, 'dark mode draws an outline in the background color')
dark:rect(0, 0, 10, 10, { fill = true })
eq(rects[2].color, 0, 'dark mode turns a filled ink area into paper')
dark:rect(0, 0, 10, 10, { fill = true, color = 0 })
eq(rects[3].color, 15, 'dark mode turns a filled paper area into ink')
UI.progress(dark, 0, 0, 100, 0.5)
ne(rects[4].color, rects[6].color, 'dark progress fill differs from its track')

local function short_ref(f, str, width)
  str = tostring(str or '')
  if (f:measure(str) or 0) <= width then
    return str
  end
  local ell = '…'
  local count = utf8.len(str) or #str
  for n = count - 1, 1, -1 do
    local cut = utf8.offset(str, n + 1)
    if cut then
      local trial = str:sub(1, cut - 1) .. ell
      if (f:measure(trial) or 0) <= width then
        return trial
      end
    end
  end
  return ell
end

local long = 'The United States Constitution and its amendments café'
for width = 0, 500, 17 do
  eq(UI.short(font, long, width), short_ref(font, long, width), 'short matches linear at ' .. width)
end

local function scrolled_ref(f, str, width, offset)
  str = tostring(str or '')
  if str == '' then
    return ''
  end
  local source = str .. '    ' .. str
  local start = utf8.offset(source, (offset or 0) + 1) or 1
  local out = ''
  local i = start
  while i <= #source do
    local nxt = utf8.offset(source, 2, i) or (#source + 1)
    local ch = source:sub(i, nxt - 1)
    if (f:measure(out .. ch) or 0) > width then
      break
    end
    out = out .. ch
    i = nxt
  end
  return out
end

for offset = 0, 6 do
  for width = 0, 240, 23 do
    eq(
      UI.scrolled(font, 'café au lait', width, offset),
      scrolled_ref(font, 'café au lait', width, offset),
      'scrolled matches linear at ' .. width .. ':' .. offset
    )
  end
end

local f1 = {
  measure = function()
    return 10
  end,
}
local f2 = {
  measure = function(_, str)
    return #str * 20
  end,
}
eq(UI.width(f1, 'x'), 10, 'width cached per font object')
eq(UI.width(f2, 'x'), 20, 'anonymous fonts do not share a width cache')
eq(UI.width(f1, 'x'), 10, 'cached width is stable')
eq(UI.short(f2, 'abcdef', 85), 'a…', 'short cached per font object')

local f3 = {
  measure = function(_, str)
    return #str * 10
  end,
}
eq(#UI.wrap(f3, 'aa bb cc', 50), 2, 'wrap before short caches a table')
eq(type(UI.short(f3, 'aa bb cc', 50)), 'string', 'short after wrap still returns a string')
local f4 = {
  measure = function(_, str)
    return #str * 10
  end,
}
eq(type(UI.short(f4, 'aa bb cc', 50)), 'string', 'short before wrap returns a string')
eq(#UI.wrap(f4, 'aa bb cc', 50), 2, 'wrap after short still returns lines')

local forwarded = nil
local extra_surface = {
  size = function()
    return 100, 200
  end,
  polyline = function(_, ...)
    forwarded = select('#', ...)
    return 'ok'
  end,
}
local extra_proxy = UI.canvas(extra_surface, true)
eq(extra_proxy:polyline({ 1, 2 }, { color = 0 }, 3, 4, 5, 6, 7), 'ok', 'proxy result passes through')
eq(forwarded, 7, 'proxy keeps extra arguments after color rewriting')
