// Port of Beasties 0.5 (src/runtime.ts).
//
// Finds the critical part of compiled stylesheets (compiler.dart) for a
// rendered document in one pass over its HTML, without a DOM, and writes it in
// the document, whose other bytes stay as they are.
import 'dart:collection';
import 'dart:typed_data';

import 'compiler.dart';
import 'css_what.dart';
import 'fonts.dart';

const Set<String> _voidElements = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr', //
};
const Set<String> _rawTextElements = {'script', 'style', 'textarea', 'title', 'xmp'};

/// The raw text elements whose text is rendered.
const Set<String> _renderedRawTextElements = {'textarea', 'xmp'};

/// The attributes whose value can be rendered.
const Set<String> _renderedAttributes = {'alt', 'label', 'placeholder', 'title', 'value'};

const int _gt = 0x3E, _slash = 0x2F, _equals = 0x3D;

bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x09 || c == 0x0D || c == 0x0C;

bool _isLetter(int c) => c | 0x20 >= 0x61 && c | 0x20 <= 0x7A;

final RegExp _spaces = RegExp(r'[ \t\n\f\r]+');

/// A `<link rel="stylesheet">` or a preloaded font of a document.
class _Link {
  _Link(this.start, this.end, this.element);
  final int start;
  final int end;
  final _Element element;
}

/// What a document has.
class _Document {
  final Set<String> tags = {};
  final Set<String> classes = {};
  final Set<String> ids = {};
  final Set<String> attributes = {};

  /// The characters of its text, when they matter and were understood.
  Set<int>? chars;

  /// Whether each program matches something.
  late final Uint8List matched;

  final List<_Link> links = [];

  /// The `ngCspNonce` of the document.
  String? nonce;

  /// What makes two documents have the same critical CSS.
  late final String fingerprint = [
    for (final set in [tags, classes, ids, attributes]) ...[...set, '\n'],
    ...?chars,
    '\n',
    ...matched,
  ].join(' ');

  void _add(_Element element) {
    tags.add(element.tag);
    if (element.id case final id?) ids.add(id);
    classes.addAll(element.classes);
    attributes.addAll(element.attributes.keys);
  }
}

class _Element {
  _Element(this.tag);

  final String tag;
  String? id;
  List<String> classes = const [];

  /// The values by the lowercased name; null for an attribute without one.
  final Map<String, String?> attributes = {};

  bool _hasToken(String name, String value) => attributes[name]?.toLowerCase().split(_spaces).contains(value) ?? false;

  bool get isStylesheetLink => tag == 'link' && attributes['rel']?.trim().toLowerCase() == 'stylesheet';
  bool get isFontPreload => tag == 'link' && _hasToken('rel', 'preload') && attributes['as']?.toLowerCase() == 'font';

  bool matches(CompoundSelector selector) {
    if (selector.tag != null && selector.tag != tag) return false;
    for (final id in selector.ids) {
      if (this.id != id) return false;
    }
    for (final name in selector.classes) {
      if (!classes.contains(name)) return false;
    }
    return selector.attributes.every(_matchesAttribute);
  }

  bool _matchesAttribute(AttributeToken test) {
    if (!attributes.containsKey(test.name)) return false;
    var value = attributes[test.name] ?? '';
    var expected = test.value;
    if (test.ignoreCase) {
      value = value.toLowerCase();
      expected = expected.toLowerCase();
    }
    return switch (test.action) {
      AttributeAction.exists => true,
      AttributeAction.equals => value == expected,
      AttributeAction.hyphen => value == expected || value.startsWith('$expected-'),
      _ when expected.isEmpty => false,
      AttributeAction.element => value.split(_spaces).contains(expected),
      AttributeAction.start => value.startsWith(expected),
      AttributeAction.end => value.endsWith(expected),
      AttributeAction.any => value.contains(expected),
      AttributeAction.not => false,
    };
  }
}

