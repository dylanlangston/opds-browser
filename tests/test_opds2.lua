local OPDS = dofile('src/opds.lua')
local OPDS2 = dofile('src/opds2.lua')
local Json = dofile('src/opds/json.lua')

local function fixture(name)
  local f = assert(io.open('fixtures/' .. name, 'rb'))
  local s = f:read('a')
  f:close()
  return s
end

local base = 'https://example.org/opds/'

local minimal = assert(OPDS.parse_json(fixture('opds2_minimal.json'), 'https://min.example/opds'))
eq(minimal.title, 'Minimal OPDS 2', 'minimal feed title')
eq(#minimal.entries, 1, 'minimal feed publication')
eq(minimal.entries[1].title, 'Plain Book', 'minimal book title')
eq(minimal.entries[1].author, 'Solo Writer', 'minimal book author')
eq(minimal.entries[1].acquisitions[1].href, 'https://min.example/book.epub', 'minimal book acquisition')
eq(minimal.entries[1].cover, nil, 'minimal book has no cover')

local auto = assert(OPDS.parse(fixture('opds2_minimal.json'), 'https://min.example/opds'))
eq(auto.title, 'Minimal OPDS 2', 'shared parse sniffs JSON automatically')

local feed = assert(OPDS.parse_json(fixture('opds2_feed.json'), base))
eq(feed.title, 'OPDS 2 Test Catalog', 'feed title')
eq(feed.subtitle, 'Shelf', 'feed subtitle')
eq(feed.number_of_items, 123, 'numberOfItems metadata')
eq(feed.items_per_page, 25, 'itemsPerPage metadata')
eq(feed.current_page, 2, 'currentPage metadata')
eq(feed.self, 'https://example.org/opds/', 'self link resolved')
eq(feed.prev, 'https://example.org/opds/?page=1', 'rel array previous link')
eq(feed.first, 'https://example.org/opds/?page=1', 'rel array first link')
eq(feed.next, 'https://example.org/opds/?page=3', 'next link resolved')
eq(feed.last, 'https://example.org/opds/?page=5', 'last link resolved')
eq(feed.search, 'https://example.org/opds/search{?query,title}', 'search template resolved')
eq(feed.search_type, 'application/opds+json', 'search type kept')
eq(feed.search_templated, true, 'search templated flag kept')
eq(
  OPDS.search_url(feed, 'a b', { title = 'Whale' }),
  'https://example.org/opds/search?query=a%20b&title=Whale',
  'search template expands query and extra params'
)
eq(
  OPDS.search_url(feed, 'a b'),
  'https://example.org/opds/search?query=a%20b',
  'search template omits absent params'
)
eq(
  OPDS.search_url({ search = 'https://x.org/find{?query,lang}' }, 'alice', { lang = 'en' }),
  'https://x.org/find?query=alice&lang=en',
  'simple additional search params'
)
eq(
  OPDS.search_url({ search = 'https://x.org/find?q={searchTerms}' }, 'a b&c'),
  'https://x.org/find?q=a%20b%26c',
  'opds1 searchTerms template remains intact'
)
eq(
  OPDS.search_url({ search = 'https://x.org/find?q=%s' }, 'a b'),
  'https://x.org/find?q=a%20b',
  'opds1 percent-s template remains intact'
)

eq(#feed.entries, 7, 'navigation, publications and groups are flattened')
local new_nav, popular = feed.entries[1], feed.entries[2]
eq(new_nav.title, 'New Publications', 'navigation title')
eq(new_nav.navigation, 'https://example.org/new', 'absolute navigation path resolved')
eq(#new_nav.acquisitions, 0, 'navigation is not an acquisition')
eq(popular.navigation, 'https://example.org/opds/popular', 'relative navigation path resolved')

local moby = feed.entries[3]
eq(moby.title, 'Moby-Dick', 'publication title')
eq(moby.author, 'Herman Melville', 'string author')
eq(moby.id, 'urn:isbn:978031600000X', 'identifier')
eq(moby.summary, 'A whale of a tale.', 'description')
eq(#moby.acquisitions, 1, 'paid, indirect and preview links are filtered behind direct download')
local acq = moby.acquisitions[1]
eq(acq.href, 'https://example.org/books/moby.epub', 'acquisition href resolved')
eq(acq.type, 'application/epub+zip', 'acquisition type')
eq(tonumber(acq.length), 1234, 'acquisition length kept')
eq(acq.kind, 'download', 'legacy open-access mapped to download')
eq(moby.cover, 'https://example.org/covers/moby.jpg', 'largest raster image is full cover')
eq(moby.cover_thumb, 'https://example.org/covers/moby-small.png', 'smallest raster image is thumbnail')
check(moby.cover ~= moby.cover_thumb, 'cover and thumbnail differ')
check(moby.cover:find('avif', 1, true) == nil, 'unsupported image format is not selected')

local multi = feed.entries[4]
eq(multi.author, 'Ann Author, Bob Writer', 'author array joined')
eq(multi.id, 'urn:uuid:1111', 'uuid identifier')
eq(multi.summary, 'Fallback summary', 'fallback summary field')
eq(#multi.acquisitions, 1, 'rel array acquisition kept')
eq(multi.acquisitions[1].href, 'https://example.org/opds/multi.epub', 'relative acquisition resolved')
eq(multi.acquisitions[1].kind, 'download', 'download rel wins in rel array')
eq(multi.acquisitions[1].price, 0, 'zero price parsed')

local nulls = feed.entries[5]
eq(nulls.author, '', 'null author is blank')
eq(nulls.summary, '', 'null description is blank')
eq(nulls.cover, nil, 'avif-only cover is ignored')
check(#nulls.acquisitions >= 1, 'paid or borrow kept when no usable acquisition exists')
local borrow = nulls.acquisitions[1]
eq(borrow.kind, 'borrow', 'borrow relation parsed')
eq(borrow.href, 'https://example.org/borrow.epub', 'borrow href resolved')
local buy = nulls.acquisitions[2]
eq(buy.kind, 'buy', 'buy relation parsed')
eq(buy.price, 3, 'price object value parsed')
eq(buy.currency, 'USD', 'price currency parsed')

local grouped_nav = feed.entries[6]
eq(grouped_nav.title, 'Grouped Nav', 'group navigation entry')
eq(grouped_nav.navigation, 'https://example.org/grouped', 'group navigation resolved')
local grouped_book = feed.entries[7]
eq(grouped_book.title, 'Grouped Book', 'group publication entry')
eq(grouped_book.author, 'Group Author', 'group publication author object')
eq(grouped_book.acquisitions[1].kind, 'acquisition', 'legacy acquisition relation')
eq(grouped_book.cover, 'https://example.org/g.png', 'single image used as cover and thumbnail')
eq(grouped_book.cover_thumb, 'https://example.org/g.png', 'single image is reusable thumbnail')
eq(feed.images[1].href, 'https://example.org/logo.png', 'root images collection kept')
eq(feed.facets, nil, 'facets are ignored safely')

local pub_base = 'https://pub.example/opds/book.json'
local pub_feed = assert(OPDS2.parse(fixture('opds2_publication.json'), pub_base))
eq(pub_feed.title, 'Standalone Book', 'standalone publication feed title')
eq(#pub_feed.entries, 1, 'standalone publication is a one-entry feed')
local pub = pub_feed.entries[1]
eq(pub.title, 'Standalone Book', 'standalone title')
eq(pub.author, 'Standalone Author', 'standalone author')
eq(pub.summary, 'Solo publication document', 'standalone description')
eq(pub.id, 'urn:uuid:2222', 'standalone identifier')
eq(pub.acquisitions[1].href, 'https://pub.example/opds/book.epub', 'standalone relative acquisition')
eq(pub.cover, 'https://pub.example/opds/cover.jpg', 'standalone relative cover')
local forced_pub =
  assert(OPDS2.parse(fixture('opds2_publication.json'), pub_base, nil, { publication = true }))
eq(#forced_pub.entries, 1, 'publication media type forces standalone parsing')

local preview_only = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Preview"},"publications":[{"metadata":{"title":"Sample"},
"links":[{"rel":"preview","href":"/sample.epub","type":"application/epub+zip"}]}]}
]],
  'https://x.org/'
))
eq(preview_only.entries[1].acquisitions[1].kind, 'preview', 'preview kept when it is all that exists')

local props_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Props"},"publications":[
 {"metadata":{"title":"Props Book"},
  "links":[
   {"rel":"buy","href":"/buy","type":"text/html","properties":{
     "price":{"currency":"EUR","value":4.99},
     "indirectAcquisition":[{"type":"application/epub+zip","child":[{"type":"application/pdf"}]}]
   }}]},
 {"metadata":{"title":"Numeric Price"},"links":[
  {"rel":"subscribe","href":"/sub","type":"application/epub+zip","properties":{"price":"2.5"}}
 ]},
 {"metadata":{"title":"Simplified Subscribe"},"links":[
  {"rel":"subscribe","href":"/sub2","type":"application/epub+zip"}
 ]}
]}
]],
  'https://x.org/'
))
local paid = props_feed.entries[1].acquisitions[1]
eq(paid.kind, 'buy', 'buy kind kept as fallback')
eq(paid.price, 4.99, 'price value')
eq(paid.currency, 'EUR', 'price currency')
eq(paid.paid, true, 'paid flag')
eq(paid.html, true, 'html flag')
eq(paid.indirect, true, 'indirect flag')
eq(paid.indirect_acquisition[1].type, 'application/epub+zip', 'indirect acquisition type')
eq(paid.indirect_acquisition[1].child[1].type, 'application/pdf', 'nested indirect acquisition')
local numeric = props_feed.entries[2].acquisitions[1]
eq(numeric.kind, 'subscribe', 'simplified subscribe relation')
eq(numeric.price, 2.5, 'numeric-string price parsed')
eq(props_feed.entries[3].acquisitions[1].kind, 'subscribe', 'subscribe relation parsed')

