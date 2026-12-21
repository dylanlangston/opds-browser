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