/// The programs to match, with every compound of them in one list: a position
/// in it is how far a match got.
class _Programs {
  _Programs(List<SelectorProgram> programs) : count = programs.length {
    for (final (program, p) in programs.indexed) {
      final start = steps.length;
      for (final (c, compound) in p.compounds.indexed) {
        steps.add((compound: compound, edge: c < p.combinators.length ? p.combinators[c] : null, program: program));
      }
      // The start is tried only on the elements that have this of it.
      final first = p.compounds.first;
      if (first.classes.isNotEmpty) {
        (_byClass[first.classes.first] ??= []).add(start);
      } else if (first.ids.isNotEmpty) {
        (_byId[first.ids.first] ??= []).add(start);
      } else if (first.tag != null) {
        (_byTag[first.tag!] ??= []).add(start);
      } else if (first.attributes.isNotEmpty) {
        (_byAttribute[first.attributes.first.name] ??= []).add(start);
      } else {
        _universal.add(start);
      }
    }
  }

  final int count;

  /// [Combinator] after the compound: null in the last one of a program.
  final List<({CompoundSelector compound, Combinator? edge, int program})> steps = [];
  final Map<String, List<int>> _byClass = {};
  final Map<String, List<int>> _byId = {};
  final Map<String, List<int>> _byTag = {};
  final Map<String, List<int>> _byAttribute = {};
  final List<int> _universal = [];

  void _addStarts(Set<int> candidates, _Element element) {
    for (final name in element.classes) {
      if (_byClass[name] case final starts?) candidates.addAll(starts);
    }
    if (_byId[element.id] case final starts?) candidates.addAll(starts);
    if (_byTag[element.tag] case final starts?) candidates.addAll(starts);
    if (_byAttribute.isNotEmpty) {
      for (final name in element.attributes.keys) {
        if (_byAttribute[name] case final starts?) candidates.addAll(starts);
      }
    }
    candidates.addAll(_universal);
  }
}

/// An open element: the positions that its children can go on from.
class _Frame {
  _Frame(this.descendantCount, this.child);

  /// How many of the positions for descendants are of it and of the elements
  /// around it.
  final int descendantCount;
  final List<int> child;

  /// After the last child, and after any of them.
  List<int> adjacent = const [];
  Set<int>? sibling;
}