local rel_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Rels"},"publications":[
 {"metadata":{"title":"Borrow"},"links":[{"rel":"http://opds-spec.org/acquisition/borrow","href":"/b","type":"application/epub+zip"}]},
 {"metadata":{"title":"Buy"},"links":[{"rel":"http://opds-spec.org/acquisition/buy","href":"/y","type":"application/epub+zip"}]},
 {"metadata":{"title":"Subscribe"},"links":[{"rel":"http://opds-spec.org/acquisition/subscribe","href":"/s","type":"application/epub+zip"}]},
 {"metadata":{"title":"Sample"},"links":[{"rel":"http://opds-spec.org/acquisition/sample","href":"/p","type":"application/epub+zip"}]}
]}
]],
  'https://x.org/'
))
eq(rel_feed.entries[1].acquisitions[1].kind, 'borrow', 'legacy borrow alias recognized')
eq(rel_feed.entries[2].acquisitions[1].kind, 'buy', 'legacy buy alias recognized')
eq(rel_feed.entries[3].acquisitions[1].kind, 'subscribe', 'legacy subscribe alias recognized')
eq(rel_feed.entries[4].acquisitions[1].kind, 'preview', 'legacy sample alias recognized')

local html_filtered = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Filter"},"publications":[{"metadata":{"title":"Mixed"},
"links":[
 {"rel":"acquisition","href":"/page.html","type":"text/html"},
 {"rel":"acquisition","href":"/indirect","type":"text/html","properties":{"indirectAcquisition":[{"type":"application/epub+zip"}]}},
 {"rel":"acquisition","href":"/book.epub","type":"application/epub+zip"}
]}]}
]],
  'https://x.org/'
))
eq(#html_filtered.entries[1].acquisitions, 1, 'html and indirect links filtered when direct exists')
eq(html_filtered.entries[1].acquisitions[1].href, 'https://x.org/book.epub', 'direct acquisition survives')

local images_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Images"},"publications":[
 {"metadata":{"title":"Unsupported"},"links":[{"rel":"download","href":"/1.epub"}],
  "images":[{"href":"/a.avif","type":"image/avif"},{"href":"/b.jxl","type":"image/jxl"}]},
 {"metadata":{"title":"Responsive"},"links":[{"rel":"download","href":"/2.epub"}],
  "images":[
   {"href":"/small.gif","type":"image/gif","width":100,"height":150},
   {"href":"/mid.webp","type":"image/webp","width":300,"height":450},
   {"href":"/large.png","type":"image/png","width":900,"height":1200},
   {"href":"/huge.avif","type":"image/avif","width":2000,"height":3000}
  ]},
 {"metadata":{"title":"Vector"},"links":[{"rel":"download","href":"/3.epub"}],
  "images":[{"href":"/cover.svg","type":"image/svg+xml"}]}
]}
]],
  'https://x.org/'
))
eq(images_feed.entries[1].cover, nil, 'unsupported image formats yield no cover')
eq(images_feed.entries[2].cover, 'https://x.org/large.png', 'largest raster picked as full cover')
eq(images_feed.entries[2].cover_thumb, 'https://x.org/small.gif', 'smallest raster picked as thumbnail')
eq(images_feed.entries[3].cover, 'https://x.org/cover.svg', 'svg cover accepted by opds2')

