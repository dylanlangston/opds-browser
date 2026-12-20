local C = VENDOR.Caelum

local Book = C.struct('Book')({
  title = C.string(''),
  author = C.string(''),
  summary = C.string(''),
  cover = C.string(''),
  href = C.string(''),
  type = C.string(''),
  length = C.int(0),
})

local prefer = function(acquisitions)
  for _, a in ipairs(acquisitions) do
    if (a.type or ''):find('epub', 1, true) then
      return a
    end
  end
  return acquisitions[1]
end

local from_entry = function(entry)
  local a = prefer(entry.acquisitions or {}) or {}
  return Book:new({
    title = entry.title or '',
    author = entry.author or '',
    summary = entry.summary or '',
    cover = entry.cover or '',
    href = a.href or '',
    type = a.type or '',
    length = math.floor(tonumber(a.length) or 0),
  })
end

return { Book = Book, prefer = prefer, from_entry = from_entry }
