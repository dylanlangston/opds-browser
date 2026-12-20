local XML = dofile('src/xml.lua')

local root =
  assert(XML.parse('<feed><title>Hello</title><entry id="1"><name>A &amp; B</name></entry></feed>'))
eq(root.name, 'feed', 'root name')
eq(#root.children, 2, 'two children')
eq(root.children[1].name, 'title', 'first child')
eq(root.children[1].text, 'Hello', 'title text')
eq(root.children[2].attrs.id, '1', 'attribute')
eq(root.children[2].children[1].text, 'A & B', 'entity decoded')

local n = assert(XML.parse('<a b=\'x\' c="y">\n  <d/>\n  <e> t </e>\n</a>'))
eq(n.attrs.b, 'x', 'single-quoted attr')
eq(n.attrs.c, 'y', 'double-quoted attr')
eq(n.children[1].name, 'd', 'self closing')
eq(n.children[2].text, ' t ', 'text kept as it is')

local m =
  assert(XML.parse('<?xml version="1.0"?><!-- hi --><r><t><![CDATA[a < b]]></t><u>&#65;&#x42;</u></r>'))
eq(m.children[1].text, 'a < b', 'cdata')
eq(m.children[2].text, 'AB', 'numeric entities')

local ns =
  assert(XML.parse('<feed xmlns:opensearch="x"><opensearch:totalResults>3</opensearch:totalResults></feed>'))
eq(ns.children[1].name, 'opensearch:totalResults', 'prefixed name kept')
eq(XML.child(ns, 'totalResults').text, '3', 'child() matches the local name')

local mix = assert(XML.parse('<c type="text/html">one <b>two</b> three</c>'))
eq(mix.text, 'one  three', 'direct text only')

local quoted = assert(XML.parse('<a title="x > y" other=\'a>b\'><b/>text</a>'))
eq(quoted.attrs.title, 'x > y', 'greater-than inside a double-quoted attribute')
eq(quoted.attrs.other, 'a>b', 'greater-than inside a single-quoted attribute')

local dtd = assert(XML.parse('<!DOCTYPE r [<!ENTITY x "y">]><!-- a > b --><r>ok</r>'))
eq(dtd.name, 'r', 'doctype and comment skipped')
eq(dtd.text, 'ok', 'text after declaration')

local open_comment = XML.parse('<r><!-- open')
eq(open_comment, nil, 'unclosed comment refused')
local open_tag = XML.parse('<r><a')
eq(open_tag, nil, 'unclosed tag refused')

local bad, err = XML.parse('<a><b></a>')
eq(bad, nil, 'mismatched close refused')
eq(err, 'malformed', 'malformed error')

local bad2 = XML.parse('not xml at all')
eq(bad2, nil, 'plain text refused')

eq(XML.unescape('&lt;&gt;&amp;&quot;&apos;'), '<>&"\'', 'unescape named')
eq(XML.unescape('&#9731;'), '☃', 'unescape code point')
eq(XML.unescape('&#38;lt;'), '&lt;', 'a numeric reference is decoded once')
eq(XML.unescape('&#x26;amp;'), '&amp;', 'a hex reference is decoded once')
eq(XML.unescape('&bogus;'), '&bogus;', 'an unknown entity is left alone')

local deep = XML.parse(string.rep('<a>', 200) .. string.rep('</a>', 200))
eq(deep, nil, 'a deeply nested document is refused')
local wide = { '<r>' }
for _ = 1, XML.MAX_NODES + 1 do
  wide[#wide + 1] = '<a></a>'
end
wide[#wide + 1] = '</r>'
eq(XML.parse(table.concat(wide)), nil, 'a document with too many nodes is refused')

eq(XML.unescape('&#0;'), '&#0;', 'NUL character references are rejected')
eq(XML.unescape('&#xD800;'), '&#xD800;', 'surrogate references are rejected')
eq(XML.unescape('&#x110000;'), '&#x110000;', 'out-of-range references are rejected')
eq(XML.unescape('&#9;&#10;&#13;'), '\9\10\13', 'legal control references decode')
eq(XML.unescape('&#x10FFFF;'), utf8.char(0x10FFFF), 'highest legal code point decodes')
