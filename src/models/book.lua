local C = VENDOR.Caelum
local Acquisition = dofile('src/opds/acquisition.lua')

local Book = C.struct('Book')({
  title = C.string(''),
  author = C.string(''),
  summary = C.string(''),
  summary_url = C.string(''),
  cover = C.string(''),
  href = C.string(''),
  type = C.string(''),
  length = C.int(0),
})

local prefer = function(acquisitions)
  local best, best_rank, best_epub
  for _, a in ipairs(acquisitions or {}) do
    if not Acquisition.unsupported(a) then
      local rank = Acquisition.rank(a)
      local epub = (a.type or ''):lower():find('epub', 1, true) ~= nil
      if not best or rank < best_rank or (rank == best_rank and epub and not best_epub) then
        best, best_rank, best_epub = a, rank, epub
      end
    end
  end
  return best
end

local from_entry = function(entry)
  local a = prefer(entry.acquisitions or {}) or {}
  return Book:new({
    title = entry.title or '',
    author = entry.author or '',
    summary = entry.summary or '',
    summary_url = entry.summary_url or '',
    cover = entry.cover or '',
    href = a.href or '',
    type = a.type or '',
    length = math.floor(tonumber(a.length) or 0),
  })
end

return { Book = Book, prefer = prefer, from_entry = from_entry }