local summary_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Summaries"},"publications":[
 {"metadata":{"title":"Missing"},"links":[
  {"rel":"alternate","href":"/work.json","type":"application/json; charset=utf-8"}
 ]},
 {"metadata":{"title":"Present","description":"Already here"},"links":[
  {"rel":"alternate","href":"/other.json","type":"application/json"}
 ]}
]}
]],
  'https://x.org/'
))
eq(
  summary_feed.entries[1].summary_url,
  'https://x.org/work.json',
  'alternate JSON kept as summary fallback when description is missing'
)
eq(summary_feed.entries[2].summary_url, nil, 'summary fallback not needed when description exists')

local html_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"HTML"},"publications":[
 {"metadata":{"title":"Book","description":"<p>First &amp; <em>second</em>.</p><p>Third.</p>"}}
]}
]],
  'https://x.org/'
))
eq(html_feed.entries[1].summary, 'First & second.\n\nThird.', 'HTML description formatted as paragraphs')

local open_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Open Library"},"publications":[
 {"metadata":{"title":"Free"},"links":[
  {"rel":"alternate","href":"https://openlibrary.org/opds/books/OL1M","type":"application/opds-publication+json","properties":{"edition":{"offer":{"rel":"http://opds-spec.org/acquisition/open-access"}}}},
  {"rel":"alternate","href":"https://archive.org/services/loans/loan/?identifier=borrow","type":"application/opds-publication+json","properties":{"edition":{"offer":{"rel":"http://opds-spec.org/acquisition/borrow"}}}},
  {"rel":"alternate","href":"https://openlibrary.org/works/OL1W.json","type":"application/json"}
 ]}
]}
]],
  'https://openlibrary.org/opds/'
))
eq(#open_feed.entries[1].open_access, 1, 'only open-access publication links collected')
eq(
  open_feed.entries[1].open_access[1],
  'https://openlibrary.org/opds/books/OL1M',
  'open-access publication link resolved'
)

local indirect_book = assert(OPDS2.parse(
  [[
{"metadata":{"title":"Indirect"},"links":[
 {"rel":"http://opds-spec.org/acquisition/open-access","href":"https://x.org/standard.epub","type":"application/epub+zip","properties":{"availability":"available","indirectAcquisition":[{"type":"application/epub+zip"}]}}
]}
]],
  'https://x.org/',
  nil,
  { publication = true }
))
eq(indirect_book.entries[1].acquisitions[1].direct, false, 'indirect acquisition marked indirect')
local Models = dofile('src/models.lua')
eq(Models.book(indirect_book.entries[1]).href, '', 'indirect acquisition is not offered as a direct download')

local empty_feed = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Empty","subtitle":null,"numberOfItems":null,"itemsPerPage":null,"currentPage":null},
 "links":null,"navigation":[],"publications":{},"images":null,"groups":null,"facets":null}
]],
  'https://x.org/'
))
eq(empty_feed.title, 'Empty', 'empty feed title')
eq(empty_feed.subtitle, '', 'null subtitle blank')
eq(empty_feed.number_of_items, nil, 'null metadata number ignored')
eq(#empty_feed.entries, 0, 'empty collections have no entries')
eq(#empty_feed.links, 0, 'null links is empty')
eq(#empty_feed.images, 0, 'null images is empty')

local null_entry = assert(OPDS.parse_json(
  [[
{"metadata":{"title":"Nulls"},"publications":[{"metadata":{
 "title":"Null Book","author":null,"description":null,"identifier":null},
 "links":[{"rel":"download","type":"text/html"},{"rel":"download","href":"/ok.epub","type":null}],
 "images":[{"href":"/x.jpg","type":"image/jpeg"}]
}]}
]],
  'https://x.org/'
))
eq(null_entry.entries[1].author, '', 'null author blank in publication')
eq(null_entry.entries[1].summary, '', 'null description blank in publication')
eq(null_entry.entries[1].id, nil, 'null identifier absent')
eq(#null_entry.entries[1].links, 1, 'link without href skipped')
eq(null_entry.entries[1].acquisitions[1].href, 'https://x.org/ok.epub', 'acquisition with null type kept')
eq(null_entry.entries[1].cover, 'https://x.org/x.jpg', 'image type inferred when missing')

for _, bad in ipairs({ '{}', '[]', '"text"', 'true', 'null' }) do
  local parsed, why = OPDS2.parse(bad, 'https://x.org/')
  eq(parsed, nil, 'non-feed JSON refused: ' .. bad)
  eq(why, 'not_feed', 'non-feed reason: ' .. bad)
end
for _, bad in ipairs({ '{', '{"a":}', '{"a":1} trailing', '"bad\\q"', '[1,]', '{"a":01}' }) do
  local parsed, why = OPDS2.parse(bad, 'https://x.org/')
  eq(parsed, nil, 'malformed JSON refused: ' .. bad)
  eq(why, 'malformed', 'malformed reason: ' .. bad)
end
check(Json.MAX_BYTES >= 512 * 1024, 'JSON cap fits real public catalogs')
local _, big_err = OPDS2.parse(string.rep(' ', Json.MAX_BYTES + 1), 'https://x.org/')
eq(big_err, 'too_large', 'oversized JSON input refused before decode')
local _, non_string = OPDS2.parse(123, 'https://x.org/')
eq(non_string, 'malformed', 'non-string JSON input refused')

local fallback_value, fallback_err, fallback_null, fallback_native =
  Json.decode('{"s":"caf\\u00e9 \\ud83d\\ude00","n":-1.5e2,"t":true,"f":false,"z":null,"a":[1,2]}', nil)
eq(fallback_err, nil, 'fallback decode succeeds')
eq(fallback_native, false, 'fallback adapter reported')
eq(fallback_value.s, 'caf\195\169 \240\159\152\128', 'fallback unicode escapes')
eq(fallback_value.n, -150, 'fallback number exponent')
eq(fallback_value.t, true, 'fallback true')
eq(fallback_value.f, false, 'fallback false')
eq(fallback_value.z, fallback_null, 'fallback null marker')
eq(fallback_value.a[1], 1, 'fallback array first')
eq(fallback_value.a[2], 2, 'fallback array second')

local native_calls = 0
local native_null = {}
local native_ctx
native_ctx = {
  json = {
    null = native_null,
    decode = function(self, text)
      native_calls = native_calls + 1
      eq(self, native_ctx.json, 'decode called as a method')
      eq(text, '{"native":true}', 'decode receives text')
      return {
        metadata = { title = 'Native Feed' },
        links = { { rel = 'self', href = 'https://native.example/opds' } },
        publications = {
          {
            metadata = { title = 'Native Book', author = native_null, description = native_null },
            links = { { rel = 'download', href = 'book.epub', type = 'application/epub+zip' } },
          },
        },
      }
    end,
  },
}
local native_value, native_err, native_marker, native_used = Json.decode('{"native":true}', native_ctx)
check(native_value ~= nil and native_err == nil, 'native decode returns value')
eq(native_marker, native_null, 'native null marker exposed')
eq(native_used, true, 'native adapter reported')
eq(native_calls, 1, 'native decode called once')
local native_feed = assert(OPDS2.parse('{"native":true}', 'https://native.example/opds/', native_ctx))
eq(native_feed.title, 'Native Feed', 'native parsed feed title')
eq(native_feed.entries[1].author, '', 'native null author treated as blank')
eq(native_feed.entries[1].summary, '', 'native null description treated as blank')
eq(
  native_feed.entries[1].acquisitions[1].href,
  'https://native.example/opds/book.epub',
  'native feed link resolved'
)

local malformed_ctx = {
  json = {
    decode = function()
      return nil, 'invalid_argument'
    end,
  },
}
local malformed_value, malformed_err = Json.decode('{', malformed_ctx)
eq(malformed_value, nil, 'native malformed decode returns nil')
eq(malformed_err, 'malformed', 'native malformed decode maps to malformed')
local raising_ctx = {
  json = {
    decode = function()
      error('bad argument')
    end,
  },
}
local raise_value, raise_err = Json.decode('{}', raising_ctx)
eq(raise_value, nil, 'native decoder errors are contained')
eq(raise_err, 'malformed', 'native decoder errors map to malformed')
local _, _, _, missing_used = Json.decode('{}', { json = {} })
eq(missing_used, false, 'missing native decoder falls back')

local many_parts = { '{"metadata":{"title":"Many"},"publications":[' }
for i = 1, 20 do
  if i > 1 then
    many_parts[#many_parts + 1] = ','
  end
  many_parts[#many_parts + 1] = string.format(
    '{"metadata":{"title":"Book %d"},"links":[{"rel":"download","href":"/%d.epub","type":"application/epub+zip"}]}',
    i,
    i
  )
end
many_parts[#many_parts + 1] = ']}'
local many = assert(OPDS2.parse(table.concat(many_parts), 'https://x.org/'))
eq(#many.entries, 20, 'all entries parsed before paging')
OPDS2.paginate(many, 7)
eq(#many.pages, 3, 'local pages computed')
eq(#many.entries, 7, 'first page materialized')
eq(many.entries[1].title, 'Book 1', 'first page starts at book 1')
eq(many.page_next, 2, 'page_next set')
eq(many.page_prev, nil, 'page_prev nil on first page')
eq(many.json_pages[2][1].title, 'Book 8', 'second page starts at book 8')
eq(many.json_pages[3][6].title, 'Book 20', 'last book reachable on last page')

local capped_parts = { '{"metadata":{"title":"Cap"},"publications":[' }
for i = 1, 80 do
  if i > 1 then
    capped_parts[#capped_parts + 1] = ','
  end
  capped_parts[#capped_parts + 1] =
    string.format('{"metadata":{"title":"B%d"},"links":[{"rel":"download","href":"/%d.epub"}]}', i, i)
end
capped_parts[#capped_parts + 1] = ']}'
local capped = assert(OPDS2.parse(table.concat(capped_parts), 'https://x.org/'))
eq(#capped.entries, OPDS2.MAX_ENTRIES, 'entry count capped')