_Document _scan(String html, _Programs programs, {required bool withChars}) {
  final document = _Document()..matched = Uint8List(programs.count);
  final text = withChars ? TextCodepoints() : null;
  final length = html.length;
  final candidates = <int>{};
  final descendants = <int>[];
  final isDescendant = Uint8List(programs.steps.length);
  final frames = [_Frame(0, const [])];
  var noscript = 0;
  var i = 0;
  while (i < length) {
    final open = html.indexOf('<', i);
    text?.add(html, i, open == -1 ? length : open);
    if (open == -1) break;
    i = open;
    int afterNext(String end, int from) {
      final at = html.indexOf(end, from);
      return at == -1 ? length : at + end.length;
    }

    final next = i + 1 < length ? html.codeUnitAt(i + 1) : 0;
    if (next == _slash) {
      if (frames.length > 1) {
        frames.removeLast();
        final kept = frames.last.descendantCount;
        while (descendants.length > kept) {
          isDescendant[descendants.removeLast()] = 0;
        }
      }
      if (_startsWithTag(html, i + 2, 'noscript') && noscript > 0) noscript--;
      i = afterNext('>', i);
      continue;
    }
    if (next == 0x21 || next == 0x3F) {
      i = html.startsWith('<!--', i) ? afterNext('-->', i + 4) : afterNext('>', i);
      continue;
    }
    if (!_isLetter(next)) {
      text?.add(html, i, i + 1);
      i++;
      continue;
    }

    var pos = i + 1;
    while (pos < length) {
      final c = html.codeUnitAt(pos);
      if (_isSpace(c) || c == _slash || c == _gt) break;
      pos++;
    }
    final element = _Element(html.substring(i + 1, pos).toLowerCase());
    var selfClosing = false;
    while (pos < length) {
      final c = html.codeUnitAt(pos);
      if (_isSpace(c)) {
        pos++;
        continue;
      }
      if (c == _gt) break;
      if (c == _slash) {
        selfClosing = true;
        pos++;
        continue;
      }
      selfClosing = false;
      final nameStart = pos;
      // A name can start with an equals sign.
      pos++;
      while (pos < length) {
        final c = html.codeUnitAt(pos);
        if (_isSpace(c) || c == _equals || c == _slash || c == _gt) break;
        pos++;
      }
      final name = html.substring(nameStart, pos).toLowerCase();
      var p = pos;
      while (p < length && _isSpace(html.codeUnitAt(p))) {
        p++;
      }
      String? value;
      if (p < length && html.codeUnitAt(p) == _equals) {
        pos = p + 1;
        while (pos < length && _isSpace(html.codeUnitAt(pos))) {
          pos++;
        }
        int valueStart, valueEnd;
        final quote = pos < length ? html[pos] : '';
        if (quote == '"' || quote == "'") {
          valueStart = pos + 1;
          final close = html.indexOf(quote, valueStart);
          valueEnd = close == -1 ? length : close;
          pos = close == -1 ? length : close + 1;
        } else {
          valueStart = pos;
          while (pos < length && !_isSpace(html.codeUnitAt(pos)) && html.codeUnitAt(pos) != _gt) {
            pos++;
          }
          valueEnd = pos;
        }
        if (_renderedAttributes.contains(name)) text?.add(html, valueStart, valueEnd);
        value = _decodeEntities(html.substring(valueStart, valueEnd));
      }
      // The first one counts.
      if (element.attributes.containsKey(name)) continue;
      element.attributes[name] = value;
      if (value == null) continue;
      if (name == 'class') {
        element.classes = [
          for (final c in value.split(_spaces))
            if (c.isNotEmpty) c,
        ];
      } else if (name == 'id') {
        final id = value.trim();
        if (id.isNotEmpty) element.id = id;
      }
    }
    final end = pos < length ? pos + 1 : length;
    document._add(element);
    document.nonce ??= element.attributes['ngcspnonce'];
    // The ones of a noscript are already a fallback.
    if (noscript == 0 && (element.isStylesheetLink || element.isFontPreload)) {
      document.links.add(_Link(i, end, element));
    }

    final frame = frames.last;
    candidates
      ..clear()
      ..addAll(descendants)
      ..addAll(frame.child)
      ..addAll(frame.adjacent);
    if (frame.sibling case final sibling?) candidates.addAll(sibling);
    programs._addStarts(candidates, element);
    frame.adjacent = const [];
    List<int>? toDescendants, toChildren, toAdjacent, toSiblings;
    for (final position in candidates) {
      final step = programs.steps[position];
      if (!element.matches(step.compound)) continue;
      switch (step.edge) {
        case null:
          document.matched[step.program] = 1;
        case Combinator.descendant:
          (toDescendants ??= []).add(position + 1);
        case Combinator.child:
          (toChildren ??= []).add(position + 1);
        case Combinator.adjacent:
          (toAdjacent ??= []).add(position + 1);
        default:
          (toSiblings ??= []).add(position + 1);
      }
    }
    if (toAdjacent != null) frame.adjacent = toAdjacent;
    if (toSiblings != null) (frame.sibling ??= {}).addAll(toSiblings);

    i = end;
    if (selfClosing || _voidElements.contains(element.tag)) continue;
    if (_rawTextElements.contains(element.tag)) {
      var close = html.indexOf('</', i);
      while (close != -1 && !_startsWithTag(html, close + 2, element.tag)) {
        close = html.indexOf('</', close + 2);
      }
      if (close == -1) break;
      if (_renderedRawTextElements.contains(element.tag)) text?.add(html, i, close);
      i = afterNext('>', close);
      continue;
    }
    if (element.tag == 'noscript') noscript++;
    for (final position in toDescendants ?? const <int>[]) {
      if (isDescendant[position] == 0) {
        isDescendant[position] = 1;
        descendants.add(position);
      }
    }
    frames.add(_Frame(descendants.length, toChildren ?? const []));
  }
  document.chars = text?.toSet();
  return document;
}

/// Whether [tag] is the name at [start], in any case.
bool _startsWithTag(String html, int start, String tag) {
  final end = start + tag.length;
  if (end > html.length || html.substring(start, end).toLowerCase() != tag) return false;
  if (end == html.length) return true;
  final c = html.codeUnitAt(end);
  return _isSpace(c) || c == _slash || c == _gt;
}

final RegExp _reference = RegExp('&(?:#x([0-9a-f]+);?|#([0-9]+);?|([a-z0-9]+)(;?))', caseSensitive: false);

