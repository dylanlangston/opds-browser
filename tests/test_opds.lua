local OPDS = dofile('src/opds.lua')

local function fixture(name)
  local f = assert(io.open('fixtures/' .. name, 'rb'))
  local s = f:read('a')
  f:close()
  return s
end

local root = assert(OPDS.parse(fixture('gutenberg_root.opds'), 'https://www.gutenberg.org/ebooks.opds/'))
check(root.title and root.title:find('Project Gutenberg') ~= nil, 'root title')
check(#root.entries > 0, 'root entries')
check(root.search ~= nil, 'root search link kept')
for _, e in ipairs(root.entries) do
  check(e.title ~= nil and e.title ~= '', 'entry has a title')
end
local saw_data_thumb = false
for _, e in ipairs(root.entries) do
  if e.cover == nil then
    saw_data_thumb = true
  end
  if e.cover then
    check(e.cover:match('^https?://') ~= nil, 'cover is http')
  end
end
check(saw_data_thumb, 'data: thumbnails ignored')

local latest = assert(
  OPDS.parse(
    fixture('gutenberg_latest.opds'),
    'https://www.gutenberg.org/ebooks/search.opds/?sort_order=release_date'
  )
)
eq(#latest.entries, 25, 'non-book entries are filtered from the latest feed')
check(
  latest.entries[1].title:find('Corografia portugueza', 1, true) ~= nil,
  'the first latest entry is a real book'
)
for _, e in ipairs(latest.entries) do
  check(not e.title:find('Follow new books on', 1, true), 'social follow entry hidden')
end

local b = assert(OPDS.parse(fixture('gutenberg_book.opds'), 'https://www.gutenberg.org/ebooks/11.opds'))
local book = b.entries[1]
eq(book.title, "Alice's Adventures in Wonderland", 'book title')
eq(book.author, 'Carroll, Lewis', 'book author')
check(#book.acquisitions > 0, 'book has acquisition links')
check(book.acquisitions[1].href:match('^https://www%.gutenberg%.org/') ~= nil, 'acquisition resolved')
check(book.acquisitions[1].type ~= nil, 'acquisition type')
check(book.summary ~= '', 'xhtml description captured')
check(book.summary:find('Alice', 1, true) ~= nil, 'description text kept')
check(book.cover ~= nil and book.cover:match('%.jpg$') ~= nil, 'book cover jpeg')
eq(book.navigation, nil, 'a book is not navigation')

local syn = [[<feed xmlns="http://www.w3.org/2005/Atom"><title>S</title>
  <link rel="next" href="?page=2"/>
  <link rel="search" type="application/atom+xml" href="/opds/search?q={searchTerms}"/>
  <entry><title>Book &amp; One</title><content type="text">A blurb</content>
    <author><name>Ann Author</name></author>
    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="books/1.epub"/>
    <link rel="http://opds-spec.org/image" type="image/jpeg" href="covers/1.jpg"/>
    <link rel="http://opds-spec.org/image/thumbnail" type="image/png" href="data:image/png;base64,xx"/>
  </entry>
  <entry><title>Shelf</title><link rel="subsection" href="/opds/shelf"/></entry>
</feed>]]
local s = assert(OPDS.parse(syn, 'https://x.org/opds/'))
eq(s.next, 'https://x.org/opds/?page=2', 'next resolved')
eq(s.entries[1].title, 'Book & One', 'entity in title')
eq(s.entries[1].author, 'Ann Author', 'author')
eq(s.entries[1].summary, 'A blurb', 'summary')
eq(s.entries[1].acquisitions[1].href, 'https://x.org/opds/books/1.epub', 'relative acquisition')
eq(s.entries[1].cover, 'https://x.org/opds/covers/1.jpg', 'data: thumbnail ignored, image used')
eq(s.entries[2].navigation, 'https://x.org/opds/shelf', 'navigation entry')
eq(OPDS.search_url(s, 'a b&c'), 'https://x.org/opds/search?q=a%20b%26c', 'search template filled')

local filtered = assert(OPDS.parse(
  [[<feed xmlns="http://www.w3.org/2005/Atom"><title>Filtered</title>
  <entry><title>Follow on social</title><id>https://social.example/page</id>
    <link rel="subsection" type="application/atom+xml;profile=opds-catalog" href="https://social.example/page"/>
  </entry>
  <entry><title>Empty</title><content type="text">Nothing to open</content></entry>
  <entry><title>Local shelf</title><link rel="subsection" href="/opds/shelf"/></entry>
  <entry><title>Other host book</title>
    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://cdn.example.com/book.epub"/>
  </entry>
</feed>]],
  'https://x.org/opds/'
))
eq(#filtered.entries, 2, 'entries with no acquisition or local catalog link are filtered')
eq(filtered.entries[1].title, 'Local shelf', 'same-host navigation stays')
eq(filtered.entries[2].title, 'Other host book', 'acquisition on another host stays')

local www = assert(
  OPDS.parse(
    [[<feed><entry><title>Shelf</title><link rel="subsection" href="https://x.org/opds/shelf"/></entry></feed>]],
    'https://www.x.org/opds/'
  )
)
eq(www.entries[1] and www.entries[1].title, 'Shelf', 'www host alias stays local')

local nohref = assert(OPDS.parse(
  [[<feed><title>X</title><entry><title>T</title>
  <link rel="http://opds-spec.org/image" type="image/jpeg"/>
  <link rel="http://opds-spec.org/acquisition" type="application/epub+zip"/>
  <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/ok.epub"/>
  </entry></feed>]],
  'https://x.org/'
))
eq(nohref.entries[1].cover, nil, 'image link without href ignored')
eq(#nohref.entries[1].acquisitions, 1, 'links without href are dropped')
eq(nohref.entries[1].acquisitions[1].href, 'https://x.org/ok.epub', 'a valid acquisition stays')

local tmpl = OPDS.parse_search_description(
  [[<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/"><Url type="application/atom+xml" template="https://x.org/search?q={searchTerms}&amp;lang=en"/></OpenSearchDescription>]]
)
eq(tmpl, 'https://x.org/search?q={searchTerms}&lang=en', 'opensearch template')

eq(OPDS.resolve('https://a.org/x/y', '../z'), 'https://a.org/z', 'resolve ..')
eq(OPDS.resolve('https://a.org/x/y', '/r'), 'https://a.org/r', 'resolve absolute path')
eq(OPDS.resolve('https://a.org/x/', 'https://b.org/q'), 'https://b.org/q', 'resolve absolute url')
eq(OPDS.resolve('https://a.org/x/', 'sub/q?x=1'), 'https://a.org/x/sub/q?x=1', 'resolve relative')
eq(
  OPDS.resolve('https://a.org/x/catalog.opds', '?page=2'),
  'https://a.org/x/catalog.opds?page=2',
  'query-only keeps the path'
)
eq(
  OPDS.resolve('https://a.org/x/catalog.opds?q=1#f', '#top'),
  'https://a.org/x/catalog.opds?q=1#top',
  'fragment-only keeps path and query'
)
eq(
  OPDS.resolve('https://a.org/x/catalog.opds?q=1', '?page=2'),
  'https://a.org/x/catalog.opds?page=2',
  'query-only replaces the query'
)
eq(OPDS.resolve('https://a.org', '?page=2'), 'https://a.org?page=2', 'host-only base with a query')
eq(OPDS.resolve('https://a.org', 'sub'), 'https://a.org/sub', 'host-only base with a relative path')
eq(OPDS.resolve('https://a.org?x=1', '#top'), 'https://a.org?x=1#top', 'host-only base with a fragment')

local empty = assert(OPDS.parse('<feed><title>Empty</title></feed>', 'https://x.org/'))
eq(#empty.entries, 0, 'empty feed')

local not_feed = OPDS.parse('<html><body>Please log in</body></html>', 'https://x.org/')
eq(not_feed, nil, 'a non-OPDS xml document is refused')

eq(
  OPDS.parse_search_description(string.rep('x', OPDS.MAX_SEARCH_BYTES + 1)),
  nil,
  'an oversized search description is refused'
)

local many = { '<feed><title>Many</title>' }
for i = 1, 100 do
  many[#many + 1] = '<entry><title>Book '
    .. i
    .. '</title><link rel="http://opds-spec.org/acquisition" href="https://x.org/'
    .. i
    .. '.epub"/></entry>'
end
many[#many + 1] = '</feed>'
local capped = assert(OPDS.parse(table.concat(many), 'https://x.org/'))
eq(#capped.entries, OPDS.MAX_ENTRIES, 'a huge page is capped to keep the heap small')
eq(capped.entries[1].title, 'Book 1', 'the first entries are kept')

local PAGES = dofile('src/opds/pages.lua')

local function file_backend(text, cap)
  return {
    size = function()
      return #text
    end,
    read = function(self, name, offset, len)
      offset = offset or 0
      len = math.min(len or 65536, cap or 65536)
      return text:sub(offset + 1, offset + len)
    end,
    remove = function() end,
  }
end

local huge = {
  '<feed xmlns="http://www.w3.org/2005/Atom"><title>Big</title><link rel="next" href="/big?page=2"/>',
}
for i = 1, 100 do
  huge[#huge + 1] = '<entry><title>Book '
    .. i
    .. '</title><link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="https://x.org/'
    .. i
    .. '.epub"/></entry>'
end
huge[#huge + 1] = '</feed>'
local huge_text = table.concat(huge)

local latest_text = fixture('gutenberg_latest.opds')
local latest_base = 'https://www.gutenberg.org/ebooks/search.opds/?sort_order=release_date'
local latest_feed = assert(PAGES.open(file_backend(latest_text, 13), 'latest.tmp', latest_base, 7))
eq(#latest_feed.pages, 4, 'filtered entries do not add pages')
eq(#latest_feed.entries, 7, 'the first page holds a full shelf of books')
check(
  latest_feed.entries[1].title:find('Corografia portugueza', 1, true) ~= nil,
  'the first page starts with the first book'
)
local latest_last = assert(PAGES.page(file_backend(latest_text, 13), latest_feed, 4, 7))
eq(#latest_last, 4, 'the last page holds the remaining books')
for _, e in ipairs(latest_feed.entries) do
  check(not e.title:find('Follow new books on', 1, true), 'paged first page hides follow entries')
end

local pf = assert(PAGES.open(file_backend(huge_text, 13), 'f.tmp', 'https://x.org/opds/', 7))
eq(#pf.entries, 7, 'only the first page is materialized')
eq(pf.entries[1].title, 'Book 1', 'first entry of the page')
eq(pf.title, 'Big', 'header metadata kept')
eq(pf.next, 'https://x.org/big?page=2', 'server next link kept')
check(#pf.pages > 1, 'further pages recorded')
eq(pf.page_next, 2, 'page 2 offered')
eq(pf.page_prev, nil, 'no previous page on the first page')

local p2 = assert(PAGES.page(file_backend(huge_text, 13), pf, 2, 7))
eq(p2[1].title, 'Book 8', 'page 2 starts after seven entries')
local last = #pf.pages
local tail = assert(PAGES.page(file_backend(huge_text, 13), pf, last, 7))
eq(tail[#tail].title, 'Book 100', 'the last entry is reachable')

local atom = { '<atom:feed xmlns:atom="http://www.w3.org/2005/Atom"><atom:title>Pre</atom:title>' }
for i = 1, 20 do
  atom[#atom + 1] = '<atom:entry><atom:title>E'
    .. i
    .. '</atom:title><atom:link rel="http://opds-spec.org/acquisition" href="https://x.org/'
    .. i
    .. '.epub"/></atom:entry>'
end
atom[#atom + 1] = '</atom:feed>'
local atom_text = table.concat(atom)
local apf = assert(PAGES.open(file_backend(atom_text, 13), 'a.tmp', 'https://x.org/', 7))
eq(apf.title, 'Pre', 'a prefixed feed keeps its header')
eq(#apf.entries, 7, 'prefixed entries are paginated')
check(#apf.pages > 1, 'prefixed entries are counted')
local ap2 = assert(PAGES.page(file_backend(atom_text, 13), apf, 2, 7))
eq(ap2[1].title, 'E8', 'a later prefixed entry is reachable')

local job = assert(PAGES.start(file_backend(huge_text, 13), 'j.tmp', 'https://x.org/opds/', 7))
local steps = 0
while PAGES.step(job) == 'more' do
  steps = steps + 1
end
local stepped = assert(PAGES.finish(job))
eq(#stepped.entries, 7, 'stepping materializes the first page')
check(steps > 1, 'the scan is split across steps')
eq(stepped.page_next, 2, 'stepping keeps pagination')

local nested = assert(
  OPDS.parse(
    '<feed><title>X</title><entry><title>B</title><link rel="http://opds-spec.org/acquisition" href="https://x.org/b.epub"/><content type="xhtml"><div><p>Hello <b>world</b></p></div></content></entry></feed>',
    'https://x.org/'
  )
)
eq(nested.entries[1].summary, 'Hello world', 'nested xhtml summary text')

local parts = {
  '<feed><title>Long</title><entry><title>Long</title>'
    .. '<link rel="http://opds-spec.org/acquisition" href="https://x.org/long.epub"/>'
    .. '<content type="xhtml">',
}
local expect = {}
for i = 1, 120 do
  parts[#parts + 1] = '<p>Line ' .. i .. ' &amp; more</p>'
  expect[#expect + 1] = 'Line ' .. i .. ' & more'
end
parts[#parts + 1] = '</content></entry></feed>'
local long = assert(OPDS.parse(table.concat(parts), 'https://x.org/'))
eq(long.entries[1].summary, table.concat(expect), 'many xhtml text nodes stay in order')

local function tiny_entry(i, pad)
  return '<entry><title>E'
    .. i
    .. '</title><link rel="http://opds-spec.org/acquisition" href="https://x.org/'
    .. i
    .. '.epub"/><summary>'
    .. string.rep('x', pad or 0)
    .. '</summary></entry>'
end

local mixed = '<feed><title>Mix</title>'
  .. tiny_entry(1)
  .. tiny_entry(2)
  .. tiny_entry(3)
  .. tiny_entry(99, 70000)
  .. tiny_entry(4)
  .. '</feed>'
local mf = assert(PAGES.open(file_backend(mixed, 13), 'm.tmp', 'https://x.org/', 7))
check(#mf.pages == 2, 'the oversized entry starts a fresh page instead of disappearing')
eq(mf.entries[1].title, 'E1', 'page 1 materializes before the oversized entry')
local mp1 = assert(PAGES.page(file_backend(mixed, 13), mf, 1, 7))
eq(#mp1, 3, 'page 1 excludes the skipped oversized entry')
eq(mp1[3].title, 'E3', 'page 1 ends before the oversized entry')
local mp2 = assert(PAGES.page(file_backend(mixed, 13), mf, 2, 7))
eq(#mp2, 1, 'page 2 has the entry after the oversized one')
eq(mp2[1].title, 'E4', 'the entry after the oversized entry is reachable')
check((mf.ends[1] or 0) < mf.pages[2], 'page 1 range ends before page 2 starts')

local leading_big = '<feed><title>Big</title>' .. tiny_entry(99, 70000) .. tiny_entry(5) .. '</feed>'
local lbf = assert(PAGES.open(file_backend(leading_big, 13), 'l.tmp', 'https://x.org/', 7))
eq(#lbf.pages, 1, 'an oversized first entry does not create an empty page')
eq(lbf.entries[1].title, 'E5', 'the first real entry is page 1')

local huge_header = '<feed><title>H</title><!--'
  .. string.rep('z', 200000)
  .. '-->'
  .. tiny_entry(1)
  .. '</feed>'
local hjob = assert(PAGES.start(file_backend(huge_header, 13), 'h.tmp', 'https://x.org/', 7))
local max_buf = 0
local state = PAGES.step(hjob)
while state == 'more' do
  max_buf = math.max(max_buf, #hjob.buf)
  state = PAGES.step(hjob)
end
max_buf = math.max(max_buf, #hjob.buf)
check(
  max_buf <= PAGES.MAX_HEADER_BYTES + PAGES.STEP_BYTES + 32,
  'the scan buffer stays bounded on a huge header'
)
local hf = assert(PAGES.finish(hjob))
eq(hf.entries[1].title, 'E1', 'entries after a huge header still parse')

local no_entries = '<feed><title>N</title>' .. string.rep('q', 660000) .. '</feed>'
local njob = assert(PAGES.start(file_backend(no_entries, 13), 'n.tmp', 'https://x.org/', 7))
local nmax = 0
state = PAGES.step(njob)
while state == 'more' do
  nmax = math.max(nmax, #njob.buf)
  state = PAGES.step(njob)
end
nmax = math.max(nmax, #njob.buf)
check(
  nmax <= PAGES.MAX_HEADER_BYTES + PAGES.STEP_BYTES + 32,
  'a header-only feed cannot grow the scan buffer'
)
local nf = PAGES.finish(njob)
check(nf == nil or #nf.entries == 0, 'a header-only huge feed is rejected or empty without exhausting memory')

local STREAM = dofile('src/opds/stream.lua')
local deep_feed = '<feed>' .. string.rep('<a>', 100) .. string.rep('</a>', 100) .. '</feed>'
local deep_res, deep_err = OPDS.parse(deep_feed, 'https://x.org/')
eq(deep_res, nil, 'over-deep streaming feed is refused')
eq(deep_err, 'malformed', 'over-deep feed reports malformed')
local links_feed = '<feed><title>L</title>'
  .. string.rep('<link rel="x" href="https://x.org/"/>', 500)
  .. '</feed>'
local many_links = assert(OPDS.parse(links_feed, 'https://x.org/'))
check(#many_links.links <= STREAM.MAX_LINKS, 'feed links are capped')
local wide_nodes = { '<feed><title>W</title>' }
for i = 1, STREAM.MAX_NODES do
  wide_nodes[#wide_nodes + 1] = '<x/>'
end
wide_nodes[#wide_nodes + 1] = '</feed>'
local wide_stream, wide_err = OPDS.parse(table.concat(wide_nodes), 'https://x.org/')
eq(wide_stream, nil, 'streaming node count is capped')
eq(wide_err, 'malformed', 'over-wide feed reports malformed')
local long_xml = '<feed><title>' .. string.rep('t', STREAM.MAX_FIELD_BYTES * 2) .. '</title></feed>'
local capped_title = assert(OPDS.parse(long_xml, 'https://x.org/'))
eq(#capped_title.title, STREAM.MAX_FIELD_BYTES, 'feed title text is capped')
local big_summary = '<feed><entry><title>B</title>'
  .. '<link rel="http://opds-spec.org/acquisition" href="https://x.org/b.epub"/>'
  .. '<content>'
  .. string.rep('s', STREAM.MAX_SUMMARY_BYTES * 2)
  .. '</content></entry></feed>'
local capped_summary = assert(OPDS.parse(big_summary, 'https://x.org/'))
eq(#capped_summary.entries[1].summary, STREAM.MAX_SUMMARY_BYTES, 'entry summary text is capped')
local split_title = assert(OPDS.parse('<feed><title>aa<![CDATA[bb]]>cc</title></feed>', 'https://x.org/'))
eq(split_title.title, 'aabbcc', 'adjacent text chunks for a field are concatenated')
