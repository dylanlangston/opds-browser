local Html = dofile('src/html.lua')

eq(Html.to_text('<p>One</p><p>Two</p>'), 'One\n\nTwo', 'paragraphs split')
eq(
  Html.to_text('<p>Hello <em>world</em> &amp; &quot;friends&quot;.</p>'),
  'Hello world & "friends".',
  'inline markup stripped and entities decoded'
)
eq(Html.to_text('A<br>B'), 'A\nB', 'line break')
eq(Html.to_text('<ul><li>One</li><li>Two</li></ul>'), '• One\n• Two', 'unordered list')
eq(Html.to_text('<ol><li>First</li><li>Second</li></ol>'), '1. First\n2. Second', 'ordered list')
eq(Html.to_text('<p>Link <a href="https://x.org">text</a></p>'), 'Link text', 'anchor text kept')
eq(Html.to_text('Plain   text\n\nnext'), 'Plain text\n\nnext', 'plain text paragraphs kept')
eq(Html.to_text('<p>Safe</p><script>alert(1)</script><p>End</p>'), 'Safe\n\nEnd', 'script content removed')
eq(Html.to_text('2 < 3 and 5 > 4'), '2 < 3 and 5 > 4', 'angle brackets kept as text')
eq(Html.to_text('&nbsp; A&mdash;B &#39;quoted&#39;'), "A—B 'quoted'", 'named and numeric entities decoded')
eq(Html.to_text('<p>Cut &amp; <b>bold</b></p>'), 'Cut & bold', 'nested inline bold')
eq(Html.to_text('<p></p>'), '', 'empty paragraph')
eq(Html.to_text(nil), '', 'nil input is safe')
eq(Html.to_text('A&nbsp;B'), 'A B', 'nbsp maps to a space')
eq(Html.to_text('&#65;&#x42;&#x1F600;'), 'AB😀', 'decimal and hex references decoded')
eq(Html.to_text('&sbquo;x&bdquo; &lsaquo;y&rsaquo;'), '‚x„ ‹y›', 'quotation punctuation decoded')
eq(
  Html.to_text('&frac12; &frac14; &frac34; &plusmn; &minus;'),
  '½ ¼ ¾ ± −',
  'fractions and signs decoded'
)
eq(
  Html.to_text('&euro;&pound;&yen;&cent;&curren;&sect;&para;&micro;'),
  '€£¥¢¤§¶µ',
  'currency and symbols decoded'
)
eq(Html.to_text('&alpha;&beta;&gamma;&pi;&Omega;&Delta;'), 'αβγπΩΔ', 'greek letters decoded')
eq(
  Html.to_text('&larr;&rarr;&uarr;&darr;&harr;&le;&ge;&ne;&asymp;'),
  '←→↑↓↔≤≥≠≈',
  'arrows and relations decoded'
)
eq(
  Html.to_text('&infin; &sum; &prod; &radic; &part; &nabla; &isin;'),
  '∞ ∑ ∏ √ ∂ ∇ ∈',
  'math operators decoded'
)
eq(
  Html.to_text('&spades;&clubs;&hearts;&diams;&check;&cross;&star;'),
  '♠♣♥♦✓✗☆',
  'symbol entities decoded'
)
eq(Html.to_text('&#0; &#xD800; &#1114112;'), '&#0; &#xD800; &#1114112;', 'invalid numeric references kept')
eq(
  Html.to_text('&bogus; &amp &; &#; &#xZZ;'),
  '&bogus; &amp &; &#; &#xZZ;',
  'unknown and malformed references kept'
)