/// The references that need no semicolon, but for `apos`.
final Map<String, String> _attributeEntities = {
  'AMP': '&', 'amp': '&', 'COPY': '\u{A9}', 'GT': '>', 'gt': '>', 'LT': '<', 'lt': '<', 'QUOT': '"', 'quot': '"', //
  'REG': '\u{AE}',
  for (final (i, name)
      in 'nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute '
              'micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring '
              'AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml '
              'times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil '
              'egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash '
              'ugrave uacute ucirc uuml yacute thorn yuml'
          .split(' ')
          .indexed)
    name: String.fromCharCode(0xA0 + i),
};

/// What the references to the C1 controls mean: the characters of
/// windows-1252.
const List<int> _c1 = [
  0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, //
  0x8F, 0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D,
  0x017E, 0x0178,
];

/// Decodes the references of an attribute value. Those that need the table of
/// all the names stay as written.
String _decodeEntities(String value) => !value.contains('&')
    ? value
    : value.replaceAllMapped(_reference, (m) {
        if (m[3] case final name?) {
          final semicolon = m[4]!.isNotEmpty;
          final char = name == 'apos' && semicolon ? "'" : _attributeEntities[name];
          return char != null && (semicolon || !value.startsWith('=', m.end)) ? char : m[0]!;
        }
        final codePoint = (m[1] != null ? int.tryParse(m[1]!, radix: 16) : int.tryParse(m[2]!)) ?? 0;
        if (codePoint <= 0 || codePoint > 0x10FFFF || codePoint >= 0xD800 && codePoint <= 0xDFFF) return '\u{FFFD}';
        return String.fromCharCode(codePoint >= 0x80 && codePoint <= 0x9F ? _c1[codePoint - 0x80] : codePoint);
      });

/// Which `@keyframes` are critical: the ones that critical rules use, all or
/// none.
enum CriticalKeyframes { critical, all, none }

/// How a stylesheet whose critical part is in the document loads the rest
/// without blocking the rendering.
enum StylesheetPreload {
  /// Its `<link>` goes to the end of `<body>`.
  body,

  /// Its `<link>` is for `print`, and a script of the document gives it its
  /// `media` back. Under a Content Security Policy the script has a nonce, and
  /// its text is always the same.
  mediaScript,

  /// As [mediaScript], with an `onload` attribute in the `<link>`.
  media,

  /// It is preloaded, and an `onload` attribute applies it.
  swap,

  /// Its `<link>` stays as it was.
  none,
}

const String _deferredMediaAttribute = 'data-beasties-media';

/// The script of [StylesheetPreload.mediaScript].
const String deferredMediaScript = "document.querySelectorAll('link[$_deferredMediaAttribute]')"
    ".forEach(function(l){l.media=l.getAttribute('$_deferredMediaAttribute');"
    "l.removeAttribute('$_deferredMediaAttribute')})";

/// The critical part of a stylesheet for a document.
typedef _Critical = ({String css, List<String> fontPreloads, int externalSize});

/// Writes the critical CSS of documents in them.
class CriticalCssProcessor {
  /// Creates a processor for documents that link [stylesheets].
  ///
  /// [cacheSize] is of how many shapes of documents the critical CSS is kept.
  /// A stylesheet smaller than [inlineThreshold], or that after its critical
  /// part would have less than [minimumExternalSize] left, is inlined as a
  /// whole, without its `<link>`.
  CriticalCssProcessor(
    this.stylesheets, {
    this.preload = StylesheetPreload.mediaScript,
    this.keyframes = CriticalKeyframes.critical,
    this.inlineFonts = false,
    this.preloadFonts = false,
    this.noscriptFallback = true,
    this.cacheSize = 100,
    this.inlineThreshold = 0,
    this.minimumExternalSize = 0,
    this.onWarning,
    this.publicPath,
  }) {
    final programs = <SelectorProgram>[];
    for (final sheet in stylesheets) {
      for (final rule in sheet.rules) {
        if (rule.fontFace?.ranges != null) _withChars = true;
        for (final condition in rule.match) {
          if (condition.program case final program?) {
            _programIndices[condition] = programs.length;
            programs.add(program);
          }
        }
      }
    }
    _programs = _Programs(programs);
  }

