// A rewriter of HTML documents: what the Angular CLI uses of
// `parse5-html-rewriting-stream` (parse5 7, with its SAX parser and
// `ParserFeedbackSimulator`) to transform `index.html`
// (angular-cli/packages/angular/build/src/utils/index-file/html-rewriting-stream.ts).
//
// parse5: Copyright (c) 2013-2019 Ivan Nikulin (ifaaan@gmail.com, https://github.com/inikulin)
// Released under the MIT license.
//
// The document is split into start tags, end tags and raw text (text,
// comments, doctypes, CDATA sections) as the HTML tokenizer does, with the
// tokenizer states its tree construction would select: the contents of
// `<script>`, `<style>`, `<textarea>`, `<title>`, `<noscript>` (scripting
// enabled, parse5's default) and the other raw text elements are text, and
// SVG and MathML (foreign content) get the case of their tag and attribute
// names back. Tag and attribute names are lowercased, attribute values have
// their character references decoded, and the duplicates of an attribute
// are dropped, as in parse5.
//
// Like parse5's `RewritingStream`, the handlers write the tokens they get,
// as they are ([RewritingStream.emitRaw] of the raw HTML) or serialized
// ([RewritingStream.emitStartTag], [RewritingStream.emitEndTag]), and what
// they want around them; without a handler, the HTML of a token is copied.
//
// Difference: an attribute of foreign content with a namespace keeps its
// prefix when it is serialized (`xlink:href`); parse5 writes `href` (it
// serializes only the local name its `adjustTokenXMLAttrs` leaves).
import '../../compiler/ml_parser/entities.dart' show NAMED_ENTITIES;

/// An attribute of a [StartTag].
class HtmlAttribute {
  HtmlAttribute(this.name, this.value);

  String name;
  String value;
}

/// A start tag.
class StartTag {
  StartTag(this.tagName, this.attrs, {this.selfClosing = false});

  String tagName;
  final List<HtmlAttribute> attrs;
  bool selfClosing;

  /// The value of the attribute [name], if any.
  String? attribute(String name) => attrs.where((a) => a.name == name).firstOrNull?.value;
}

/// An end tag.
class EndTag {
  EndTag(this.tagName);

  String tagName;
}

/// The serializer of the tokens of a document, with its handlers.
class RewritingStream {
  RewritingStream({this.onStartTag, this.onEndTag, this.onText});

  /// Gets each start tag and its raw HTML; null: the raw HTML is written.
  void Function(StartTag tag, String raw)? onStartTag;

  /// Gets each end tag and its raw HTML; null: the raw HTML is written.
  void Function(EndTag tag, String raw)? onEndTag;

  /// Gets each run of text between the other tokens (comments, doctypes and
  /// CDATA sections are written as they are): its text (with the character
  /// references decoded, except in the raw text of `<script>`, `<style>` and
  /// the like) and its raw HTML; null: the raw HTML is written.
  void Function(String text, String raw)? onText;

  /// Whether the text being handled is raw text (parse5's
  /// `hasUnescapedText`), which [emitText] writes as it is.
  bool _rawTextContext = false;

  final StringBuffer _out = StringBuffer();

  /// Writes [html] as it is.
  void emitRaw(String html) => _out.write(html);

  /// Writes [tag], serialized as parse5 does: every attribute with a quoted
  /// value.
  void emitStartTag(StartTag tag) {
    _out
      ..write('<')
      ..write(tag.tagName);
    for (final a in tag.attrs) {
      _out
        ..write(' ')
        ..write(a.name)
        ..write('="')
        ..write(escapeAttribute(a.value))
        ..write('"');
    }
    _out.write(tag.selfClosing ? '/>' : '>');
  }

  /// Writes [tag] (`</name>`).
  void emitEndTag(EndTag tag) => _out.write('</${tag.tagName}>');

  /// Writes [text], the text of a text token, as parse5 does: as it is in raw
  /// text elements, else escaped ([escapeText]).
  void emitText(String text) => _out.write(_rawTextContext ? text : escapeText(text));

