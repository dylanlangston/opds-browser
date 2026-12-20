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
