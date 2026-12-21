@TestOn('vm')
library;

import 'package:ngx_next/src/cli/application/html_rewriting_stream.dart';
import 'package:test/test.dart';

/// Every tag serialized, as the CLI's augmentIndexHtml writes them.
String _reserialize(String html) {
  late final RewritingStream stream;
  stream = RewritingStream(
    onStartTag: (tag, raw) => stream.emitStartTag(tag),
    onEndTag: (tag, raw) => stream.emitEndTag(tag),
  );
  return stream.transform(html);
}

List<String> _startTags(String html) {
  final tags = <String>[];
  RewritingStream(onStartTag: (tag, raw) => tags.add(tag.tagName)).transform(html);
  return tags;
}

void main() {
  test('copies the document without handlers', () {
    const html = '<!DOCTYPE html>\n<HTML Lang=en><head><!-- a <b> --><title>a <b></title></head>'
        '<body x=1 y="2" z=\'3\' w>text &amp; more</body></HTML>';
    expect(RewritingStream().transform(html), html);
  });

  test('serializes tags as parse5: lowercase names, quoted values, no duplicates', () {
    expect(_reserialize('<DIV Class=a CLASS=b hidden data-x = "1">x</DIV>'),
        '<div class="a" hidden="" data-x="1">x</div>');
    expect(_reserialize('<br/><img src=a.png />'), '<br/><img src="a.png"/>');
    expect(_reserialize('<p title="a&quot;b&amp;c&nbsp;d">'), '<p title="a&quot;b&amp;c&nbsp;d">');
    expect(_reserialize('</p >'), '</p>');
  });

  test('decodes character references of attribute values', () {
    String value(String attr) {
      String? v;
      RewritingStream(onStartTag: (tag, raw) => v = tag.attribute('a')).transform('<p a="$attr">');
      return v!;
    }

    expect(value('&lt;&gt;&amp;&quot;'), '<>&"');
    expect(value('&#65;&#x42;&#X43'), 'ABC');
    expect(value('&#128;&#0;&#xD800;'), '\u20AC\uFFFD\uFFFD');
    expect(value('&copy &copy; &not; &not!'), '\u00A9 \u00A9 \u00AC \u00AC!');
    // In attributes, `&notit;` is not `&not` followed by `it;`.
    expect(value('&notit; &noti'), '&notit; &noti');
    // A legacy reference followed by `=` or an alphanumeric is not one in attributes.
    expect(value('?a=1&amp=2&ampx'), '?a=1&amp=2&ampx');
    expect(value('&unknown; &'), '&unknown; &');
  });

  test('raw text elements: no tags in script, style, textarea, title, noscript', () {
    expect(_startTags('<script>if (a<b) document.write("<p>")</script><p>'), ['script', 'p']);
    expect(_startTags('<style>a<b{}</style><i>'), ['style', 'i']);
    expect(_startTags('<textarea><b></textarea><title><b></title><noscript><link></noscript><u>'),
        ['textarea', 'title', 'noscript', 'u']);
    expect(_startTags('<script>"</SCRIPT >"<p>'), ['script', 'p']);
    expect(_startTags('<scripts><p>'), ['scripts', 'p']);
  });

  test('script data escapes: <!-- <script> </script> --> does not end the script', () {
    expect(_startTags('<script><!-- <script> </script> --></script><p>'), ['script', 'p']);
    expect(_startTags('<script><!-- </script><p>'), ['script', 'p']);
  });

  test('comments, doctypes, processing instructions and bogus comments are text', () {
    expect(_startTags('<!--<a>--><!---><b><!--><c><!doctype html><?xml <d>?><e></ x><f>'), ['b', 'c', 'e', 'f']);
    expect(_startTags('<!-- a --!><g>'), ['g']);
  });

  test('foreign content gets the case of SVG names back', () {
    expect(_reserialize('<svg viewbox="0 0 1 1"><lineargradient gradientunits=x></lineargradient><foreignobject>'
            '<div></div></foreignobject></svg>'),
        '<svg viewBox="0 0 1 1"><linearGradient gradientUnits="x"></linearGradient><foreignObject>'
        '<div></div></foreignObject></svg>');
    expect(_reserialize('<math definitionurl=a></math>'), '<math definitionURL="a"></math>');
    // In foreign content <style> is not raw text, and CDATA is text.
    expect(_startTags('<svg><style><a></a></style><![CDATA[<b>]]></svg>'), ['svg', 'style', 'a']);
    // An HTML element leaves foreign content.
    expect(_reserialize('<svg><p viewbox=1></p>'), '<svg><p viewbox="1"></p>');
  });

  test('an unterminated tag stays as text', () {
    expect(RewritingStream(onStartTag: (tag, raw) {}).transform('<p>a<b c="d'), 'a<b c="d');
  });

  test('escapeAttribute and escapeText', () {
    expect(escapeAttribute('a&"<\u00A0'), 'a&amp;&quot;<&nbsp;');
    expect(escapeText('a&<>\u00A0'), 'a&amp;&lt;&gt;&nbsp;');
  });
}