  /// Rewrites [html]: the result of the handlers for its tokens.
  String transform(String html) {
    _out.clear();
    _Tokenizer(html, this).run();
    return _out.toString();
  }

  void _startTag(StartTag tag, String raw) {
    final handler = onStartTag;
    handler == null ? _out.write(raw) : handler(tag, raw);
  }

  void _endTag(EndTag tag, String raw) {
    final handler = onEndTag;
    handler == null ? _out.write(raw) : handler(tag, raw);
  }

  void _text(String raw, {required bool rawText, required bool decode}) {
    final handler = onText;
    if (handler == null) {
      _out.write(raw);
      return;
    }
    _rawTextContext = rawText;
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    handler(decode ? _decode(normalized, attribute: false) : normalized, raw);
    _rawTextContext = false;
  }
}

/// parse5's `escapeAttribute` (of `entities`): `&`, `"` and the no-break
/// space.
String escapeAttribute(String value) {
  if (!value.contains(RegExp('[&"\u00A0]'))) return value;
  final out = StringBuffer();
  for (final c in value.runes) {
    switch (c) {
      case 0x26:
        out.write('&amp;');
      case 0x22:
        out.write('&quot;');
      case 0xA0:
        out.write('&nbsp;');
      default:
        out.writeCharCode(c);
    }
  }
  return out.toString();
}

