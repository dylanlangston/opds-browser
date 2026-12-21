local Models = dofile('src/models.lua')

eq(Models.type_label('application/epub+zip'), 'EPUB', 'epub')
eq(Models.type_label('application/pdf'), 'PDF', 'pdf')
eq(Models.type_label('application/x-mobipocket-ebook'), 'MOBI', 'mobi')
eq(Models.type_label('text/html; charset=utf-8'), 'HTML', 'mime parameters ignored')
eq(Models.type_label('application/atom+xml'), 'ATOM', 'suffix stripped')
eq(Models.type_label('image/jpeg'), 'JPEG', 'extension matching the subtype')
eq(Models.extension('application/epub+zip'), 'epub', 'extension from the mime database')
eq(Models.extension('application/octet-stream', 'https://x.org/a.fb2'), 'fb2', 'extension from the url')
eq(Models.type_label(nil), '', 'nil is safe')
eq(Models.type_label(''), '', 'empty is safe')
eq(Models.type_label(42), '', 'a non-string is safe')

local Mime = dofile('src/models/mime.lua')
eq(Mime.label('application/epub+zip'), 'EPUB', 'the mime module works on its own')
eq(Mime.extension('application/pdf'), 'pdf', 'extension directly')

local BookModule = dofile('src/models/book.lua')
local b = BookModule.from_entry({
  title = 'Solo',
  acquisitions = { { href = 'https://x/1.pdf', type = 'application/pdf' } },
})
eq(b.title, 'Solo', 'the book module builds a typed book')
eq(b.type, 'application/pdf', 'non-epub acquisition kept')
eq(
  BookModule.prefer({
    { href = 'a.pdf', type = 'application/pdf' },
    { href = 'b.epub', type = 'application/epub+zip' },
  }).href,
  'b.epub',
  'epub preferred'
)
eq(
  BookModule.prefer({
    { href = 'buy.epub', type = 'application/epub+zip', rel = 'http://opds-spec.org/acquisition/buy' },
    { href = 'free.pdf', type = 'application/pdf', rel = 'http://opds-spec.org/acquisition/open-access' },
  }).href,
  'free.pdf',
  'open access beats buy epub'
)
eq(
  BookModule.prefer({
    { href = 'sample.epub', type = 'application/epub+zip', rel = 'http://opds-spec.org/acquisition/sample' },
    { href = 'free.pdf', type = 'application/pdf', rel = 'http://opds-spec.org/acquisition' },
  }).href,
  'free.pdf',
  'generic acquisition beats sample epub'
)
eq(
  BookModule.prefer({
    {
      href = 'bad.html',
      type = 'text/html',
      rel = 'http://opds-spec.org/acquisition/buy',
      indirect = { 'application/epub+zip' },
    },
  }),
  nil,
  'indirect paywall page is never preferred'
)
