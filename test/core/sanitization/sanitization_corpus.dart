// Shared corpus for the HTML sanitizer: input -> sanitized output as produced
// by browsers (Chrome/Firefox, `_sanitizeHtml(document, input)` with the
// DOMParser strategy: WHATWG parsing in a quirks-mode document with
// scripting disabled).
//
// The VM tests check the pure-Dart (server) strategy against these values;
// the browser tests check the DOMParser strategy against them and compare
// both strategies on every input, in the same browser.
library;

const Map<String, String> sanitizationCorpus = {
      // Tables get an implied <tbody>; foster parenting moves stray content before the table.
      '<table><tr><td>a</td></tr></table>': '<table><tbody><tr><td>a</td></tr></tbody></table>',
      '<table><b>x</b><tr><td>y</td></tr></table>': '<b>x</b><table><tbody><tr><td>y</td></tr></tbody></table>',
      // Quirks mode: <table> does not close an open <p>.
      '<p><table><tr><td>x</td></tr></table>': '<p><table><tbody><tr><td>x</td></tr></tbody></table></p>',
      // Adoption agency algorithm.
      '<b>1<p>2</b>3</p>': '<b>1</b><p><b>2</b>3</p>',
      '<a href="#">1<p>2</a>3</p>': '<a href="#">1</a><p><a href="#">2</a>3</p>',
      // Implied end tags.
      '<ul><li>a<li>b</ul>': '<ul><li>a</li><li>b</li></ul>',
      '<dl><dt>a<dd>b</dl>': '<dl><dt>a</dt><dd>b</dd></dl>',
      // RCDATA/RAWTEXT elements.
      '<textarea><b>x</b></textarea>': '&lt;b&gt;x&lt;/b&gt;',
      '<title><b>x</b></title>': '&lt;b&gt;x&lt;/b&gt;',
      '<xmp><b>x</b></xmp>': '&lt;b&gt;x&lt;/b&gt;',
      '<noembed><b>x</b></noembed>': '&lt;b&gt;x&lt;/b&gt;',
      '<noframes><b>x</b></noframes>': '&lt;b&gt;x&lt;/b&gt;',
      // Scripting is disabled in DOMParser documents: <noscript> content is markup.
      '<noscript><b>x</b></noscript>': '<b>x</b>',
      // Head elements stay in place thanks to the `<remove>` sentinel.
      '<meta charset="x">a': 'a',
      '  leading': '  leading',
      // Character references, including legacy ones without semicolon.
      '&amp &lt; &notit; &notin; &copy': '&amp; &lt; &#172;it; &#8713; &#169;',
      '<a href="?a=1&copy=2">x</a>': '<a href="?a=1&amp;copy=2">x</a>',
      '&#0;&#x80;&#xD800;': '&#65533;&#8364;&#65533;',
      // Foreign content: SVG breakout and integration points.
      '<svg><foreignObject><b>x</b></foreignObject></svg>': '<b>x</b>',
      '<math><mi><b>x</b></mi></math>': '<b>x</b>',
      '<svg><desc><i>d</i></desc><b>out</b></svg>': '<i>d</i><b>out</b>',
      // CDATA is only recognised in foreign content.
      '<![CDATA[x]]>y': 'y',
      '<svg><![CDATA[<b>x</b>]]></svg>': '&lt;b&gt;x&lt;/b&gt;',
      // Template contents are never traversed.
      '<template><b>x</b></template>after': 'after',
      // Duplicate attributes: the first one wins.
      '<a title="1" title="2">x</a>': '<a title="1">x</a>',
      // Attribute names are lower-cased.
      '<A TITLE="t" HREF="h">x</A>': '<a title="t" href="h">x</a>',
      // CRLF normalisation.
      'a\r\nb\rc': 'a&#10;b&#10;c',
      // NULs are dropped in data.
      'a\u0000b': 'ab',
      // Formatting elements are reconstructed.
      '<p><b>x<p>y': '<p><b>x</b></p><p><b>y</b></p>',
      // A stray </p> creates an empty paragraph.
      'a</p>b': 'a<p></p>b',
      // <image> becomes <img>.
      '<image src="x">': '<img src="x">',
      // Nested <a> closes the outer one.
      '<a href="1">a<a href="2">b</a>': '<a href="1">a</a><a href="2">b</a>',
      // Unclosed comment and bogus comments are stripped.
      'a<!--b': 'a',
      'a<!b>c': 'ac',
      'a</ b>c': 'ac',
      // DOCTYPE in body is ignored.
      '<!DOCTYPE html>x': 'x',
      // Inputs of Angular's html_sanitizer_spec.ts.
  '<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>': '<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>',
  'a<my:hr/><my:div>b</my:div>c': 'abc',
  '<a xlink:href="javascript:foo()">t</a>': '<a xlink:href="unsafe:javascript:foo()">t</a>',
  '<?pi nodes?>no.': 'no.',
  '&#128640;': '&#128640;',
  '<p alt="% &amp; &quot; !">Hello</p>': '<p alt="% &amp; &#34; !">Hello</p>',
  'before<frameset>After': 'beforeAfter',
  '<iframe><iframe>': '&lt;iframe&gt;',
  '<iframe><script>evil();</script>': '&lt;script&gt;evil();&lt;/script&gt;',
  'fo<body>ob</body>ar': 'foobar',
  '<form><input name=nodeName></form>text': 'text',
  '<svg><g onload="window.xxx = 100"></g></svg>': '',
  '<svg><p><style><img src="</style><img src=x onerror=alert(1)//">': '<p><img src="x"></p>',
  '<p>a<p>b': '<p>a</p><p>b</p>',
  '<a href="https://attacker.example" target="custom_tab" rel="noreferrer opener">x</a>':
      '<a href="https://attacker.example" target="custom_tab" rel="noreferrer">x</a>',
  '<form><div></form><form><b>x</b>': '<div><b>x</b></div>',
};