/// parse5's `escapeText`: `&`, `<`, `>` and the no-break space.
String escapeText(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('\u00A0', '&nbsp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

enum _Namespace { html, svg, mathml }

enum _TextState { data, rcdata, rawtext, scriptData, plaintext }

class _Tokenizer {
  _Tokenizer(this.html, this.stream);

  final String html;
  final RewritingStream stream;
  int pos = 0;

  /// The start of the raw text not written yet.
  int textStart = 0;
  _TextState state = _TextState.data;

  /// The element whose end tag ends [state] (rcdata, rawtext, scriptData).
  String lastStartTag = '';
  final List<_Namespace> namespaces = [_Namespace.html];

  bool get inForeignContent => namespaces.last != _Namespace.html;

  void run() {
    final n = html.length;
    while (pos < n) {
      switch (state) {
        case _TextState.plaintext:
          pos = n;
        case _TextState.rcdata || _TextState.rawtext:
          _rawText(scriptData: false);
        case _TextState.scriptData:
          _rawText(scriptData: true);
        case _TextState.data:
          _data();
      }
    }
    _flushText(n, state);
  }

  /// Writes the text from [textStart] to [end], read in [context].
  void _flushText(int end, [_TextState context = _TextState.data]) {
    if (end > textStart) {
      final rawText = !inForeignContent &&
          (context == _TextState.rawtext || context == _TextState.scriptData || context == _TextState.plaintext);
      stream._text(html.substring(textStart, end), rawText: rawText, decode: !rawText);
    }
    textStart = end;
  }

  /// Writes the text before [start], then [start]..[pos] as it is (a
  /// comment, a doctype, a CDATA section).
  void _rawSegment(int start) {
    _flushText(start);
    stream.emitRaw(html.substring(start, pos));
    textStart = pos;
  }

  static bool _isAlpha(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
  static bool _isSpace(int c) => c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D || c == 0x20;

  int _at(int i) => i < html.length ? html.codeUnitAt(i) : -1;

  void _data() {
    final lt = html.indexOf('<', pos);
    if (lt < 0) {
      pos = html.length;
      return;
    }
    pos = lt;
    final next = _at(lt + 1);
    if (_isAlpha(next)) {
      _flushText(lt);
      _tag(lt, end: false);
    } else if (next == 0x2F /* / */) {
      final after = _at(lt + 2);
      if (_isAlpha(after)) {
        _flushText(lt);
        _tag(lt, end: true);
      } else if (after == 0x3E /* > */) {
        // `</>`: dropped by the tokenizer, kept here.
        pos = lt + 3;
        _rawSegment(lt);
      } else {
        // A bogus comment up to `>`.
        _skipTo('>', lt + 2);
        _rawSegment(lt);
      }
    } else if (next == 0x21 /* ! */) {
      if (html.startsWith('<!--', lt)) {
        _comment(lt);
      } else if (inForeignContent && html.startsWith('<![CDATA[', lt)) {
        final end = html.indexOf(']]>', lt + 9);
        pos = end < 0 ? html.length : end + 3;
      } else {
        // A doctype or a bogus comment up to `>`.
        _skipTo('>', lt + 2);
      }
      _rawSegment(lt);
    } else if (next == 0x3F /* ? */) {
      _skipTo('>', lt + 2);
      _rawSegment(lt);
    } else {
      pos = lt + 1;
    }
  }

  void _skipTo(String s, int from) {
    final end = html.indexOf(s, from);
    pos = end < 0 ? html.length : end + s.length;
  }

  void _comment(int lt) {
    // `<!-->` and `<!--->` end at once (abrupt closing of empty comment).
    var i = lt + 4;
    if (_at(i) == 0x3E) {
      pos = i + 1;
      return;
    }
    if (_at(i) == 0x2D && _at(i + 1) == 0x3E) {
      pos = i + 2;
      return;
    }
    while (i < html.length) {
      final dash = html.indexOf('--', i);
      if (dash < 0) break;
      if (_at(dash + 2) == 0x3E) {
        pos = dash + 3;
        return;
      }
      if (_at(dash + 2) == 0x21 && _at(dash + 3) == 0x3E) {
        pos = dash + 4;
        return;
      }
      i = dash + 1;
    }
    pos = html.length;
  }

  /// The contents of a raw text element, up to its end tag.
  void _rawText({required bool scriptData}) {
    final close = scriptData ? _scriptDataEnd(pos) : _appropriateEndTag(pos);
    if (close < 0) {
      pos = html.length;
      return;
    }
    pos = close;
    final context = state;
    state = _TextState.data;
    _flushText(close, context);
    _tag(close, end: true);
  }

  /// The offset of the end tag of [lastStartTag] from [from] (an
  /// "appropriate end tag token"), or -1.
  int _appropriateEndTag(int from) {
    var i = from;
    while (true) {
      final at = html.indexOf('</', i);
      if (at < 0) return -1;
      if (_isEndTagOf(at)) return at;
      i = at + 2;
    }
  }

  bool _isEndTagOf(int at) {
    final name = lastStartTag;
    final end = at + 2 + name.length;
    if (end > html.length || html.substring(at + 2, end).toLowerCase() != name) return false;
    final c = _at(end);
    return c == 0x2F || c == 0x3E || _isSpace(c);
  }

  /// The end of script data (with the escaped and double escaped states of
  /// `<!-- <script> ... </script> -->`).
  int _scriptDataEnd(int from) {
    var i = from;
    var escaped = false;
    var doubleEscaped = false;
    bool tagAt(int at, String name) {
      final end = at + name.length;
      if (end > html.length || html.substring(at, end).toLowerCase() != name) return false;
      final c = _at(end);
      return c == 0x2F || c == 0x3E || _isSpace(c);
    }

    while (i < html.length) {
      final c = html.codeUnitAt(i);
      if (!escaped) {
        if (html.startsWith('<!--', i)) {
          escaped = true;
          // `<!--` leaves the `--` of the escape start: `<!-->` ends at once.
          i += 4;
          if (_at(i) == 0x3E) escaped = false;
          continue;
        }
        if (c == 0x3C && _at(i + 1) == 0x2F && tagAt(i + 2, 'script')) return i;
        i++;
        continue;
      }
      if (html.startsWith('-->', i)) {
        escaped = false;
        doubleEscaped = false;
        i += 3;
        continue;
      }
      if (c == 0x3C) {
        if (!doubleEscaped && _at(i + 1) == 0x2F && tagAt(i + 2, 'script')) return i;
        if (!doubleEscaped && tagAt(i + 1, 'script')) {
          doubleEscaped = true;
        } else if (doubleEscaped && _at(i + 1) == 0x2F && tagAt(i + 2, 'script')) {
          doubleEscaped = false;
        }
      }
      i++;
    }
    return -1;
  }

  /// A start or end tag at [lt].
  void _tag(int lt, {required bool end}) {
    var i = lt + (end ? 2 : 1);
    final nameStart = i;
    while (i < html.length) {
      final c = html.codeUnitAt(i);
      if (_isSpace(c) || c == 0x2F || c == 0x3E) break;
      i++;
    }
    final name = html.substring(nameStart, i).toLowerCase();
    final attrs = <HtmlAttribute>[];
    final seen = <String>{};
    var selfClosing = false;
    while (true) {
      while (i < html.length && _isSpace(html.codeUnitAt(i))) {
        i++;
      }
      if (i >= html.length) {
        // EOF in a tag: the tokenizer emits nothing; the text stays.
        pos = html.length;
        return;
      }
      final c = html.codeUnitAt(i);
      if (c == 0x3E) {
        i++;
        break;
      }
      if (c == 0x2F) {
        i++;
        if (_at(i) == 0x3E) {
          selfClosing = true;
          i++;
          break;
        }
        continue;
      }
      // Attribute name (a leading `=` is part of it).
      final attrStart = i;
      i++;
      while (i < html.length) {
        final d = html.codeUnitAt(i);
        if (_isSpace(d) || d == 0x2F || d == 0x3E || d == 0x3D) break;
        i++;
      }
      final attrName = html.substring(attrStart, i).toLowerCase();
      while (i < html.length && _isSpace(html.codeUnitAt(i))) {
        i++;
      }
      var value = '';
      if (_at(i) == 0x3D) {
        i++;
        while (i < html.length && _isSpace(html.codeUnitAt(i))) {
          i++;
        }
        final q = _at(i);
        if (q == 0x22 || q == 0x27) {
          final close = html.indexOf(String.fromCharCode(q), i + 1);
          if (close < 0) {
            pos = html.length;
            return;
          }
          value = html.substring(i + 1, close);
          i = close + 1;
        } else {
          final valueStart = i;
          while (i < html.length) {
            final d = html.codeUnitAt(i);
            if (_isSpace(d) || d == 0x3E) break;
            i++;
          }
          value = html.substring(valueStart, i);
        }
        value = decodeAttributeValue(value.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
      }
      if (seen.add(attrName)) attrs.add(HtmlAttribute(attrName, value));
    }
    pos = i;
    textStart = i;
    final raw = html.substring(lt, i);
    if (end) {
      final tag = EndTag(name);
      _feedbackEndTag(tag);
      stream._endTag(tag, raw);
    } else {
      final tag = StartTag(name, attrs, selfClosing: selfClosing);
      _feedbackStartTag(tag);
      stream._startTag(tag, raw);
    }
  }

  // parse5's ParserFeedbackSimulator.

  void _feedbackStartTag(StartTag tag) {
    final name = tag.tagName;
    if (name == 'svg') {
      namespaces.add(_Namespace.svg);
    } else if (name == 'math') {
      namespaces.add(_Namespace.mathml);
    }
    if (inForeignContent) {
      if (_causesExit(tag)) {
        namespaces.removeLast();
      } else {
        final ns = namespaces.last;
        if (ns == _Namespace.mathml) {
          for (final a in tag.attrs) {
            if (a.name == 'definitionurl') a.name = 'definitionURL';
          }
        } else {
          tag.tagName = _svgTagNames[name] ?? name;
          for (final a in tag.attrs) {
            a.name = _svgAttributes[a.name] ?? a.name;
          }
        }
        if (!tag.selfClosing && _isIntegrationPoint(tag, ns)) namespaces.add(_Namespace.html);
        return;
      }
    }
    if (name == 'image') tag.tagName = 'img';
    if (tag.selfClosing) return;
    switch (name) {
      case 'title' || 'textarea':
        state = _TextState.rcdata;
      case 'style' || 'xmp' || 'iframe' || 'noembed' || 'noframes' || 'noscript':
        state = _TextState.rawtext;
      case 'script':
        state = _TextState.scriptData;
      case 'plaintext':
        state = _TextState.plaintext;
      default:
        return;
    }
    lastStartTag = name;
  }

  void _feedbackEndTag(EndTag tag) {
    final name = tag.tagName;
    if (!inForeignContent) {
      final previous = namespaces.length > 1 ? namespaces[namespaces.length - 2] : null;
      // The end of an HTML integration point.
      if (previous != null && previous != _Namespace.html && _integrationPointNames(previous).contains(name)) {
        namespaces.removeLast();
      }
    } else if ((name == 'svg' && namespaces.last == _Namespace.svg) ||
        (name == 'math' && namespaces.last == _Namespace.mathml)) {
      namespaces.removeLast();
    }
    if (namespaces.last == _Namespace.svg) tag.tagName = _svgTagNames[name] ?? name;
  }

  static Set<String> _integrationPointNames(_Namespace ns) => ns == _Namespace.svg
      ? const {'foreignobject', 'foreignObject', 'desc', 'title'}
      : const {'annotation-xml', 'mi', 'mo', 'mn', 'ms', 'mtext'};

  static bool _isIntegrationPoint(StartTag tag, _Namespace ns) {
    if (ns == _Namespace.svg) return const {'foreignObject', 'desc', 'title'}.contains(tag.tagName);
    if (const {'mi', 'mo', 'mn', 'ms', 'mtext'}.contains(tag.tagName)) return true;
    if (tag.tagName == 'annotation-xml') {
      final encoding = tag.attribute('encoding')?.toLowerCase();
      return encoding == 'text/html' || encoding == 'application/xhtml+xml';
    }
    return false;
  }

  static bool _causesExit(StartTag tag) {
    if (tag.tagName == 'font') {
      return tag.attrs.any((a) => a.name == 'color' || a.name == 'size' || a.name == 'face');
    }
    return _exitsForeignContent.contains(tag.tagName);
  }
}

const Set<String> _exitsForeignContent = {
  'b', 'big', 'blockquote', 'body', 'br', 'center', 'code', 'dd', 'div', 'dl', 'dt', 'em', 'embed', //
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'hr', 'i', 'img', 'li', 'listing', 'menu', 'meta', 'nobr',
  'ol', 'p', 'pre', 'ruby', 's', 'small', 'span', 'strong', 'strike', 'sub', 'sup', 'table', 'tt', 'u',
  'ul', 'var',
};

/// The SVG element names with capitals (HTML spec, "adjust SVG tag names").
const Map<String, String> _svgTagNames = {
  'altglyph': 'altGlyph',
  'altglyphdef': 'altGlyphDef',
  'altglyphitem': 'altGlyphItem',
  'animatecolor': 'animateColor',
  'animatemotion': 'animateMotion',
  'animatetransform': 'animateTransform',
  'clippath': 'clipPath',
  'feblend': 'feBlend',
  'fecolormatrix': 'feColorMatrix',
  'fecomponenttransfer': 'feComponentTransfer',
  'fecomposite': 'feComposite',
  'feconvolvematrix': 'feConvolveMatrix',
  'fediffuselighting': 'feDiffuseLighting',
  'fedisplacementmap': 'feDisplacementMap',
  'fedistantlight': 'feDistantLight',
  'fedropshadow': 'feDropShadow',
  'feflood': 'feFlood',
  'fefunca': 'feFuncA',
  'fefuncb': 'feFuncB',
  'fefuncg': 'feFuncG',
  'fefuncr': 'feFuncR',
  'fegaussianblur': 'feGaussianBlur',
  'feimage': 'feImage',
  'femerge': 'feMerge',
  'femergenode': 'feMergeNode',
  'femorphology': 'feMorphology',
  'feoffset': 'feOffset',
  'fepointlight': 'fePointLight',
  'fespecularlighting': 'feSpecularLighting',
  'fespotlight': 'feSpotLight',
  'fetile': 'feTile',
  'feturbulence': 'feTurbulence',
  'foreignobject': 'foreignObject',
  'glyphref': 'glyphRef',
  'lineargradient': 'linearGradient',
  'radialgradient': 'radialGradient',
  'textpath': 'textPath',
};

/// The SVG attribute names with capitals (HTML spec, "adjust SVG
/// attributes").
const Map<String, String> _svgAttributes = {
  'attributename': 'attributeName',
  'attributetype': 'attributeType',
  'basefrequency': 'baseFrequency',
  'baseprofile': 'baseProfile',
  'calcmode': 'calcMode',
  'clippathunits': 'clipPathUnits',
  'diffuseconstant': 'diffuseConstant',
  'edgemode': 'edgeMode',
  'filterunits': 'filterUnits',
  'glyphref': 'glyphRef',
  'gradienttransform': 'gradientTransform',
  'gradientunits': 'gradientUnits',
  'kernelmatrix': 'kernelMatrix',
  'kernelunitlength': 'kernelUnitLength',
  'keypoints': 'keyPoints',
  'keysplines': 'keySplines',
  'keytimes': 'keyTimes',
  'lengthadjust': 'lengthAdjust',
  'limitingconeangle': 'limitingConeAngle',
  'markerheight': 'markerHeight',
  'markerunits': 'markerUnits',
  'markerwidth': 'markerWidth',
  'maskcontentunits': 'maskContentUnits',
  'maskunits': 'maskUnits',
  'numoctaves': 'numOctaves',
  'pathlength': 'pathLength',
  'patterncontentunits': 'patternContentUnits',
  'patterntransform': 'patternTransform',
  'patternunits': 'patternUnits',
  'pointsatx': 'pointsAtX',
  'pointsaty': 'pointsAtY',
  'pointsatz': 'pointsAtZ',
  'preservealpha': 'preserveAlpha',
  'preserveaspectratio': 'preserveAspectRatio',
  'primitiveunits': 'primitiveUnits',
  'refx': 'refX',
  'refy': 'refY',
  'repeatcount': 'repeatCount',
  'repeatdur': 'repeatDur',
  'requiredextensions': 'requiredExtensions',
  'requiredfeatures': 'requiredFeatures',
  'specularconstant': 'specularConstant',
  'specularexponent': 'specularExponent',
  'spreadmethod': 'spreadMethod',
  'startoffset': 'startOffset',
  'stddeviation': 'stdDeviation',
  'stitchtiles': 'stitchTiles',
  'surfacescale': 'surfaceScale',
  'systemlanguage': 'systemLanguage',
  'tablevalues': 'tableValues',
  'targetx': 'targetX',
  'targety': 'targetY',
  'textlength': 'textLength',
  'viewbox': 'viewBox',
  'viewtarget': 'viewTarget',
  'xchannelselector': 'xChannelSelector',
  'ychannelselector': 'yChannelSelector',
  'zoomandpan': 'zoomAndPan',
};

/// The named character references that may lack their `;` (HTML spec).
const Set<String> _legacyEntities = {
  'AElig', 'AMP', 'Aacute', 'Acirc', 'Agrave', 'Aring', 'Atilde', 'Auml', 'COPY', 'Ccedil', 'ETH', //
  'Eacute', 'Ecirc', 'Egrave', 'Euml', 'GT', 'Iacute', 'Icirc', 'Igrave', 'Iuml', 'LT', 'Ntilde',
  'Oacute', 'Ocirc', 'Ograve', 'Oslash', 'Otilde', 'Ouml', 'QUOT', 'REG', 'THORN', 'Uacute', 'Ucirc',
  'Ugrave', 'Uuml', 'Yacute', 'aacute', 'acirc', 'acute', 'aelig', 'agrave', 'amp', 'aring', 'atilde',
  'auml', 'brvbar', 'ccedil', 'cedil', 'cent', 'copy', 'curren', 'deg', 'divide', 'eacute', 'ecirc',
  'egrave', 'eth', 'euml', 'frac12', 'frac14', 'frac34', 'gt', 'iacute', 'icirc', 'iexcl', 'igrave',
  'iquest', 'iuml', 'laquo', 'lt', 'macr', 'micro', 'middot', 'nbsp', 'not', 'ntilde', 'oacute', 'ocirc',
  'ograve', 'ordf', 'ordm', 'oslash', 'otilde', 'ouml', 'para', 'plusmn', 'pound', 'quot', 'raquo', 'reg',
  'sect', 'shy', 'sup1', 'sup2', 'sup3', 'szlig', 'thorn', 'times', 'uacute', 'ucirc', 'ugrave', 'uml',
  'uuml', 'yacute', 'yen', 'yuml',
};

/// The code points of the numeric references 0x80 to 0x9F (HTML spec,
/// "numeric character reference end state").
const Map<int, int> _c1Replacements = {
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, //
  0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018,
  0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC,
  0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
};

final int _longestEntity = NAMED_ENTITIES.keys.fold(0, (m, k) => k.length > m ? k.length : m);

bool _isAlphanumeric(int c) => (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

/// [value], an attribute value, with its character references decoded as
/// the HTML tokenizer does in attribute values.
String decodeAttributeValue(String value) => _decode(value, attribute: true);

/// [value], text of the document, with its character references decoded as
/// the HTML tokenizer does in data and RCDATA.
String decodeText(String value) => _decode(value, attribute: false);

String _decode(String value, {required bool attribute}) {
  if (!value.contains('&')) return value;
  final out = StringBuffer();
  var i = 0;
  while (i < value.length) {
    final amp = value.indexOf('&', i);
    if (amp < 0) {
      out.write(value.substring(i));
      break;
    }
    out.write(value.substring(i, amp));
    i = amp + 1;
    if (i < value.length && value.codeUnitAt(i) == 0x23 /* # */) {
      var j = i + 1;
      final hex = j < value.length && (value.codeUnitAt(j) | 0x20) == 0x78 /* x */;
      if (hex) j++;
      final digitsStart = j;
      while (j < value.length &&
          (hex ? RegExp('[0-9A-Fa-f]').hasMatch(value[j]) : RegExp('[0-9]').hasMatch(value[j]))) {
        j++;
      }
      if (j == digitsStart) {
        out.write('&');
        continue;
      }
      var code = int.tryParse(value.substring(digitsStart, j), radix: hex ? 16 : 10) ?? 0x110000;
      if (j < value.length && value.codeUnitAt(j) == 0x3B) j++;
      if (code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
        code = 0xFFFD;
      } else {
        code = _c1Replacements[code] ?? code;
      }
      out.writeCharCode(code);
      i = j;
      continue;
    }
    // The longest name that matches, with its `;` or a legacy one without.
    String? match;
    var matchEnd = i;
    final limit = i + _longestEntity + 1 < value.length ? i + _longestEntity + 1 : value.length;
    for (var j = limit; j > i; j--) {
      final candidate = value.substring(i, j);
      if (candidate.endsWith(';')) {
        if (NAMED_ENTITIES.containsKey(candidate.substring(0, candidate.length - 1))) {
          match = candidate;
          matchEnd = j;
          break;
        }
      } else if (_legacyEntities.contains(candidate)) {
        match = candidate;
        matchEnd = j;
        break;
      }
    }
    if (match == null) {
      out.write('&');
      continue;
    }
    final semicolon = match.endsWith(';');
    // In attributes, a legacy reference followed by `=` or an alphanumeric
    // character is not one.
    if (attribute && !semicolon && matchEnd < value.length) {
      final next = value.codeUnitAt(matchEnd);
      if (next == 0x3D || _isAlphanumeric(next)) {
        out.write('&');
        continue;
      }
    }
    out.write(NAMED_ENTITIES[semicolon ? match.substring(0, match.length - 1) : match]);
    i = matchEnd;
  }
  return out.toString();
}