  final List<CriticalStylesheet> stylesheets;
  final StylesheetPreload preload;
  final CriticalKeyframes keyframes;

  /// Whether the `@font-face`s that critical rules use are critical.
  final bool inlineFonts;

  /// Whether the fonts that critical rules use are preloaded.
  final bool preloadFonts;

  /// Whether a `<noscript>` has the `<link>` of a stylesheet that a script
  /// applies.
  final bool noscriptFallback;
  final int cacheSize;
  final int inlineThreshold;
  final int minimumExternalSize;

  /// Receives the stylesheets that documents link and [stylesheets] has not.
  final void Function(String message)? onWarning;

  /// The `publicPath` of Beasties' pipeline of files (`beasties/src/index.ts`
  /// `getCssAsset`): when set (possibly empty), the stylesheets are files of
  /// an output whose URLs start with it, a URL is that of the file it names
  /// (after the public path), and the other remote stylesheets (`https?://`,
  /// `//`) are not processed. Null: a stylesheet is the one whose URL ends the
  /// link's (the server rendering of `@angular/ssr`).
  final String? publicPath;

  late final _Programs _programs;
  final Map<SelectorCondition, int> _programIndices = HashMap.identity();
  bool _withChars = false;

  /// The critical CSS of the last documents by their fingerprint, the least
  /// recently used first.
  final LinkedHashMap<String, Map<CriticalStylesheet, _Critical>> _cache = LinkedHashMap();
  final Map<CriticalStylesheet, String> _whole = HashMap.identity();

  /// [html] with the critical CSS of the stylesheets it links, whose `<link>`s
  /// then load them without blocking. A link with the attribute
  /// `data-beasties-skip` stays as it is.
  ///
  /// [nonce] is the one of the Content Security Policy for the elements
  /// written; by default the `ngCspNonce` of the document.
  String process(String html, {String? nonce}) {
    final document = _scan(html, _programs, withChars: _withChars);
    Map<CriticalStylesheet, _Critical>? results;
    final cspNonce = nonce ?? document.nonce;
    final nonceAttribute = cspNonce == null || cspNonce.isEmpty ? '' : ' nonce="${_escapeAttribute(cspNonce)}"';
    final edits = <({int start, int end, String text})>[];
    final atBodyEnd = StringBuffer();
    final critical = StringBuffer();
    final fontPreloads = <String>{};
    final existingPreloads = <String>{};
    int? firstLink;
    var deferred = false;
    for (final link in document.links) {
      final attributes = link.element.attributes;
      final href = attributes['href'];
      if (link.element.isFontPreload) {
        if (href != null) existingPreloads.add(href);
        continue;
      }
      if (href == null || href.isEmpty || attributes.containsKey('data-beasties-skip')) continue;
      final sheet = _stylesheetFor(href);
      if (sheet == null) {
        if (_cssHref.hasMatch(href)) onWarning?.call('Unable to locate stylesheet: $href');
        continue;
      }
      final result = (results ??= _cached(document))[sheet] ??= _criticalOf(sheet, document);
      final whole = sheet.size < inlineThreshold || result.externalSize < minimumExternalSize;
      critical.write(whole ? _wholeOf(sheet) : result.css);
      fontPreloads.addAll(result.fontPreloads);
      firstLink ??= link.start;
      if (whole) {
        edits.add((start: link.start, end: link.end, text: ''));
        continue;
      }
      final tag = html.substring(link.start, link.end);
      final rawMedia = attributes['media'];
      final media = rawMedia != null && rawMedia.isNotEmpty && _safeMedia.hasMatch(rawMedia) ? rawMedia : 'all';
      String? newTag;
      switch (preload) {
        case StylesheetPreload.none:
          continue;
        case StylesheetPreload.body:
          atBodyEnd.write(tag);
          edits.add((start: link.start, end: link.end, text: ''));
          continue;
        case StylesheetPreload.mediaScript:
          newTag = _setAttribute(_setAttribute(tag, 'media', 'print'), _deferredMediaAttribute, media);
          deferred = true;
        case StylesheetPreload.media:
          newTag = _setAttribute(_setAttribute(tag, 'media', 'print'), 'onload', "this.media='$media'");
        case StylesheetPreload.swap:
          newTag = _setAttribute(tag, 'onload', "this.rel='stylesheet'");
          newTag = _setAttribute(_setAttribute(newTag, 'rel', 'preload'), 'as', 'style');
      }
      if (noscriptFallback && !href.contains('</noscript>')) {
        newTag += '<noscript>${_removeAttribute(tag, 'id')}</noscript>';
      }
      edits.add((start: link.start, end: link.end, text: newTag));
    }
    fontPreloads.removeAll(existingPreloads);
    final head = StringBuffer();
    for (final font in fontPreloads) {
      head.write('<link rel="preload" as="font" crossorigin="anonymous" href="${_escapeAttribute(font)}">');
    }
    if (critical.isNotEmpty) {
      head.write('<style$nonceAttribute>${critical.toString().replaceAll(_markup, r'\3c ')}</style>');
    }
    if (deferred) atBodyEnd.write('<script$nonceAttribute>$deferredMediaScript</script>');
    if (head.isEmpty && edits.isEmpty) return html;

    if (head.isNotEmpty) {
      // Before the edit of the link at the same place.
      final at = edits.indexWhere((e) => e.start >= firstLink!);
      edits.insert(at == -1 ? edits.length : at, (start: firstLink!, end: firstLink, text: head.toString()));
    }
    if (atBodyEnd.isNotEmpty) {
      final close = html.lastIndexOf(_bodyEnd);
      final start = close == -1 ? html.length : close;
      final at = edits.indexWhere((e) => e.start >= start);
      edits.insert(at == -1 ? edits.length : at, (start: start, end: start, text: atBodyEnd.toString()));
    }
    final out = StringBuffer();
    var cursor = 0;
    for (final edit in edits) {
      out
        ..write(html.substring(cursor, edit.start))
        ..write(edit.text);
      cursor = edit.end;
    }
    out.write(html.substring(cursor));
    return out.toString();
  }

