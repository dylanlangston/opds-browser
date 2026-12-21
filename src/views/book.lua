local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local UI = dofile('src/ui.lua')
local MODELS = dofile('src/models.lua')
local DOWNLOAD = dofile('src/viewmodels/download.lua')
local CATALOG = dofile('src/viewmodels/catalog.lua')
local BOOKCOVER = dofile('src/views/bookcover.lua')
local COVERFULL = dofile('src/viewmodels/coverfull.lua')

local T = H.T
local View = {}

local M = UI.M
local header_opts = { back = CATALOG.back }

local add_hits = function(hits)
  for _, h in ipairs(hits or {}) do
    S.hits[#S.hits + 1] = h
  end
end

local clamp_center = function()
  local fw, fh = S.cover_fw, S.cover_fh
  if not fw or fw <= 0 then
    return
  end
  local zoom = S.cover_zoom or 1
  local dw, dh = fw * zoom, fh * zoom
  local cx, cy = S.cover_cx or 0.5, S.cover_cy or 0.5
  local minx = dw > S.w and S.w / (2 * dw) or 0.5
  local maxx = dw > S.w and 1 - S.w / (2 * dw) or 0.5
  local miny = dh > S.h and S.h / (2 * dh) or 0.5
  local maxy = dh > S.h and 1 - S.h / (2 * dh) or 0.5
  S.cover_cx = math.max(minx, math.min(maxx, cx))
  S.cover_cy = math.max(miny, math.min(maxy, cy))
end

local close_full = function()
  S.cover_full = nil
  S.cover_zoom, S.cover_cx, S.cover_cy = 1, 0.5, 0.5
  H.invalidate()
end

local disabled_button = function(g, f, bx, by, bw, label)
  UI.shade(g, bx, by, bw, 44, 12)
  g:rect(bx, by, bw, 44, { radius = 22, line_width = UI.LINE })
  UI.text(
    g,
    f.medium,
    bx + math.floor((bw - UI.width(f.medium, label)) / 2),
    by + math.floor((44 - f.medium.line_height) / 2) + 1,
    label,
    false,
    true
  )
end

View.draw = function(g)
  local f = S.fonts
  local b = S.book
  local cover = b.cover ~= '' and S.covers[b.cover] or nil
  local page_cover = S.cover_hires or cover
  if S.cover_full and page_cover then
    local zoom = S.cover_zoom or 1
    local scale = math.min(S.w / page_cover.width, S.h / page_cover.height)
    local fw, fh = math.floor(page_cover.width * scale), math.floor(page_cover.height * scale)
    S.cover_fw, S.cover_fh = fw, fh
    local x0, y0 = math.floor((S.w - fw) / 2), math.floor((S.h - fh) / 2)
    local dx, dy, dw, dh = x0, y0, fw, fh
    if zoom > 1 then
      clamp_center()
      dw, dh = math.floor(fw * zoom), math.floor(fh * zoom)
      dx = math.floor(S.w / 2 - (S.cover_cx or 0.5) * dw)
      dy = math.floor(S.h / 2 - (S.cover_cy or 0.5) * dh)
    end
    S.cover_dw, S.cover_dh = dw, dh
    g:image(page_cover, dx, dy, { w = dw, h = dh })
    if S.cover_hires_loading and not S.cover_hires then
      local label = T('nav.loading')
      UI.text(g, f.small, math.floor((S.w - UI.width(f.small, label)) / 2), S.h - 30, label, false, true)
    elseif zoom > 1 then
      local label = tostring(zoom) .. 'x'
      UI.text(g, f.small, S.w - M - UI.width(f.small, label), S.h - 30, label, false, true)
    end
    local bx = S.rtl and (S.w - M - 40) or M
    UI.back_button(g, bx, UI.TOP, S.rtl)
    S.hits[#S.hits + 1] = { x = bx, y = UI.TOP, w = 40, h = 40, action = CATALOG.back }
    S.hits[#S.hits + 1] = {
      x = 0,
      y = 0,
      w = S.w,
      h = S.h,
      pan = function(dx_pan, dy_pan)
        if (S.cover_zoom or 1) <= 1 then
          return
        end
        S.cover_cx = (S.cover_cx or 0.5) - dx_pan / (S.cover_dw or 1)
        S.cover_cy = (S.cover_cy or 0.5) - dy_pan / (S.cover_dh or 1)
        clamp_center()
        H.invalidate()
      end,
      action = function(tap_x, tap_y)
        local z = S.cover_zoom or 1
        if z > 1 then
          S.cover_zoom, S.cover_cx, S.cover_cy = 1, 0.5, 0.5
          H.invalidate()
          return
        end
        local tx, ty = tap_x or 0, tap_y or 0
        if tx >= x0 and tx < x0 + fw and ty >= y0 and ty < y0 + fh then
          S.cover_zoom = 2
          S.cover_cx = (tx - x0) / fw
          S.cover_cy = (ty - y0) / fh
          S.cover_fw, S.cover_fh = fw, fh
          clamp_center()
        else
          close_full()
        end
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
  local summary = b.summary
  if summary == '' and S.book_summary_loading then
    summary = T('nav.loading')
  end
  local summary_lines = UI.wrap(f.small, summary, S.w - 2 * M)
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
  S.book_max_scroll = max_scroll
  S.book_viewport = viewport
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
        BOOKCOVER.draw(g, page_cover, math.floor((S.w - book.width) / 2), y, book, b.title, b.author, S.rtl)
      if rect and page_cover then
        S.hits[#S.hits + 1] = {
          x = rect.x,
          y = rect.y,
          w = rect.w,
          h = rect.h,
          action = function()
            if page_cover then
              S.cover_full = true
              S.cover_zoom, S.cover_cx, S.cover_cy = 1, 0.5, 0.5
              COVERFULL.load(b.cover)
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
    if line ~= '' and y + f.small.line_height > top then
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
  elseif b.href == '' and S.book_links_loading then
    disabled_button(g, f, bx, by, bw, T('nav.loading'))
  elseif b.href == '' then
    disabled_button(g, f, bx, by, bw, T('book.download'))
  else
    UI.button(g, f, bx, by, bw, 44, T('book.download'), { radius = 22 })
    S.hits[#S.hits + 1] = { x = bx, y = by, w = bw, h = 44, action = DOWNLOAD.start }
  end
end

return View
