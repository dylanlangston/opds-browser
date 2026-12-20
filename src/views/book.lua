local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local MODELS = dofile('src/models.lua')
local DOWNLOAD = dofile('src/viewmodels/download.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local BOOKCOVER = dofile('src/views/bookcover.lua')

local T = H.T
local View = {}

local M = UI.M
local header_opts = { back = CATALOG.back }

local add_hits = function(hits)
  for _, h in ipairs(hits or {}) do
    S.hits[#S.hits + 1] = h
  end
end

View.draw = function(g)
  local f = S.fonts
  local b = S.book
  local cover = b.cover ~= '' and S.covers[b.cover]
  if S.cover_full and cover then
    local scale = math.min(S.w / cover.width, S.h / cover.height)
    local fw, fh = math.floor(cover.width * scale), math.floor(cover.height * scale)
    g:image(cover, math.floor((S.w - fw) / 2), math.floor((S.h - fh) / 2), { w = fw, h = fh })
    local bx = S.rtl and (S.w - M - 40) or M
    UI.back_button(g, bx, UI.TOP, S.rtl)
    S.hits[#S.hits + 1] = { x = bx, y = UI.TOP, w = 40, h = 40, action = CATALOG.back }
    S.hits[#S.hits + 1] = {
      x = 0,
      y = 0,
      w = S.w,
      h = S.h,
      action = function()
        S.cover_full = nil
        H.invalidate()
      end,
    }
    return
  end
  local band = 60
  local foot = S.h - band
  local top, bottom = UI.HEAD + 12, foot - 4
  local edge = S.rtl and (S.w - M) or M
  local book = BOOKCOVER.measure(S.w - 2 * M, 420)
  local title_lines = UI.wrap(f.large, b.title, S.w - 2 * M)
  local summary_lines = UI.wrap(f.small, b.summary, S.w - 2 * M)
  local meta = MODELS.type_label(b.type)
  if b.length > 0 then
    meta = meta .. '   ' .. math.floor(b.length / 1024) .. ' KB'
  end
  local content = (book and book.height + 20 or 0)
    + #title_lines * (f.large.line_height + 2)
    + (b.author ~= '' and f.medium.line_height + 6 or 0)
    + (meta ~= '' and f.small.line_height or 0)
    + 18
    + #summary_lines * f.small.line_height
  local viewport = bottom - top
  local max_scroll = math.max(0, content - viewport)
  S.book_scroll = math.max(0, math.min(S.book_scroll or 0, max_scroll))
  local offset = S.book_scroll
  local y = top - offset
  local rule = function(before, after)
    local ly = y + before
    if ly > top and ly < bottom then
      g:line(M, ly, S.w - M, ly)
    end
    y = y + before + after
  end

  if book then
    if y + book.height > top then
      local _, rect =
        BOOKCOVER.draw(g, cover, math.floor((S.w - book.width) / 2), y, book, b.title, b.author, S.rtl)
      if rect and cover then
        S.hits[#S.hits + 1] = {
          x = rect.x,
          y = rect.y,
          w = rect.w,
          h = rect.h,
          action = function()
            if cover then
              S.cover_full = true
              H.invalidate()
            end
          end,
        }
      end
    end
    y = y + book.height
    rule(8, 12)
  end
  for _, line in ipairs(title_lines) do
    if y + f.large.line_height > top then
      UI.text(g, f.large, edge, y, line, S.rtl)
    end
    y = y + f.large.line_height + 2
  end
  if b.author ~= '' then
    if y + f.medium.line_height > top then
      UI.text(g, f.medium, edge, y + 2, T('book.by', { author = b.author }), S.rtl)
    end
    y = y + f.medium.line_height + 6
  end
  if meta ~= '' then
    if y + f.small.line_height > top then
      UI.text(g, f.small, edge, y, UI.short(f.small, meta, S.w - 2 * M), S.rtl)
    end
    y = y + f.small.line_height
  end
  rule(6, 12)
  for _, line in ipairs(summary_lines) do
    if y + f.small.line_height > bottom then
      break
    end
    if y + f.small.line_height > top then
      UI.text(g, f.small, edge, y, line, S.rtl)
    end
    y = y + f.small.line_height
  end

  if max_scroll > 0 then
    S.hits[#S.hits + 1] = {
      x = 0,
      y = top,
      w = S.w,
      h = viewport,
      scroll = function(dy)
        S.book_scroll = math.max(0, math.min((S.book_scroll or 0) + dy, max_scroll))
        H.invalidate()
      end,
    }
    local thumb = math.max(12, math.floor(viewport * viewport / content))
    local ty = top + math.floor((viewport - thumb) * offset / max_scroll)
    g:rect(S.w - 6, top, 2, viewport)
    g:rect(S.w - 7, ty, 4, thumb, { fill = true })
  end

  g:rect(0, 0, S.w, UI.HEAD, { fill = true, color = 0 })
  add_hits(UI.header(g, f, b.title, header_opts))

  local bx, by, bw = M, foot + 8, S.w - 2 * M
  g:line(0, foot, S.w, foot)
  UI.shade(g, 0, foot + 1, S.w, band - 1, 5)
  if S.download and S.download.status == 'running' then
    local ratio = S.download.total > 0 and math.min(S.download.bytes / S.download.total, 1) or 0
    g:rect(bx, by, bw, 44, { radius = 22, fill = true, color = 0 })
    g:rect(bx, by, bw, 44, { radius = 22, line_width = UI.LINE })
    local track_x, track_w = bx + 16, bw - 120
    g:rect(track_x, by + 14, track_w, 16, { radius = 8 })
    if ratio > 0 then
      g:rect(track_x, by + 14, math.max(math.floor(track_w * ratio), 8), 16, { radius = 8, fill = true })
    end
    UI.text(g, f.medium, bx + bw - 16, by + 10, math.floor(ratio * 100) .. '%', true)
  else
    UI.button(g, f, bx, by, bw, 44, T('book.download'), { radius = 22 })
  end
  S.hits[#S.hits + 1] = { x = bx, y = by, w = bw, h = 44, action = DOWNLOAD.start }
end

return View
