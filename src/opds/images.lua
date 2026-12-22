local DataURL = dofile('src/image/dataurl.lua')

local Images = {}

local type_base = function(t)
  local base = tostring(t or ''):match('^([^;]*)') or ''
  return base:lower():match('^%s*(.-)%s*$')
end

local RASTER = {
  ['image/gif'] = true,
  ['image/jpeg'] = true,
  ['image/jpg'] = true,
  ['image/png'] = true,
  ['image/webp'] = true,
  ['image/bmp'] = true,
  ['image/x-ms-bmp'] = true,
}

local VECTOR = {
  ['image/svg+xml'] = true,
}

local EXT_MIME = {
  jpg = 'image/jpeg',
  jpeg = 'image/jpeg',
  png = 'image/png',
  gif = 'image/gif',
  webp = 'image/webp',
  bmp = 'image/bmp',
  svg = 'image/svg+xml',
}

local image_ok = function(href)
  if not href then
    return false
  end
  if href:lower():match('^https?://') then
    return true
  end
  local mime = DataURL.mime(href)
  return mime ~= nil and mime:sub(1, 6) == 'image/'
end

local image_mime = function(l)
  local mime = type_base(l.type)
  if mime ~= '' then
    return mime
  end
  local href = tostring(l.href or '')
  local data_mime = DataURL.mime(href)
  if data_mime and data_mime ~= '' then
    return data_mime
  end
  local path = href:match('^[^?#]*') or href
  local ext = path:match('%.([%w]+)$')
  return ext and EXT_MIME[ext:lower()] or nil
end

local image_rank = function(l)
  local mime = image_mime(l)
  if RASTER[mime] then
    return 1
  end
  if VECTOR[mime] or mime == nil or mime == '' then
    return 2
  end
  return 3
end

Images.of = function(links)
  local images = {}
  for _, l in ipairs(links) do
    if image_ok(l.href) then
      images[#images + 1] = l
    end
  end
  local pick = function(rel)
    local best, best_rank
    for _, l in ipairs(images) do
      if l.rel == rel then
        local rank = image_rank(l)
        if not best or rank < best_rank then
          best, best_rank = l, rank
        end
      end
    end
    return best, best_rank
  end
  local full, full_rank = pick('http://opds-spec.org/image')
  local thumb, thumb_rank = pick('http://opds-spec.org/image/thumbnail')
  local cover = full or thumb
  if full and thumb and full_rank > 1 and thumb_rank <= 1 then
    cover = thumb
  end
  return cover and cover.href, thumb and thumb.href
end

return Images
