local OPDS = dofile('src/opds.lua')

local function backend(text)
  return {
    read = function(_, _, offset, len)
      return text:sub(offset + 1, offset + len)
    end,
    size = function()
      return #text
    end,
    remove = function() end,
  }
end

eq(OPDS.kind({ ['Content-Type'] = 'application/opds+json' }, nil, nil), 'json', 'opds json content type')
eq(
  OPDS.kind({ ['content-type'] = 'application/opds-publication+json; charset=utf-8' }, nil, nil),
  'json',
  'opds publication content type'
)
eq(OPDS.kind({ ['content-type'] = 'application/json' }, nil, nil), 'json', 'plain json content type')
eq(
  OPDS.kind({ ['content-type'] = 'application/vnd.custom+json' }, nil, nil),
  'json',
  'json suffix content type'
)
eq(OPDS.kind({ ['content-type'] = 'application/atom+xml' }, nil, nil), 'xml', 'atom content type')
eq(OPDS.kind({ ['content-type'] = 'application/opds+xml' }, nil, nil), 'xml', 'opds xml content type')
eq(
  OPDS.kind(
    { ['content-type'] = 'application/octet-stream' },
    backend('  \n {"metadata":{"title":"X"}}'),
    'f'
  ),
  'json',
  'json sniffed from saved file'
)
eq(
  OPDS.kind({}, backend('\239\187\191  {"metadata":{"title":"X"}}'), 'f'),
  'json',
  'json sniffed after BOM and whitespace'
)
eq(OPDS.kind(nil, backend('<feed/>'), 'f'), 'xml', 'xml sniffed from saved file')
eq(OPDS.kind({}, backend(''), 'f'), 'xml', 'unknown empty file keeps xml path')

local json_text = [[
{"metadata":{"title":"Dispatch"},"links":[{"rel":"next","href":"page2"}],
 "publications":[{"metadata":{"title":"Book"},"links":[{"rel":"download","href":"book.epub"}]}]}
]]
local files = {
  data = json_text,
  size = function(self)
    return #self.data
  end,
  read = function(self, _, offset, len)
    return self.data:sub(offset + 1, offset + len)
  end,
  remove = function() end,
}
local feed = assert(
  OPDS.parse_json_file(
    files,
    'feed.tmp',
    'https://x.org/opds/',
    nil,
    { ['content-type'] = 'application/opds+json' }
  )
)
eq(feed.title, 'Dispatch', 'json feed parsed from saved file')
eq(feed.next, 'https://x.org/opds/page2', 'relative link resolved against effective URL')
eq(feed.entries[1].acquisitions[1].href, 'https://x.org/opds/book.epub', 'entry link resolved')

local pub_text = [[
{"metadata":{"title":"Doc"},"links":[{"rel":"download","href":"doc.epub"}]}
]]
local pub_files = {
  read = function(_, _, offset, len)
    return pub_text:sub(offset + 1, offset + len)
  end,
  size = function()
    return #pub_text
  end,
  remove = function() end,
}
local pub_feed = assert(
  OPDS.parse_json_file(
    pub_files,
    'pub.tmp',
    'https://x.org/opds/doc.json',
    nil,
    { ['content-type'] = 'application/opds-publication+json' }
  )
)
eq(pub_feed.title, 'Doc', 'publication document parsed via content type')
eq(#pub_feed.entries, 1, 'publication document becomes one-entry feed')

local big_files = {
  read = function()
    return '{}'
  end,
  size = function()
    return OPDS.MAX_JSON_BYTES + 1
  end,
  remove = function() end,
}
local big, big_err = OPDS.parse_json_file(big_files, 'big.tmp', 'https://x.org/', nil, {})
eq(big, nil, 'oversized saved JSON file refused')
eq(big_err, 'too_large', 'oversized saved JSON error')

local empty_files = {
  read = function()
    return nil
  end,
  size = function()
    return 0
  end,
  remove = function() end,
}
local empty, empty_err = OPDS.parse_json_file(empty_files, 'e.tmp', 'https://x.org/', nil, {})
eq(empty, nil, 'empty JSON file refused')
eq(empty_err, 'empty', 'empty JSON error')
