local Images = {}

local SUPPORTED = {
  ['image/jpeg'] = true,
  ['image/jpg'] = true,
  ['image/png'] = true,
  ['image/gif'] = true,
  ['image/webp'] = true,
  ['image/svg+xml'] = true,
}

local EXTENSIONS = {
  jpg = 'image/jpeg',
  jpeg = 'image/jpeg',
  png = 'image/png',
  gif = 'image/gif',
  webp = 'image/webp',
  svg = 'image/svg+xml',
}

local media_type = function(link)
  local raw = type(link.type) == 'string' and link.type:lower() or ''
  local declared = raw:match('^%s*([^;%s]+)')
  if declared and declared ~= '' then
    return declared
  end
  local path = type(link.href) == 'string' and (link.href:match('^[^?#]+') or '') or ''
  local ext = path:match('%.([%w]+)$')
  return ext and EXTENSIONS[ext:lower()] or ''
end

local area = function(link)
  if not link.width or not link.height or link.width <= 0 or link.height <= 0 then
    return 0
  end
  return link.width * link.height
end

Images.select = function(images)
  local supported = {}
  for _, link in ipairs(images or {}) do
    if link.href and SUPPORTED[media_type(link)] then
      supported[#supported + 1] = link
    end
  end
  if #supported == 0 then
    return nil, nil
  end
  local full, thumb
  local full_area, thumb_area = -1, nil
  for _, link in ipairs(supported) do
    local a = area(link)
    if a > full_area then
      full, full_area = link, a
    end
    if a > 0 and (thumb == nil or a < thumb_area) then
      thumb, thumb_area = link, a
    end
  end
  full = full or supported[1]
  thumb = thumb or full
  return full.href, thumb.href
end

Images.media_type = media_type

return Images