  Map<CriticalStylesheet, _Critical> _cached(_Document document) {
    if (cacheSize <= 0) return {};
    final key = document.fingerprint;
    final results = _cache.remove(key) ?? HashMap<CriticalStylesheet, _Critical>.identity();
    _cache[key] = results;
    if (_cache.length > cacheSize) _cache.remove(_cache.keys.first);
    return results;
  }

  CriticalStylesheet? _stylesheetFor(String href) {
    if (publicPath case final publicPath?) {
      var path = href.replaceFirst(RegExp('^/'), '');
      final prefix = '${publicPath.replaceAll(RegExp(r'(^/|/$)'), '')}/';
      if (path.startsWith(prefix)) path = path.substring(prefix.length).replaceFirst(RegExp('^/'), '');
      // Ignore remote stylesheets.
      if (RegExp(r'^https?://').hasMatch(path) || href.startsWith('//')) return null;
      final normalized = _normalizeHref(path);
      for (final sheet in stylesheets) {
        if (sheet.href != null && _normalizeHref(sheet.href!) == normalized) return sheet;
      }
      return null;
    }
    final normalized = _normalizeHref(href);
    for (final sheet in stylesheets) {
      if (sheet.href == null) continue;
      final sheetHref = _normalizeHref(sheet.href!);
      if (normalized == sheetHref || normalized.endsWith('/$sheetHref')) return sheet;
    }
    return null;
  }

  String _wholeOf(CriticalStylesheet sheet) =>
      _whole[sheet] ??= _assemble(sheet.rules, [for (final rule in sheet.rules) rule.text]);

  bool _matches(SelectorCondition condition, _Document document) {
    if (identical(condition, SelectorCondition.always)) return true;
    if (_programIndices[condition] case final index?) return document.matched[index] == 1;
    return document.classes.containsAll(condition.classes) &&
        document.ids.containsAll(condition.ids) &&
        document.tags.containsAll(condition.tags) &&
        document.attributes.containsAll(condition.attributes);
  }

  _Critical _criticalOf(CriticalStylesheet sheet, _Document document) {
    final rules = sheet.rules;
    final texts = List<String?>.filled(rules.length, null);
    final external = minimumExternalSize > 0 ? List<String?>.filled(rules.length, null) : null;
    final fonts = <String>{};
    final animations = <String>{};
    for (final (i, rule) in rules.indexed) {
      if (rule.fontFace != null || rule.keyframes != null) continue;
      if (rule.always) {
        texts[i] = rule.text;
        continue;
      }
      final selectors = rule.selectors;
      if (selectors == null) {
        if (rule.match.any((c) => _matches(c, document))) {
          texts[i] = rule.css;
        } else {
          external?[i] = rule.css;
        }
      } else {
        final kept = <String>[];
        final left = <String>[];
        for (final (s, selector) in selectors.indexed) {
          (_matches(rule.match[s], document) ? kept : left).add(selector);
        }
        if (kept.isNotEmpty) texts[i] = '${kept.join(',')}${rule.body}';
        if (left.isNotEmpty) external?[i] = '${left.join(',')}${rule.body}';
      }
      if (texts[i] == null) continue;
      fonts.addAll(rule.fontsUsed);
      animations.addAll(rule.keyframesUsed);
    }
    final fontPreloads = <String>{};
    for (final (i, rule) in rules.indexed) {
      if (rule.keyframes case final name?) {
        final used =
            keyframes == CriticalKeyframes.all || keyframes == CriticalKeyframes.critical && animations.contains(name);
        (used ? texts : external)?[i] = rule.css;
      } else if (rule.fontFace case (:final family, :final src, :final ranges)) {
        final used =
            family != null && fonts.contains(normalizeFontFamily(family)) && unicodeRangeUsed(ranges, document.chars);
        if (used && preloadFonts && src != null) fontPreloads.add(src.trim());
        (used && inlineFonts ? texts : external)?[i] = rule.css;
      }
    }
    return (
      css: _assemble(rules, texts),
      fontPreloads: fontPreloads.toList(),
      externalSize: external == null ? 0 : _assemble(rules, external).length,
    );
  }
}

/// Joins the [texts] of [rules] in the at-rules around them.
String _assemble(List<CriticalRule> rules, List<String?> texts) {
  final out = StringBuffer();
  var open = const <String>[];
  for (final (i, text) in texts.indexed) {
    if (text == null) continue;
    final wrap = rules[i].wrap;
    var common = 0;
    while (common < open.length && common < wrap.length && open[common] == wrap[common]) {
      common++;
    }
    out
      ..write('}' * (open.length - common))
      ..writeAll(wrap.skip(common))
      ..write(text);
    open = wrap;
  }
  out.write('}' * open.length);
  return out.toString();
}

final RegExp _cssHref = RegExp(r'\.css(?:[?#]|$)', caseSensitive: false);

/// What a `media` can have to be written in a script.
final RegExp _safeMedia = RegExp(r'^[\w\s\-(),:.]+$');

/// The `<` of what would end the `<style>`, which PostCSS escapes as well.
final RegExp _markup = RegExp(r'<(?=/?style\b|!--)', caseSensitive: false);
final RegExp _bodyEnd = RegExp(r'</body\s*>', caseSensitive: false);

String _escapeAttribute(String value) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

String _normalizeHref(String href) {
  final end = href.indexOf(RegExp('[?#]'));
  final path = end == -1 ? href : href.substring(0, end);
  return path.startsWith('./')
      ? path.substring(2)
      : path.startsWith('/')
          ? path.substring(1)
          : path;
}

/// The attribute [name] of a tag, with the space before it and its value.
RegExp _attributePattern(String name) =>
    RegExp('(\\s$name)(?:\\s*=\\s*(?:"[^"]*"|\'[^\']*\'|[^\\s>]+)|(?=[\\s/>]))', caseSensitive: false);

/// [tag] with [value] as its attribute [name], in the place of the one it has
/// or after the others.
String _setAttribute(String tag, String name, String value) {
  final written = '="${_escapeAttribute(value)}"';
  final existing = _attributePattern(name).firstMatch(tag);
  if (existing != null) return tag.replaceRange(existing.start, existing.end, '${existing[1]}$written');
  if (!tag.endsWith('>')) return tag;
  var cut = tag.length - 1;
  if (tag[cut - 1] == '/') cut--;
  while (cut > 0 && _isSpace(tag.codeUnitAt(cut - 1))) {
    cut--;
  }
  return tag.replaceRange(cut, cut, ' $name$written');
}

String _removeAttribute(String tag, String name) => tag.replaceFirst(_attributePattern(name), '');
