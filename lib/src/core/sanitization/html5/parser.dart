// WHATWG HTML tree construction
// (https://html.spec.whatwg.org/multipage/parsing.html#tree-construction and
// #parsing-html-fragments), ported from parse5 8.0.1
// (parse5/dist/parser/index.js, parser/open-element-stack.js,
// parser/formatting-element-list.js, common/foreign-content.js,
// common/html.js, common/doctype.js) and the specification text, and checked
// against the html5lib-tests tree-construction corpus
// (test/core/sanitization/html5/), as web-platform-tests keeps it now.
//
// The specification is the one of December 2026, later than parse5: `select`
// has no insertion modes of its own ("customizable select") and `<?target
// data>` is a processing instruction.
//
// Where parse5 and the specification differ, the specification is followed
// (e.g. `search`/`keygen` are special elements, CR from a character
// reference is whitespace, `</tbody>` in a row needs a `tr` in table scope,
// CDATA is allowed whenever the adjusted current node is foreign).
//
// The scripting flag defaults to false: `DOMParser` documents (the browser
// inert-body strategy this parser stands in for) have scripting disabled.
library;

import 'dom.dart';
import 'tokenizer.dart';

/// Parses [input] as a complete HTML document (the HTML parser invoked by
/// `DOMParser.parseFromString(input, 'text/html')`).
HtmlDocument parseHtmlDocument(String input, {bool scriptingEnabled = false}) {
  final builder = _TreeBuilder(HtmlDocument(), scriptingEnabled, null);
  builder.parse(input);
  return builder.document;
}

/// The HTML fragment parsing algorithm with [context] as the context
/// element (`element.innerHTML = input` for an element in an HTML document).
/// Returns a fragment holding the parsed nodes.
HtmlDocumentFragment parseHtmlFragment(String input, HtmlElement context,
    {bool scriptingEnabled = false, HtmlQuirksMode mode = HtmlQuirksMode.noQuirks}) {
  final doc = HtmlDocument()..mode = mode;
  final builder = _TreeBuilder(doc, scriptingEnabled, context);
  builder.parse(input);
  final root = doc.documentElement!;
  final fragment = HtmlDocumentFragment();
  root.moveChildrenTo(fragment);
  return fragment;
}

// ---------------------------------------------------------------------------
// Tag ids

abstract final class _T {
  static const int unknown = 0;
  static const int a = 1;
  static const int address = 2;
  static const int annotationXml = 3;
  static const int applet = 4;
  static const int area = 5;
  static const int article = 6;
  static const int aside = 7;
  static const int b = 8;
  static const int base = 9;
  static const int basefont = 10;
  static const int bgsound = 11;
  static const int big = 12;
  static const int blockquote = 13;
  static const int body = 14;
  static const int br = 15;
  static const int button = 16;
  static const int caption = 17;
  static const int center = 18;
  static const int code = 19;
  static const int col = 20;
  static const int colgroup = 21;
  static const int dd = 22;
  static const int desc = 23;
  static const int details = 24;
  static const int dialog = 25;
  static const int dir = 26;
  static const int div = 27;
  static const int dl = 28;
  static const int dt = 29;
  static const int em = 30;
  static const int embed = 31;
  static const int fieldset = 32;
  static const int figcaption = 33;
  static const int figure = 34;
  static const int font = 35;
  static const int footer = 36;
  static const int foreignObject = 37;
  static const int form = 38;
  static const int frame = 39;
  static const int frameset = 40;
  static const int h1 = 41;
  static const int h2 = 42;
  static const int h3 = 43;
  static const int h4 = 44;
  static const int h5 = 45;
  static const int h6 = 46;
  static const int head = 47;
  static const int header = 48;
  static const int hgroup = 49;
  static const int hr = 50;
  static const int html = 51;
  static const int i = 52;
  static const int iframe = 53;
  static const int image = 54;
  static const int img = 55;
  static const int input = 56;
  static const int keygen = 57;
  static const int li = 58;
  static const int link = 59;
  static const int listing = 60;
  static const int main = 61;
  static const int malignmark = 62;
  static const int marquee = 63;
  static const int math = 64;
  static const int menu = 65;
  static const int meta = 66;
  static const int mglyph = 67;
  static const int mi = 68;
  static const int mn = 69;
  static const int mo = 70;
  static const int ms = 71;
  static const int mtext = 72;
  static const int nav = 73;
  static const int nobr = 74;
  static const int noembed = 75;
  static const int noframes = 76;
  static const int noscript = 77;
  static const int object = 78;
  static const int ol = 79;
  static const int optgroup = 80;
  static const int option = 81;
  static const int p = 82;
  static const int param = 83;
  static const int plaintext = 84;
  static const int pre = 85;
  static const int rb = 86;
  static const int rp = 87;
  static const int rt = 88;
  static const int rtc = 89;
  static const int ruby = 90;
  static const int s = 91;
  static const int script = 92;
  static const int search = 93;
  static const int section = 94;
  static const int select = 95;
  static const int small = 96;
  static const int source = 97;
  static const int span = 98;
  static const int strike = 99;
  static const int strong = 100;
  static const int style = 101;
  static const int sub = 102;
  static const int summary = 103;
  static const int sup = 104;
  static const int svg = 105;
  static const int table = 106;
  static const int tbody = 107;
  static const int td = 108;
  static const int template = 109;
  static const int textarea = 110;
  static const int tfoot = 111;
  static const int th = 112;
  static const int thead = 113;
  static const int title = 114;
  static const int tr = 115;
  static const int track = 116;
  static const int tt = 117;
  static const int u = 118;
  static const int ul = 119;
  static const int variable = 120;
  static const int wbr = 121;
  static const int xmp = 122;
}

const Map<String, int> _tagIds = {
  'a': _T.a, 'address': _T.address, 'annotation-xml': _T.annotationXml, 'applet': _T.applet, //
  'area': _T.area, 'article': _T.article, 'aside': _T.aside, 'b': _T.b, 'base': _T.base, //
  'basefont': _T.basefont, 'bgsound': _T.bgsound, 'big': _T.big, 'blockquote': _T.blockquote, //
  'body': _T.body, 'br': _T.br, 'button': _T.button, 'caption': _T.caption, 'center': _T.center, //
  'code': _T.code, 'col': _T.col, 'colgroup': _T.colgroup, 'dd': _T.dd, 'desc': _T.desc, //
  'details': _T.details, 'dialog': _T.dialog, 'dir': _T.dir, 'div': _T.div, 'dl': _T.dl, //
  'dt': _T.dt, 'em': _T.em, 'embed': _T.embed, 'fieldset': _T.fieldset, 'figcaption': _T.figcaption, //
  'figure': _T.figure, 'font': _T.font, 'footer': _T.footer, 'foreignObject': _T.foreignObject, //
  'form': _T.form, 'frame': _T.frame, 'frameset': _T.frameset, 'h1': _T.h1, 'h2': _T.h2, //
  'h3': _T.h3, 'h4': _T.h4, 'h5': _T.h5, 'h6': _T.h6, 'head': _T.head, 'header': _T.header, //
  'hgroup': _T.hgroup, 'hr': _T.hr, 'html': _T.html, 'i': _T.i, 'iframe': _T.iframe, //
  'image': _T.image, 'img': _T.img, 'input': _T.input, 'keygen': _T.keygen, 'li': _T.li, //
  'link': _T.link, 'listing': _T.listing, 'main': _T.main, 'malignmark': _T.malignmark, //
  'marquee': _T.marquee, 'math': _T.math, 'menu': _T.menu, 'meta': _T.meta, 'mglyph': _T.mglyph, //
  'mi': _T.mi, 'mn': _T.mn, 'mo': _T.mo, 'ms': _T.ms, 'mtext': _T.mtext, 'nav': _T.nav, //
  'nobr': _T.nobr, 'noembed': _T.noembed, 'noframes': _T.noframes, 'noscript': _T.noscript, //
  'object': _T.object, 'ol': _T.ol, 'optgroup': _T.optgroup, 'option': _T.option, 'p': _T.p, //
  'param': _T.param, 'plaintext': _T.plaintext, 'pre': _T.pre, 'rb': _T.rb, 'rp': _T.rp, //
  'rt': _T.rt, 'rtc': _T.rtc, 'ruby': _T.ruby, 's': _T.s, 'script': _T.script, 'search': _T.search, //
  'section': _T.section, 'select': _T.select, 'small': _T.small, 'source': _T.source, //
  'span': _T.span, 'strike': _T.strike, 'strong': _T.strong, 'style': _T.style, 'sub': _T.sub, //
  'summary': _T.summary, 'sup': _T.sup, 'svg': _T.svg, 'table': _T.table, 'tbody': _T.tbody, //
  'td': _T.td, 'template': _T.template, 'textarea': _T.textarea, 'tfoot': _T.tfoot, 'th': _T.th, //
  'thead': _T.thead, 'title': _T.title, 'tr': _T.tr, 'track': _T.track, 'tt': _T.tt, 'u': _T.u, //
  'ul': _T.ul, 'var': _T.variable, 'wbr': _T.wbr, 'xmp': _T.xmp,
};

@pragma('vm:prefer-inline')
int _tagId(String name) => _tagIds[name] ?? _T.unknown;

/// https://html.spec.whatwg.org/multipage/parsing.html#special
const Set<int> _specialHtml = {
  _T.address, _T.applet, _T.area, _T.article, _T.aside, _T.base, _T.basefont, _T.bgsound, //
  _T.blockquote, _T.body, _T.br, _T.button, _T.caption, _T.center, _T.col, _T.colgroup, _T.dd, //
  _T.details, _T.dir, _T.div, _T.dl, _T.dt, _T.embed, _T.fieldset, _T.figcaption, _T.figure, //
  _T.footer, _T.form, _T.frame, _T.frameset, _T.h1, _T.h2, _T.h3, _T.h4, _T.h5, _T.h6, _T.head, //
  _T.header, _T.hgroup, _T.hr, _T.html, _T.iframe, _T.img, _T.input, _T.keygen, _T.li, _T.link, //
  _T.listing, _T.main, _T.marquee, _T.menu, _T.meta, _T.nav, _T.noembed, _T.noframes, _T.noscript, //
  _T.object, _T.ol, _T.p, _T.param, _T.plaintext, _T.pre, _T.script, _T.search, _T.section, //
  _T.select, _T.source, _T.style, _T.summary, _T.table, _T.tbody, _T.td, _T.template, _T.textarea, //
  _T.tfoot, _T.th, _T.thead, _T.title, _T.tr, _T.track, _T.ul, _T.wbr, _T.xmp,
};

const Set<int> _numberedHeaders = {_T.h1, _T.h2, _T.h3, _T.h4, _T.h5, _T.h6};

/// "has an element in scope" boundaries (HTML namespace).
const Set<int> _scopeHtml = {
  _T.applet, _T.caption, _T.html, _T.table, _T.td, _T.th, _T.marquee, _T.object, _T.select, //
  _T.template,
};
const Set<int> _scopeMathml = {_T.mi, _T.mo, _T.mn, _T.ms, _T.mtext, _T.annotationXml};
const Set<int> _scopeSvg = {_T.foreignObject, _T.desc, _T.title};

const Set<int> _impliedEndTags = {
  _T.dd, _T.dt, _T.li, _T.optgroup, _T.option, _T.p, _T.rb, _T.rp, _T.rt, _T.rtc,
};
const Set<int> _impliedEndTagsThoroughly = {
  _T.caption, _T.colgroup, _T.dd, _T.dt, _T.li, _T.optgroup, _T.option, _T.p, _T.rb, _T.rp, //
  _T.rt, _T.rtc, _T.tbody, _T.td, _T.tfoot, _T.th, _T.thead, _T.tr,
};

/// Foster-parenting targets.
const Set<int> _tableStructure = {_T.table, _T.tbody, _T.tfoot, _T.thead, _T.tr};

/// Start tags that break out of foreign content (plus `font` with
/// `color`/`face`/`size`).
const Set<int> _breakoutTags = {
  _T.b, _T.big, _T.blockquote, _T.body, _T.br, _T.center, _T.code, _T.dd, _T.div, _T.dl, _T.dt, //
  _T.em, _T.embed, _T.h1, _T.h2, _T.h3, _T.h4, _T.h5, _T.h6, _T.head, _T.hr, _T.i, _T.img, //
  _T.li, _T.listing, _T.menu, _T.meta, _T.nobr, _T.ol, _T.p, _T.pre, _T.ruby, _T.s, _T.small, //
  _T.span, _T.strong, _T.strike, _T.sub, _T.sup, _T.table, _T.tt, _T.u, _T.ul, _T.variable,
};

// ---------------------------------------------------------------------------
// Foreign content adjustments
// (https://html.spec.whatwg.org/multipage/parsing.html#adjust-svg-attributes)

const List<String> _svgAttributeNames = [
  'attributeName', 'attributeType', 'baseFrequency', 'baseProfile', 'calcMode', 'clipPathUnits', //
  'diffuseConstant', 'edgeMode', 'filterUnits', 'glyphRef', 'gradientTransform', 'gradientUnits', //
  'kernelMatrix', 'kernelUnitLength', 'keyPoints', 'keySplines', 'keyTimes', 'lengthAdjust', //
  'limitingConeAngle', 'markerHeight', 'markerUnits', 'markerWidth', 'maskContentUnits', //
  'maskUnits', 'numOctaves', 'pathLength', 'patternContentUnits', 'patternTransform', //
  'patternUnits', 'pointsAtX', 'pointsAtY', 'pointsAtZ', 'preserveAlpha', 'preserveAspectRatio', //
  'primitiveUnits', 'refX', 'refY', 'repeatCount', 'repeatDur', 'requiredExtensions', //
  'requiredFeatures', 'specularConstant', 'specularExponent', 'spreadMethod', 'startOffset', //
  'stdDeviation', 'stitchTiles', 'surfaceScale', 'systemLanguage', 'tableValues', 'targetX', //
  'targetY', 'textLength', 'viewBox', 'viewTarget', 'xChannelSelector', 'yChannelSelector', //
  'zoomAndPan',
];

const List<String> _svgTagNames = [
  'altGlyph', 'altGlyphDef', 'altGlyphItem', 'animateColor', 'animateMotion', 'animateTransform', //
  'clipPath', 'feBlend', 'feColorMatrix', 'feComponentTransfer', 'feComposite', //
  'feConvolveMatrix', 'feDiffuseLighting', 'feDisplacementMap', 'feDistantLight', 'feDropShadow', //
  'feFlood', 'feFuncA', 'feFuncB', 'feFuncG', 'feFuncR', 'feGaussianBlur', 'feImage', 'feMerge', //
  'feMergeNode', 'feMorphology', 'feOffset', 'fePointLight', 'feSpecularLighting', 'feSpotLight', //
  'feTile', 'feTurbulence', 'foreignObject', 'glyphRef', 'linearGradient', 'radialGradient', //
  'textPath',
];

final Map<String, String> _svgAttributeAdjustments = {
  for (final n in _svgAttributeNames) asciiLowerCase(n): n,
};
final Map<String, String> _svgTagAdjustments = {
  for (final n in _svgTagNames) asciiLowerCase(n): n,
};

/// Foreign attribute adjustments: name -> (prefix, local name, namespace).
const Map<String, (String?, String, String)> _foreignAttributes = {
  'xlink:actuate': ('xlink', 'actuate', HtmlNamespace.xlink),
  'xlink:arcrole': ('xlink', 'arcrole', HtmlNamespace.xlink),
  'xlink:href': ('xlink', 'href', HtmlNamespace.xlink),
  'xlink:role': ('xlink', 'role', HtmlNamespace.xlink),
  'xlink:show': ('xlink', 'show', HtmlNamespace.xlink),
  'xlink:title': ('xlink', 'title', HtmlNamespace.xlink),
  'xlink:type': ('xlink', 'type', HtmlNamespace.xlink),
  'xml:lang': ('xml', 'lang', HtmlNamespace.xml),
  'xml:space': ('xml', 'space', HtmlNamespace.xml),
  'xmlns': (null, 'xmlns', HtmlNamespace.xmlns),
  'xmlns:xlink': ('xmlns', 'xlink', HtmlNamespace.xmlns),
};

void _adjustMathmlAttributes(HtmlTagToken token) {
  final attrs = token.attributes;
  for (var i = 0; i < attrs.length; i++) {
    final a = attrs[i];
    if (a.namespaceUri == null && a.localName == 'definitionurl') {
      attrs[i] = HtmlAttribute('definitionURL', a.value);
    }
  }
}

void _adjustSvgAttributes(HtmlTagToken token) {
  final attrs = token.attributes;
  for (var i = 0; i < attrs.length; i++) {
    final a = attrs[i];
    if (a.namespaceUri != null) continue;
    final adjusted = _svgAttributeAdjustments[a.localName];
    if (adjusted != null) attrs[i] = HtmlAttribute(adjusted, a.value);
  }
}

void _adjustForeignAttributes(HtmlTagToken token) {
  final attrs = token.attributes;
  for (var i = 0; i < attrs.length; i++) {
    final a = attrs[i];
    if (a.namespaceUri != null) continue;
    final adjusted = _foreignAttributes[a.localName];
    if (adjusted != null) {
      attrs[i] = HtmlAttribute(adjusted.$2, a.value, prefix: adjusted.$1, namespaceUri: adjusted.$3);
    }
  }
}

// ---------------------------------------------------------------------------
// DOCTYPE -> document mode (https://html.spec.whatwg.org/multipage/parsing.html#the-initial-insertion-mode)

const Set<String> _quirksPublicIds = {
  '-//w3o//dtd w3 html strict 3.0//en//', '-/w3c/dtd html 4.0 transitional/en', 'html',
};

const List<String> _quirksPublicIdPrefixes = [
  '+//silmaril//dtd html pro v0r11 19970101//', '-//as//dtd html 3.0 aswedit + extensions//', //
  '-//advasoft ltd//dtd html 3.0 aswedit + extensions//', '-//ietf//dtd html 2.0 level 1//', //
  '-//ietf//dtd html 2.0 level 2//', '-//ietf//dtd html 2.0 strict level 1//', //
  '-//ietf//dtd html 2.0 strict level 2//', '-//ietf//dtd html 2.0 strict//', '-//ietf//dtd html 2.0//', //
  '-//ietf//dtd html 2.1e//', '-//ietf//dtd html 3.0//', '-//ietf//dtd html 3.2 final//', //
  '-//ietf//dtd html 3.2//', '-//ietf//dtd html 3//', '-//ietf//dtd html level 0//', //
  '-//ietf//dtd html level 1//', '-//ietf//dtd html level 2//', '-//ietf//dtd html level 3//', //
  '-//ietf//dtd html strict level 0//', '-//ietf//dtd html strict level 1//', //
  '-//ietf//dtd html strict level 2//', '-//ietf//dtd html strict level 3//', //
  '-//ietf//dtd html strict//', '-//ietf//dtd html//', '-//metrius//dtd metrius presentational//', //
  '-//microsoft//dtd internet explorer 2.0 html strict//', '-//microsoft//dtd internet explorer 2.0 html//', //
  '-//microsoft//dtd internet explorer 2.0 tables//', '-//microsoft//dtd internet explorer 3.0 html strict//', //
  '-//microsoft//dtd internet explorer 3.0 html//', '-//microsoft//dtd internet explorer 3.0 tables//', //
  '-//netscape comm. corp.//dtd html//', '-//netscape comm. corp.//dtd strict html//', //
  "-//o'reilly and associates//dtd html 2.0//", "-//o'reilly and associates//dtd html extended 1.0//", //
  "-//o'reilly and associates//dtd html extended relaxed 1.0//", //
  '-//sq//dtd html 2.0 hotmetal + extensions//', //
  '-//softquad software//dtd hotmetal pro 6.0::19990601::extensions to html 4.0//', //
  '-//softquad//dtd hotmetal pro 4.0::19971010::extensions to html 4.0//', //
  '-//spyglass//dtd html 2.0 extended//', '-//sun microsystems corp.//dtd hotjava html//', //
  '-//sun microsystems corp.//dtd hotjava strict html//', '-//w3c//dtd html 3 1995-03-24//', //
  '-//w3c//dtd html 3.2 draft//', '-//w3c//dtd html 3.2 final//', '-//w3c//dtd html 3.2//', //
  '-//w3c//dtd html 3.2s draft//', '-//w3c//dtd html 4.0 frameset//', '-//w3c//dtd html 4.0 transitional//', //
  '-//w3c//dtd html experimental 19960712//', '-//w3c//dtd html experimental 970421//', //
  '-//w3c//dtd w3 html//', '-//w3o//dtd w3 html 3.0//', '-//webtechs//dtd mozilla html 2.0//', //
  '-//webtechs//dtd mozilla html//',
];

const List<String> _html401Prefixes = ['-//w3c//dtd html 4.01 frameset//', '-//w3c//dtd html 4.01 transitional//'];
const List<String> _xhtml10Prefixes = ['-//w3c//dtd xhtml 1.0 frameset//', '-//w3c//dtd xhtml 1.0 transitional//'];

bool _startsWithAny(String s, List<String> prefixes) {
  for (final p in prefixes) {
    if (s.startsWith(p)) return true;
  }
  return false;
}

HtmlQuirksMode _documentMode(String? name, String? publicId, String? systemId, bool forceQuirks) {
  if (forceQuirks || name != 'html') return HtmlQuirksMode.quirks;
  final sys = systemId == null ? null : asciiLowerCase(systemId);
  if (sys == 'http://www.ibm.com/data/dtd/v11/ibmxhtml1-transitional.dtd') return HtmlQuirksMode.quirks;
  if (publicId != null) {
    final pub = asciiLowerCase(publicId);
    if (_quirksPublicIds.contains(pub) || _startsWithAny(pub, _quirksPublicIdPrefixes)) {
      return HtmlQuirksMode.quirks;
    }
    if (sys == null && _startsWithAny(pub, _html401Prefixes)) return HtmlQuirksMode.quirks;
    if (_startsWithAny(pub, _xhtml10Prefixes)) return HtmlQuirksMode.limitedQuirks;
    if (sys != null && _startsWithAny(pub, _html401Prefixes)) return HtmlQuirksMode.limitedQuirks;
  }
  return HtmlQuirksMode.noQuirks;
}

// ---------------------------------------------------------------------------
// Insertion modes

abstract final class _M {
  static const int initial = 0;
  static const int beforeHtml = 1;
  static const int beforeHead = 2;
  static const int inHead = 3;
  static const int inHeadNoscript = 4;
  static const int afterHead = 5;
  static const int inBody = 6;
  static const int text = 7;
  static const int inTable = 8;
  static const int inTableText = 9;
  static const int inCaption = 10;
  static const int inColumnGroup = 11;
  static const int inTableBody = 12;
  static const int inRow = 13;
  static const int inCell = 14;
  static const int inTemplate = 17;
  static const int afterBody = 18;
  static const int inFrameset = 19;
  static const int afterFrameset = 20;
  static const int afterAfterBody = 21;
  static const int afterAfterFrameset = 22;
}

/// An entry of the list of active formatting elements (null element =
/// marker).
class _Formatting {
  _Formatting(this.element, this.token);
  HtmlElement? element;
  final HtmlTagToken? token;
  bool get isMarker => element == null;
}

final _Formatting _marker = _Formatting(null, null);

class _TreeBuilder implements HtmlTokenSink {
  _TreeBuilder(this.document, this.scriptingEnabled, this.context)
      : _contextId = context == null ? _T.unknown : _tagId(context.localName);

  final HtmlDocument document;
  final bool scriptingEnabled;

  /// The fragment parsing context element (null for a document parse).
  final HtmlElement? context;
  final int _contextId;

  late final HtmlTokenizer _tokenizer;

  int _mode = _M.initial;
  int _originalMode = _M.initial;
  final List<int> _templateModes = <int>[];

  // Stack of open elements, with tag ids.
  final List<HtmlElement> _stack = <HtmlElement>[];
  final List<int> _ids = <int>[];

  // Where things are in the stack, so that no question about it walks the
  // elements: the time of an input would be quadratic in its depth.
  //
  // [_last] has the position of the last element of each key (see [_keyOf]),
  // or -1, and [_previous], for each position, that of the one before it with
  // the same key. The others have, for each position, the nearest one at or
  // below it of an element that ends a scope, that is special, that is special
  // and is not an `address`, `div` or `p`, and that is an HTML one.
  final List<int> _last = List<int>.filled(_T.xmp + 1, -1, growable: true);
  final Map<String, int> _otherKeys = <String, int>{};
  final List<int> _keys = <int>[];
  final List<int> _previous = <int>[];
  final List<int> _scopeEnds = <int>[];
  final List<int> _specials = <int>[];
  final List<int> _blocks = <int>[];
  final List<int> _htmls = <int>[];

  final List<_Formatting> _formatting = <_Formatting>[];

  HtmlElement? _headElement;
  HtmlElement? _formElement;
  bool _framesetOk = true;
  bool _fosterParenting = false;
  bool _skipNextNewLine = false;

  // Pending table character tokens.
  final StringBuffer _pendingTableText = StringBuffer();
  bool _pendingTableTextHasNonWhitespace = false;

  // Text node being appended to (its data is kept in [_textBuffer] until
  // [_flushPendingText], to keep appends linear).
  HtmlText? _pendingText;
  final StringBuffer _textBuffer = StringBuffer();

  /// What is left of the work of the algorithms for misnested formatting
  /// elements, in elements gone through.
  ///
  /// They are quadratic by specification: each paragraph of `<p><b id=1>
  /// <p><b id=2>...` gets a copy of all the `b` before it, so that 100 KB make
  /// a document of hundreds of MB. No page comes near to this limit. After it,
  /// formatting elements are no longer copied or rearranged.
  int _work = 0;
  static const int _copyWork = 20;

  void parse(String input) {
    _work = 2000000 + _copyWork * input.length;
    _tokenizer = HtmlTokenizer(input, this);
    final ctx = context;
    if (ctx != null) {
      _initFragment(ctx);
    }
    _tokenizer.run();
    _flushPendingText();
    if (_selectedContents.isNotEmpty) _cloneSelectedOptions(input.length);
  }

  // https://html.spec.whatwg.org/multipage/parsing.html#parsing-html-fragments
  void _initFragment(HtmlElement ctx) {
    if (ctx.isHtmlElement) {
      switch (_contextId) {
        case _T.title:
        case _T.textarea:
          _tokenizer.state = HtmlTokenizerState.rcdata;
        case _T.style:
        case _T.xmp:
        case _T.iframe:
        case _T.noembed:
        case _T.noframes:
          _tokenizer.state = HtmlTokenizerState.rawtext;
        case _T.script:
          _tokenizer.state = HtmlTokenizerState.scriptData;
        case _T.noscript:
          if (scriptingEnabled) _tokenizer.state = HtmlTokenizerState.rawtext;
        case _T.plaintext:
          _tokenizer.state = HtmlTokenizerState.plaintext;
      }
    }
    final root = HtmlElement('html');
    document.appendChild(root);
    _push(root, _T.html);
    if (_contextId == _T.template && ctx.isHtmlElement) _templateModes.add(_M.inTemplate);
    _resetInsertionMode();
    HtmlNode? node = ctx;
    while (node != null) {
      if (node is HtmlElement && node.isHtml('form')) {
        _formElement = node;
        break;
      }
      node = node.parentNode;
    }
  }

  // --------------------------------------------------------------------------
  // Stack of open elements

  HtmlElement get _current => _stack.last;
  int get _currentId => _ids.last;

  @pragma('vm:prefer-inline')
  bool _isHtmlId(int index, int id) => _ids[index] == id && _stack[index].namespaceUri == HtmlNamespace.html;

  @pragma('vm:prefer-inline')
  bool _currentIs(int id) => _stack.isNotEmpty && _isHtmlId(_stack.length - 1, id);

  /// "adjusted current node".
  HtmlElement? get _adjustedCurrent {
    if (_stack.isEmpty) return null;
    if (context != null && _stack.length == 1) return context;
    return _stack.last;
  }

  int get _adjustedCurrentId => context != null && _stack.length == 1 ? _contextId : _ids.last;

  /// The key in [_last] of the HTML elements [name], or of the foreign ones with
  /// this name in any case.
  int _keyOf(String name, int id, {bool foreign = false}) {
    if (!foreign && id != _T.unknown) return id;
    return _otherKeys[foreign ? '<${asciiLowerCase(name)}' : name] ??= () {
      _last.add(-1);
      return _last.length - 1;
    }();
  }

  void _push(HtmlElement element, int id) {
    final i = _stack.length;
    final below = i - 1;
    final html = element.namespaceUri == HtmlNamespace.html;
    final key = _keyOf(element.localName, id, foreign: !html);
    final special = _isSpecial(element, id);
    element.stackIndex = i;
    _stack.add(element);
    _ids.add(id);
    _keys.add(key);
    _previous.add(_last[key]);
    _last[key] = i;
    // The special elements of SVG and MathML are those that end a scope.
    _scopeEnds.add((html ? _scopeHtml.contains(id) : special) ? i : (i == 0 ? -1 : _scopeEnds[below]));
    _specials.add(special ? i : (i == 0 ? -1 : _specials[below]));
    final inline = !special || html && (id == _T.address || id == _T.div || id == _T.p);
    _blocks.add(inline ? (i == 0 ? -1 : _blocks[below]) : i);
    _htmls.add(html ? i : (i == 0 ? -1 : _htmls[below]));
  }

  void _pop() {
    _stack.removeLast().stackIndex = -1;
    _ids.removeLast();
    _last[_keys.removeLast()] = _previous.removeLast();
    _scopeEnds.removeLast();
    _specials.removeLast();
    _blocks.removeLast();
    _htmls.removeLast();
  }

  void _popUntilLength(int length) {
    if (length < 0) length = 0;
    while (_stack.length > length) {
      _pop();
    }
  }

  int _indexOf(HtmlElement element) => element.stackIndex;

  void _removeFromStack(HtmlElement element) {
    final i = _indexOf(element);
    if (i >= 0) _replaceInStack(i, i + 1, const [], const []);
  }

  /// Replaces the elements from [start] to [end].
  void _replaceInStack(int start, int end, List<HtmlElement> elements, List<int> ids) {
    final above = _stack.sublist(end), aboveIds = _ids.sublist(end);
    _popUntilLength(start);
    for (var i = 0; i < elements.length; i++) {
      _push(elements[i], ids[i]);
    }
    for (var i = 0; i < above.length; i++) {
      _push(above[i], aboveIds[i]);
    }
  }

  /// The position of the last element of those in [ids], or -1.
  int _lastOf(Iterable<int> ids) {
    var last = -1;
    for (final id in ids) {
      if (_last[id] > last) last = _last[id];
    }
    return last;
  }

  /// Pops until an HTML element with [id] has been popped.
  void _popUntilPopped(int id) => _popUntilLength(_last[id]);

  void _popUntilOneOfPopped(Set<int> ids) => _popUntilLength(_lastOf(ids));

  bool get _hasTemplateOnStack => _last[_T.template] >= 0;

  /// Whether the parser is parsing the contents of a `template`.
  bool get _parsingTemplateContents =>
      _hasTemplateOnStack || _contextId == _T.template && context?.namespaceUri == HtmlNamespace.html;

  bool _isSpecial(HtmlElement element, int id) {
    final ns = element.namespaceUri;
    if (ns == HtmlNamespace.html) return _specialHtml.contains(id);
    if (ns == HtmlNamespace.mathml) return _scopeMathml.contains(id);
    if (ns == HtmlNamespace.svg) return _scopeSvg.contains(id);
    return false;
  }

  /// Whether an element at [index] is in scope; an element that ends the scope
  /// is itself in it.
  bool _isInScope(int index) => index >= 0 && index >= _scopeEnds.last;

  bool _inScope(int id) => _stack.isNotEmpty && _isInScope(_last[id]);

  bool _inListItemScope(int id) => _inScope(id) && _last[id] >= _last[_T.ol] && _last[id] >= _last[_T.ul];

  bool _inButtonScope(int id) => _inScope(id) && _last[id] >= _last[_T.button];

  bool _elementInScope(HtmlElement element) => _stack.isNotEmpty && _isInScope(element.stackIndex);

  bool _numberedHeaderInScope() => _stack.isNotEmpty && _isInScope(_lastOf(_numberedHeaders));

  bool _inTableScope(int target) => _last[target] >= 0 && _last[target] >= _lastOf(const [_T.html, _T.table, _T.template]);

  /// Whether the context element of the fragment is a `select`.
  bool get _contextIsSelect => _contextId == _T.select && context?.namespaceUri == HtmlNamespace.html;

  void _generateImpliedEndTags([int except = -1]) {
    while (_stack.isNotEmpty) {
      final id = _currentId;
      if (id == except || !_impliedEndTags.contains(id) || _current.namespaceUri != HtmlNamespace.html) return;
      _pop();
    }
  }

  void _generateImpliedEndTagsThoroughly() {
    while (_stack.isNotEmpty) {
      final id = _currentId;
      if (!_impliedEndTagsThoroughly.contains(id) || _current.namespaceUri != HtmlNamespace.html) return;
      _pop();
    }
  }

  void _clearBackTo(Set<int> ids) {
    while (_stack.isNotEmpty) {
      if (ids.contains(_currentId) && _current.namespaceUri == HtmlNamespace.html) return;
      _pop();
    }
  }

  void _clearBackToTableContext() => _clearBackTo(const {_T.table, _T.template, _T.html});
  void _clearBackToTableBodyContext() => _clearBackTo(const {_T.tbody, _T.tfoot, _T.thead, _T.template, _T.html});
  void _clearBackToTableRowContext() => _clearBackTo(const {_T.tr, _T.template, _T.html});

  void _closePElement() {
    _generateImpliedEndTags(_T.p);
    _popUntilPopped(_T.p);
  }

  void _closePIfInButtonScope() {
    if (_inButtonScope(_T.p)) _closePElement();
  }

  /// The elements that [_resetInsertionMode] looks for.
  static const List<int> _resettingIds = [
    _T.td, _T.th, _T.tr, _T.tbody, _T.thead, _T.tfoot, _T.caption, _T.colgroup, _T.table, _T.template, //
    _T.head, _T.body, _T.frameset, _T.html,
  ];

  // https://html.spec.whatwg.org/multipage/parsing.html#reset-the-insertion-mode-appropriately
  void _resetInsertionMode() {
    for (var i = _lastOf(_resettingIds); i >= 0; i--) {
      final last = i == 0;
      HtmlElement node = _stack[i];
      var id = _ids[i];
      if (last && context != null) {
        node = context!;
        id = _contextId;
      }
      if (node.namespaceUri != HtmlNamespace.html) {
        if (last) {
          _mode = _M.inBody;
          return;
        }
        continue;
      }
      switch (id) {
        case _T.td:
        case _T.th:
          if (!last) {
            _mode = _M.inCell;
            return;
          }
        case _T.tr:
          _mode = _M.inRow;
          return;
        case _T.tbody:
        case _T.thead:
        case _T.tfoot:
          _mode = _M.inTableBody;
          return;
        case _T.caption:
          _mode = _M.inCaption;
          return;
        case _T.colgroup:
          _mode = _M.inColumnGroup;
          return;
        case _T.table:
          _mode = _M.inTable;
          return;
        case _T.template:
          _mode = _templateModes.last;
          return;
        case _T.head:
          if (!last) {
            _mode = _M.inHead;
            return;
          }
        case _T.body:
          _mode = _M.inBody;
          return;
        case _T.frameset:
          _mode = _M.inFrameset;
          return;
        case _T.html:
          _mode = _headElement == null ? _M.beforeHead : _M.afterHead;
          return;
      }
      if (last) {
        _mode = _M.inBody;
        return;
      }
    }
    _mode = _M.inBody;
  }

  // --------------------------------------------------------------------------
  // Insertion

  /// Resolves "the appropriate place for inserting a node" into
  /// (parent, before) and stores it in [_insertParent]/[_insertBefore].
  late HtmlParentNode _insertParent;
  static const int _maxDepth = 512;
  HtmlNode? _insertBefore;

  void _appropriatePlace([HtmlElement? overrideTarget]) {
    final target = overrideTarget ?? _current;
    if (_fosterParenting && target.namespaceUri == HtmlNamespace.html && _tableStructure.contains(_tagId(target.localName))) {
      final lastTemplate = _last[_T.template], lastTable = _last[_T.table];
      if (lastTemplate >= 0 && (lastTable < 0 || lastTemplate > lastTable)) {
        _insertParent = _stack[lastTemplate].templateContent!;
        _insertBefore = null;
        return;
      }
      if (lastTable < 0) {
        _insertParent = _stack[0];
        _insertBefore = null;
        return;
      }
      final table = _stack[lastTable];
      final parent = table.parentNode;
      if (parent != null) {
        _insertParent = parent;
        _insertBefore = table;
        return;
      }
      _insertParent = _stack[lastTable - 1];
      _insertBefore = null;
      return;
    }
    _insertParent = target.templateContent ?? target;
    _insertBefore = null;
  }

  void _insertNodeAtAppropriatePlace(HtmlNode node, [HtmlElement? overrideTarget]) {
    _appropriatePlace(overrideTarget);
    var parent = _insertParent;
    // Not in the specification: in browsers the elements and comments deeper
    // than this are siblings of the element they would be in.
    final depth = node is HtmlElement ? _stack.length : _stack.length - 1;
    if (depth > _maxDepth && overrideTarget == null && _insertBefore == null) {
      if (parent.parentNode case final above?) parent = above;
    }
    parent.insertBefore(node, _insertBefore);
  }

  HtmlElement _createElement(HtmlTagToken token, String namespace, {bool cloneAttributes = false}) {
    final List<HtmlAttribute> attrs;
    if (cloneAttributes) {
      attrs = [
        for (final a in token.attributes)
          HtmlAttribute(a.localName, a.value, prefix: a.prefix, namespaceUri: a.namespaceUri),
      ];
    } else {
      attrs = token.attributes;
    }
    return HtmlElement(token.name, namespace, attrs);
  }

  /// "insert a foreign element" / "insert an HTML element".
  HtmlElement _insertElement(HtmlTagToken token, [String namespace = HtmlNamespace.html]) {
    final element = _createElement(token, namespace);
    _insertNodeAtAppropriatePlace(element);
    _push(element, token.id);
    if (token.id == _T.unknown && element.isHtml('selectedcontent')) _selectedContents.add(element);
    return element;
  }

  HtmlElement _insertFakeElement(String name, int id) {
    final element = HtmlElement(name);
    _insertNodeAtAppropriatePlace(element);
    _push(element, id);
    return element;
  }

  void _insertComment(HtmlNode comment, [HtmlParentNode? parent]) {
    if (parent != null) {
      parent.appendChild(comment);
    } else {
      _insertNodeAtAppropriatePlace(comment);
    }
  }

  void _insertCharacters(String chars) {
    _appropriatePlace();
    final parent = _insertParent;
    if (parent is HtmlDocument) return;
    final before = _insertBefore;
    final prev = before == null ? parent.lastChild : before.previousSibling;
    if (prev is HtmlText) {
      if (!identical(prev, _pendingText)) {
        _flushPendingText();
        _pendingText = prev;
        _textBuffer.write(prev.data);
      }
      _textBuffer.write(chars);
      return;
    }
    _flushPendingText();
    final text = HtmlText('');
    parent.insertBefore(text, before);
    _pendingText = text;
    _textBuffer.write(chars);
  }

  void _flushPendingText() {
    final t = _pendingText;
    if (t != null) {
      t.data = _textBuffer.toString();
      _textBuffer.clear();
      _pendingText = null;
    }
  }

  // --------------------------------------------------------------------------
  // The selectedcontent element

  final List<HtmlElement> _selectedContents = <HtmlElement>[];

  /// Puts a copy of the selected option of each `select` in its
  /// `selectedcontent` elements
  /// (https://html.spec.whatwg.org/multipage/form-elements.html#the-selectedcontent-element).
  /// The document does it as the options are parsed; nothing sees it earlier
  /// here.
  ///
  /// Like the browsers, that do not have the last changes of the specification:
  /// nothing is done for a `select` with `multiple` or no selected option, and
  /// all the content of the option is copied.
  void _cloneSelectedOptions(int inputLength) {
    // The copies of a long option in many elements are quadratic in the input.
    // This is far from what a page has.
    var budget = 100000 + 8 * inputLength;
    final selected = <HtmlElement, HtmlElement?>{};
    for (final target in _selectedContents) {
      HtmlElement? select;
      var disabled = false;
      for (HtmlNode? n = target.parentNode; n != null && !disabled; n = n.parentNode) {
        if (n is! HtmlElement || !n.isHtmlElement) continue;
        if (n.localName == 'select') {
          disabled = select != null;
          select ??= n;
        } else {
          disabled = n.localName == 'option' || n.localName == 'selectedcontent';
        }
      }
      if (select == null || disabled) continue;
      final option = selected.containsKey(select) ? selected[select] : selected[select] = _selectedOption(select);
      if (option == null) continue;
      // An option in the element itself goes away when it is copied to it, as
      // soon as it starts.
      var inside = false;
      for (HtmlNode? n = option; n != null && !inside; n = n.parentNode) {
        inside = identical(n, target);
      }
      target.removeAllChildren();
      if (!inside) budget = _cloneChildren(option, target, budget);
      if (budget <= 0) return;
    }
  }

  /// The option of [select] that is selected as the document is parsed.
  static HtmlElement? _selectedOption(HtmlElement select) {
    if (select.hasAttribute('multiple')) return null;
    HtmlElement? selected, firstEnabled;
    HtmlNode? node = select.firstChild;
    while (node != null) {
      var enter = true;
      if (node is HtmlElement && node.isHtmlElement) {
        switch (node.localName) {
          case 'option':
            enter = false;
            if (node.hasAttribute('selected')) selected = node;
            if (firstEnabled == null && !_isDisabledOption(node, select)) firstEnabled = node;
          case 'select' || 'hr' || 'datalist':
            enter = false;
          case 'optgroup':
            enter = _optgroupOf(node, select) == null;
        }
      }
      node = _following(node, select, enter: enter);
    }
    if (selected != null) return selected;
    final size = RegExp(r'^[\t\n\f\r ]*\+?([0-9]+)').firstMatch(select.getAttribute('size') ?? '')?[1];
    // Zero is as no size.
    final shown = size == null ? 1 : int.tryParse(size) ?? 2;
    return shown <= 1 ? firstEnabled : null;
  }

  static bool _isDisabledOption(HtmlElement option, HtmlElement select) =>
      option.hasAttribute('disabled') || (_optgroupOf(option, select)?.hasAttribute('disabled') ?? false);

  /// The nearest `optgroup` of [select] that [element] is in.
  static HtmlElement? _optgroupOf(HtmlElement element, HtmlElement select) {
    for (HtmlNode? n = element.parentNode; n != null && !identical(n, select); n = n.parentNode) {
      if (n is HtmlElement && n.isHtml('optgroup')) return n;
    }
    return null;
  }

  /// The node after [node] in tree order, in [root].
  static HtmlNode? _following(HtmlNode node, HtmlNode root, {required bool enter}) {
    if (enter && node is HtmlParentNode && node.firstChild != null) return node.firstChild;
    HtmlNode? n = node;
    while (n != null && !identical(n, root)) {
      if (n.nextSibling != null) return n.nextSibling;
      n = n.parentNode;
    }
    return null;
  }

  /// Appends copies of the children of [source] to [target] until [budget],
  /// in nodes and characters, is spent, and returns the rest of it.
  static int _cloneChildren(HtmlParentNode source, HtmlParentNode target, int budget) {
    final pending = <(HtmlParentNode, HtmlParentNode)>[(source, target)];
    while (pending.isNotEmpty) {
      final (from, to) = pending.removeLast();
      for (var c = from.firstChild; c != null; c = c.nextSibling) {
        if (budget <= 0) return budget;
        budget--;
        switch (c) {
          case HtmlText():
            budget -= c.data.length;
            to.appendChild(HtmlText(c.data));
          case HtmlComment():
            budget -= c.data.length;
            to.appendChild(HtmlComment(c.data));
          case HtmlProcessingInstruction():
            budget -= c.data.length;
            to.appendChild(HtmlProcessingInstruction(c.target, c.data));
          case HtmlElement():
            for (final a in c.attributes) {
              budget -= a.localName.length + a.value.length;
            }
            final copy = HtmlElement(c.localName, c.namespaceUri, [
              for (final a in c.attributes)
                HtmlAttribute(a.localName, a.value, prefix: a.prefix, namespaceUri: a.namespaceUri),
            ]);
            to.appendChild(copy);
            pending.add((c, copy));
            if (c.templateContent case final content?) pending.add((content, copy.templateContent!));
        }
      }
    }
    return budget;
  }

  // --------------------------------------------------------------------------
  // Active formatting elements

  void _pushFormatting(HtmlElement element, HtmlTagToken token) {
    // Noah's Ark clause.
    var count = 0;
    var earliest = -1;
    for (var i = _work > 0 ? _formatting.length - 1 : -1; i >= 0; i--) {
      _work--;
      final entry = _formatting[i];
      if (entry.isMarker) break;
      final el = entry.element!;
      if (el.localName == element.localName &&
          el.namespaceUri == element.namespaceUri &&
          _sameAttributes(el.attributes, element.attributes)) {
        count++;
        earliest = i;
      }
    }
    if (count >= 3) _formatting.removeAt(earliest);
    _formatting.add(_Formatting(element, token));
  }

  static bool _sameAttributes(List<HtmlAttribute> a, List<HtmlAttribute> b) {
    if (a.length != b.length) return false;
    outer:
    for (final x in a) {
      for (final y in b) {
        if (x.localName == y.localName && x.namespaceUri == y.namespaceUri) {
          if (x.value != y.value) return false;
          continue outer;
        }
      }
      return false;
    }
    return true;
  }

  void _insertMarker() => _formatting.add(_marker);

  void _clearFormattingToLastMarker() {
    while (_formatting.isNotEmpty) {
      final entry = _formatting.removeLast();
      if (entry.isMarker) return;
    }
  }

  int _formattingIndexOf(HtmlElement element) {
    for (var i = _formatting.length - 1; i >= 0; i--) {
      if (identical(_formatting[i].element, element)) return i;
    }
    return -1;
  }

  /// The last element with tag [name] between the end of the list and the
  /// last marker.
  _Formatting? _formattingAfterLastMarker(String name) {
    for (var i = _formatting.length - 1; i >= 0; i--) {
      final entry = _formatting[i];
      if (entry.isMarker) return null;
      final el = entry.element!;
      if (el.localName == name && el.namespaceUri == HtmlNamespace.html) return entry;
    }
    return null;
  }

  // https://html.spec.whatwg.org/multipage/parsing.html#reconstruct-the-active-formatting-elements
  void _reconstructFormatting() {
    if (_formatting.isEmpty || _work <= 0) return;
    var i = _formatting.length - 1;
    var entry = _formatting[i];
    if (entry.isMarker || _indexOf(entry.element!) >= 0) return;
    while (i > 0) {
      final prev = _formatting[i - 1];
      if (prev.isMarker || _indexOf(prev.element!) >= 0) break;
      i--;
    }
    for (; i < _formatting.length && _work > 0; i++) {
      _work -= _copyWork;
      entry = _formatting[i];
      final token = entry.token!;
      final element = _createElement(token, HtmlNamespace.html, cloneAttributes: true);
      _insertNodeAtAppropriatePlace(element);
      _push(element, token.id);
      entry.element = element;
    }
  }

  // https://html.spec.whatwg.org/multipage/parsing.html#adoption-agency-algorithm
  /// Returns false when the token must be handled as "any other end tag".
  bool _adoptionAgency(HtmlTagToken token) {
    final subject = token.name;
    if (_stack.isNotEmpty) {
      final current = _current;
      if (current.namespaceUri == HtmlNamespace.html &&
          current.localName == subject &&
          _formattingIndexOf(current) < 0) {
        _pop();
        return true;
      }
    }
    for (var outer = 0; outer < 8; outer++) {
      final fe = _formattingAfterLastMarker(subject);
      if (fe == null) return false;
      final formattingElement = fe.element!;
      final feStackIndex = _indexOf(formattingElement);
      if (feStackIndex < 0) {
        _formatting.remove(fe);
        return true;
      }
      if (!_elementInScope(formattingElement)) return true;
      // The elements above it are put in the stack again, if there is a block.
      _work -= _formatting.length + (_specials.last > feStackIndex ? _stack.length - feStackIndex : 0);
      if (_work < 0) return true;

      // Up from the last special one, as most blocks are.
      var furthestBlockIndex = -1;
      for (var i = _specials.last; i > feStackIndex; i = _specials[i - 1]) {
        furthestBlockIndex = i;
      }
      if (furthestBlockIndex < 0) {
        _popUntilLength(feStackIndex);
        _formatting.remove(fe);
        return true;
      }
      // Each one up to the block is looked for in the list.
      _work -= (furthestBlockIndex - feStackIndex) * _formatting.length;
      if (_work < 0) return true;
      final furthestBlock = _stack[furthestBlockIndex];
      final commonAncestor = _stack[feStackIndex - 1];
      var bookmark = fe;
      HtmlElement lastNode = furthestBlock;
      var nodeIndex = furthestBlockIndex;
      var inner = 0;
      // What stays between the two elements, from the top.
      final kept = <HtmlElement>[], keptIds = <int>[];
      while (true) {
        inner++;
        nodeIndex--;
        final node = _stack[nodeIndex];
        if (identical(node, formattingElement)) break;
        var entryIndex = _formattingIndexOf(node);
        if (inner > 3 && entryIndex >= 0) {
          _formatting.removeAt(entryIndex);
          entryIndex = -1;
        }
        if (entryIndex < 0) continue;
        final entry = _formatting[entryIndex];
        final newElement = _createElement(entry.token!, HtmlNamespace.html, cloneAttributes: true);
        entry.element = newElement;
        kept.add(newElement);
        keptIds.add(_ids[nodeIndex]);
        if (identical(lastNode, furthestBlock)) bookmark = entry;
        newElement.appendChild(lastNode);
        lastNode = newElement;
      }
      _replaceInStack(feStackIndex + 1, furthestBlockIndex, kept.reversed.toList(), keptIds.reversed.toList());
      _insertNodeAtAppropriatePlace(lastNode, commonAncestor);
      final newElement = _createElement(fe.token!, HtmlNamespace.html, cloneAttributes: true);
      furthestBlock.moveChildrenTo(newElement);
      furthestBlock.appendChild(newElement);
      final newEntry = _Formatting(newElement, fe.token);
      _formatting.insert(_formatting.indexOf(bookmark) + 1, newEntry);
      _formatting.remove(fe);
      _removeFromStack(formattingElement);
      final above = _indexOf(furthestBlock) + 1;
      _replaceInStack(above, above, [newElement], [fe.token!.id]);
    }
    return true;
  }

  // --------------------------------------------------------------------------
  // Token dispatch (https://html.spec.whatwg.org/multipage/parsing.html#tree-construction-dispatcher)

  bool _isMathmlTextIntegrationPoint(HtmlElement el, int id) =>
      el.namespaceUri == HtmlNamespace.mathml &&
      (id == _T.mi || id == _T.mo || id == _T.mn || id == _T.ms || id == _T.mtext);

  bool _isHtmlIntegrationPoint(HtmlElement el, int id) {
    final ns = el.namespaceUri;
    if (ns == HtmlNamespace.mathml) {
      if (id != _T.annotationXml) return false;
      final encoding = el.getAttribute('encoding');
      if (encoding == null) return false;
      final e = asciiLowerCase(encoding);
      return e == 'text/html' || e == 'application/xhtml+xml';
    }
    return ns == HtmlNamespace.svg && (id == _T.foreignObject || id == _T.desc || id == _T.title);
  }

  /// Whether a start tag / character token is processed with the HTML
  /// insertion-mode rules (otherwise: foreign content).
  bool _useHtmlRules({HtmlTagToken? startTag}) {
    final node = _adjustedCurrent;
    if (node == null || node.namespaceUri == HtmlNamespace.html) return true;
    final id = _adjustedCurrentId;
    if (_isMathmlTextIntegrationPoint(node, id)) {
      if (startTag == null) return true;
      if (startTag.id != _T.mglyph && startTag.id != _T.malignmark) return true;
    }
    if (startTag != null && startTag.id == _T.svg && node.namespaceUri == HtmlNamespace.mathml && id == _T.annotationXml) {
      return true;
    }
    if (_isHtmlIntegrationPoint(node, id)) return true;
    return false;
  }

  bool get _adjustedCurrentIsForeign {
    final node = _adjustedCurrent;
    return node != null && node.namespaceUri != HtmlNamespace.html;
  }

  @override
  bool get cdataAllowed => _adjustedCurrentIsForeign;

  @override
  void onStartTag(HtmlTagToken token) {
    token.id = _tagId(token.name);
    _skipNextNewLine = false;
    if (_useHtmlRules(startTag: token)) {
      _startTag(token);
    } else {
      _foreignStartTag(token);
    }
  }

  @override
  void onEndTag(HtmlTagToken token) {
    token.id = _tagId(token.name);
    _skipNextNewLine = false;
    if (_adjustedCurrentIsForeign) {
      _foreignEndTag(token);
    } else {
      _endTag(token);
    }
  }

  @override
  void onCharacters(String chars, int kind) {
    if (_skipNextNewLine) {
      _skipNextNewLine = false;
      if (chars.codeUnitAt(0) == 0x0A) {
        if (chars.length == 1) return;
        chars = chars.substring(1);
      }
    }
    if (_useHtmlRules()) {
      _characters(chars, kind);
    } else {
      _foreignCharacters(chars, kind);
    }
  }

  @override
  void onComment(String data) => _onComment(HtmlComment(data));

  @override
  void onProcessingInstruction(String target, String data) => _onComment(HtmlProcessingInstruction(target, data));

  /// Both go to the same place in every insertion mode.
  void _onComment(HtmlNode node) {
    _skipNextNewLine = false;
    if (_adjustedCurrentIsForeign) {
      _insertComment(node);
    } else {
      _comment(node);
    }
  }

  @override
  void onDoctype(String? name, String? publicId, String? systemId, bool forceQuirks) {
    _skipNextNewLine = false;
    if (_adjustedCurrentIsForeign) return;
    if (_mode == _M.initial) {
      document.appendChild(HtmlDocumentType(name ?? '', publicId ?? '', systemId ?? ''));
      document.mode = _documentMode(name, publicId, systemId, forceQuirks);
      _mode = _M.beforeHtml;
    } else if (_mode == _M.inTableText) {
      _flushTableText();
      onDoctype(name, publicId, systemId, forceQuirks);
    }
    // Ignored in every other insertion mode.
  }

  @override
  void onEof() {
    _eof();
  }

  // --------------------------------------------------------------------------
  // Foreign content (https://html.spec.whatwg.org/multipage/parsing.html#parsing-main-inforeign)

  void _foreignCharacters(String chars, int kind) {
    if (kind == HtmlTextKind.nul) {
      _insertCharacters('\u{FFFD}' * chars.length);
    } else {
      _insertCharacters(chars);
      if (kind == HtmlTextKind.other) _framesetOk = false;
    }
  }

  bool _isBreakout(HtmlTagToken token) {
    if (_breakoutTags.contains(token.id)) return true;
    if (token.id == _T.font) {
      return token.getAttribute('color') != null ||
          token.getAttribute('face') != null ||
          token.getAttribute('size') != null;
    }
    return false;
  }

  void _popUntilHtmlOrIntegrationPoint() {
    while (_stack.isNotEmpty) {
      final el = _current;
      final id = _currentId;
      if (el.namespaceUri == HtmlNamespace.html ||
          _isMathmlTextIntegrationPoint(el, id) ||
          _isHtmlIntegrationPoint(el, id)) {
        return;
      }
      _pop();
    }
  }

  void _foreignStartTag(HtmlTagToken token) {
    if (_isBreakout(token)) {
      _popUntilHtmlOrIntegrationPoint();
      _startTag(token);
      return;
    }
    final adjusted = _adjustedCurrent!;
    final ns = adjusted.namespaceUri;
    if (ns == HtmlNamespace.mathml) {
      _adjustMathmlAttributes(token);
    } else if (ns == HtmlNamespace.svg) {
      final adjustedName = _svgTagAdjustments[token.name];
      if (adjustedName != null) {
        token.name = adjustedName;
        token.id = _tagId(adjustedName);
      }
      _adjustSvgAttributes(token);
    }
    _adjustForeignAttributes(token);
    _insertElement(token, ns);
    if (token.selfClosing) _pop();
  }

  void _foreignEndTag(HtmlTagToken token) {
    if (token.id == _T.br || token.id == _T.p) {
      _popUntilHtmlOrIntegrationPoint();
      _endTag(token);
      return;
    }
    // The foreign elements above the last HTML one.
    final html = _htmls.last;
    final i = _last[_keyOf(token.name, _T.unknown, foreign: true)];
    if (i > html) {
      _popUntilLength(i);
    } else if (html >= 0 && html < _stack.length - 1) {
      _endTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // Insertion mode dispatch

  void _characters(String chars, int kind) {
    switch (_mode) {
      case _M.initial:
        if (kind == HtmlTextKind.whitespace) return;
        _initialAnythingElse();
        _characters(chars, kind);
      case _M.beforeHtml:
        if (kind == HtmlTextKind.whitespace) return;
        _beforeHtmlAnythingElse();
        _characters(chars, kind);
      case _M.beforeHead:
        if (kind == HtmlTextKind.whitespace) return;
        _beforeHeadAnythingElse();
        _characters(chars, kind);
      case _M.inHead:
        if (kind == HtmlTextKind.whitespace) {
          _insertCharacters(chars);
          return;
        }
        _inHeadAnythingElse();
        _characters(chars, kind);
      case _M.inHeadNoscript:
        if (kind == HtmlTextKind.whitespace) {
          _insertCharacters(chars);
          return;
        }
        _inHeadNoscriptAnythingElse();
        _characters(chars, kind);
      case _M.afterHead:
        if (kind == HtmlTextKind.whitespace) {
          _insertCharacters(chars);
          return;
        }
        _afterHeadAnythingElse();
        _characters(chars, kind);
      case _M.inBody:
      case _M.inCaption:
      case _M.inCell:
      case _M.inTemplate:
        _inBodyCharacters(chars, kind);
      case _M.text:
        _insertCharacters(chars);
      case _M.inTable:
      case _M.inTableBody:
      case _M.inRow:
        _inTableCharacters(chars, kind);
      case _M.inTableText:
        if (kind == HtmlTextKind.nul) return;
        _pendingTableText.write(chars);
        if (kind == HtmlTextKind.other) _pendingTableTextHasNonWhitespace = true;
      case _M.inColumnGroup:
        if (kind == HtmlTextKind.whitespace) {
          _insertCharacters(chars);
          return;
        }
        if (!_currentIs(_T.colgroup)) return;
        _pop();
        _mode = _M.inTable;
        _characters(chars, kind);
      case _M.afterBody:
      case _M.afterAfterBody:
        if (kind == HtmlTextKind.whitespace) {
          _inBodyCharacters(chars, kind);
          return;
        }
        _mode = _M.inBody;
        _characters(chars, kind);
      case _M.inFrameset:
      case _M.afterFrameset:
        if (kind == HtmlTextKind.whitespace) _insertCharacters(chars);
      case _M.afterAfterFrameset:
        if (kind == HtmlTextKind.whitespace) _inBodyCharacters(chars, kind);
    }
  }

  void _comment(HtmlNode node) {
    switch (_mode) {
      case _M.initial:
      case _M.beforeHtml:
      case _M.afterAfterBody:
      case _M.afterAfterFrameset:
        _insertComment(node, document);
      case _M.afterBody:
        _insertComment(node, _stack[0]);
      case _M.inTableText:
        _flushTableText();
        _comment(node);
      default:
        _insertComment(node);
    }
  }

  void _startTag(HtmlTagToken token) {
    switch (_mode) {
      case _M.initial:
        _initialAnythingElse();
        _startTag(token);
      case _M.beforeHtml:
        _beforeHtmlStartTag(token);
      case _M.beforeHead:
        _beforeHeadStartTag(token);
      case _M.inHead:
        _inHeadStartTag(token);
      case _M.inHeadNoscript:
        _inHeadNoscriptStartTag(token);
      case _M.afterHead:
        _afterHeadStartTag(token);
      case _M.inBody:
        _inBodyStartTag(token);
      case _M.text:
        // Unreachable: the tokenizer emits no start tags in text states.
        break;
      case _M.inTable:
        _inTableStartTag(token);
      case _M.inTableText:
        _flushTableText();
        _startTag(token);
      case _M.inCaption:
        _inCaptionStartTag(token);
      case _M.inColumnGroup:
        _inColumnGroupStartTag(token);
      case _M.inTableBody:
        _inTableBodyStartTag(token);
      case _M.inRow:
        _inRowStartTag(token);
      case _M.inCell:
        _inCellStartTag(token);
      case _M.inTemplate:
        _inTemplateStartTag(token);
      case _M.afterBody:
        if (token.id == _T.html) {
          _inBodyStartTag(token);
        } else {
          _mode = _M.inBody;
          _startTag(token);
        }
      case _M.inFrameset:
        _inFramesetStartTag(token);
      case _M.afterFrameset:
        if (token.id == _T.html) {
          _inBodyStartTag(token);
        } else if (token.id == _T.noframes) {
          _inHeadStartTag(token);
        }
      case _M.afterAfterBody:
        if (token.id == _T.html) {
          _inBodyStartTag(token);
        } else {
          _mode = _M.inBody;
          _startTag(token);
        }
      case _M.afterAfterFrameset:
        if (token.id == _T.html) {
          _inBodyStartTag(token);
        } else if (token.id == _T.noframes) {
          _inHeadStartTag(token);
        }
    }
  }

  void _endTag(HtmlTagToken token) {
    switch (_mode) {
      case _M.initial:
        _initialAnythingElse();
        _endTag(token);
      case _M.beforeHtml:
        final id = token.id;
        if (id == _T.head || id == _T.body || id == _T.html || id == _T.br) {
          _beforeHtmlAnythingElse();
          _endTag(token);
        }
      case _M.beforeHead:
        final id = token.id;
        if (id == _T.head || id == _T.body || id == _T.html || id == _T.br) {
          _beforeHeadAnythingElse();
          _endTag(token);
        }
      case _M.inHead:
        _inHeadEndTag(token);
      case _M.inHeadNoscript:
        if (token.id == _T.noscript) {
          _pop();
          _mode = _M.inHead;
        } else if (token.id == _T.br) {
          _inHeadNoscriptAnythingElse();
          _endTag(token);
        }
      case _M.afterHead:
        final id = token.id;
        if (id == _T.template) {
          _inHeadEndTag(token);
        } else if (id == _T.body || id == _T.html || id == _T.br) {
          _afterHeadAnythingElse();
          _endTag(token);
        }
      case _M.inBody:
        _inBodyEndTag(token);
      case _M.text:
        _pop();
        _mode = _originalMode;
      case _M.inTable:
        _inTableEndTag(token);
      case _M.inTableText:
        _flushTableText();
        _endTag(token);
      case _M.inCaption:
        _inCaptionEndTag(token);
      case _M.inColumnGroup:
        _inColumnGroupEndTag(token);
      case _M.inTableBody:
        _inTableBodyEndTag(token);
      case _M.inRow:
        _inRowEndTag(token);
      case _M.inCell:
        _inCellEndTag(token);
      case _M.inTemplate:
        if (token.id == _T.template) _inHeadEndTag(token);
      case _M.afterBody:
        if (token.id == _T.html) {
          if (context == null) _mode = _M.afterAfterBody;
        } else {
          _mode = _M.inBody;
          _endTag(token);
        }
      case _M.inFrameset:
        if (token.id == _T.frameset) {
          if (_stack.length == 1 && _isHtmlId(0, _T.html)) return; // fragment case
          _pop();
          if (context == null && !_currentIs(_T.frameset)) _mode = _M.afterFrameset;
        }
      case _M.afterFrameset:
        if (token.id == _T.html) _mode = _M.afterAfterFrameset;
      case _M.afterAfterBody:
        _mode = _M.inBody;
        _endTag(token);
      case _M.afterAfterFrameset:
        break;
    }
  }

  void _eof() {
    switch (_mode) {
      case _M.initial:
        _initialAnythingElse();
        _eof();
      case _M.beforeHtml:
        _beforeHtmlAnythingElse();
        _eof();
      case _M.beforeHead:
        _beforeHeadAnythingElse();
        _eof();
      case _M.inHead:
        _inHeadAnythingElse();
        _eof();
      case _M.inHeadNoscript:
        _inHeadNoscriptAnythingElse();
        _eof();
      case _M.afterHead:
        _afterHeadAnythingElse();
        _eof();
      case _M.inBody:
      case _M.inTable:
      case _M.inCaption:
      case _M.inColumnGroup:
      case _M.inTableBody:
      case _M.inRow:
      case _M.inCell:
        if (_templateModes.isNotEmpty) _inTemplateEof();
      case _M.text:
        _pop();
        _mode = _originalMode;
        _eof();
      case _M.inTableText:
        _flushTableText();
        _eof();
      case _M.inTemplate:
        _inTemplateEof();
      default:
        // after body, in frameset, after frameset, after after *: stop.
        break;
    }
  }

  // --------------------------------------------------------------------------
  // initial / before html / before head / in head / in head noscript / after head

  void _initialAnythingElse() {
    document.mode = HtmlQuirksMode.quirks;
    _mode = _M.beforeHtml;
  }

  void _beforeHtmlStartTag(HtmlTagToken token) {
    if (token.id == _T.html) {
      final element = _createElement(token, HtmlNamespace.html);
      document.appendChild(element);
      _push(element, _T.html);
      _mode = _M.beforeHead;
    } else {
      _beforeHtmlAnythingElse();
      _startTag(token);
    }
  }

  void _beforeHtmlAnythingElse() {
    final element = HtmlElement('html');
    document.appendChild(element);
    _push(element, _T.html);
    _mode = _M.beforeHead;
  }

  void _beforeHeadStartTag(HtmlTagToken token) {
    if (token.id == _T.html) {
      _inBodyStartTag(token);
    } else if (token.id == _T.head) {
      _headElement = _insertElement(token);
      _mode = _M.inHead;
    } else {
      _beforeHeadAnythingElse();
      _startTag(token);
    }
  }

  void _beforeHeadAnythingElse() {
    _headElement = _insertFakeElement('head', _T.head);
    _mode = _M.inHead;
  }

  void _genericRawText(HtmlTagToken token, int tokenizerState) {
    _insertElement(token);
    _tokenizer.state = tokenizerState;
    _originalMode = _mode;
    _mode = _M.text;
  }

  void _inHeadStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        _inBodyStartTag(token);
      case _T.base:
      case _T.basefont:
      case _T.bgsound:
      case _T.link:
      case _T.meta:
        _insertElement(token);
        _pop();
      case _T.title:
        _genericRawText(token, HtmlTokenizerState.rcdata);
      case _T.noscript:
        if (scriptingEnabled) {
          _genericRawText(token, HtmlTokenizerState.rawtext);
        } else {
          _insertElement(token);
          _mode = _M.inHeadNoscript;
        }
      case _T.noframes:
      case _T.style:
        _genericRawText(token, HtmlTokenizerState.rawtext);
      case _T.script:
        _genericRawText(token, HtmlTokenizerState.scriptData);
      case _T.template:
        _insertElement(token);
        _insertMarker();
        _framesetOk = false;
        _mode = _M.inTemplate;
        _templateModes.add(_M.inTemplate);
      case _T.head:
        break;
      default:
        _inHeadAnythingElse();
        _startTag(token);
    }
  }

  void _inHeadEndTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.head:
        _pop();
        _mode = _M.afterHead;
      case _T.body:
      case _T.html:
      case _T.br:
        _inHeadAnythingElse();
        _endTag(token);
      case _T.template:
        if (!_hasTemplateOnStack) return;
        _generateImpliedEndTagsThoroughly();
        _popUntilPopped(_T.template);
        _clearFormattingToLastMarker();
        _templateModes.removeLast();
        _resetInsertionMode();
      default:
        break;
    }
  }

  void _inHeadAnythingElse() {
    _pop();
    _mode = _M.afterHead;
  }

  void _inHeadNoscriptStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        _inBodyStartTag(token);
      case _T.basefont:
      case _T.bgsound:
      case _T.link:
      case _T.meta:
      case _T.noframes:
      case _T.style:
        _inHeadStartTag(token);
      case _T.head:
      case _T.noscript:
        break;
      default:
        _inHeadNoscriptAnythingElse();
        _startTag(token);
    }
  }

  void _inHeadNoscriptAnythingElse() {
    _pop();
    _mode = _M.inHead;
  }

  void _afterHeadStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        _inBodyStartTag(token);
      case _T.body:
        _insertElement(token);
        _framesetOk = false;
        _mode = _M.inBody;
      case _T.frameset:
        _insertElement(token);
        _mode = _M.inFrameset;
      case _T.base:
      case _T.basefont:
      case _T.bgsound:
      case _T.link:
      case _T.meta:
      case _T.noframes:
      case _T.script:
      case _T.style:
      case _T.template:
      case _T.title:
        final head = _headElement!;
        _push(head, _T.head);
        _inHeadStartTag(token);
        _removeFromStack(head);
      case _T.head:
        break;
      default:
        _afterHeadAnythingElse();
        _startTag(token);
    }
  }

  void _afterHeadAnythingElse() {
    _insertFakeElement('body', _T.body);
    _framesetOk = true;
    _mode = _M.inBody;
  }

  // --------------------------------------------------------------------------
  // in body

  void _inBodyCharacters(String chars, int kind) {
    if (kind == HtmlTextKind.nul) return;
    _reconstructFormatting();
    _insertCharacters(chars);
    if (kind == HtmlTextKind.other) _framesetOk = false;
  }

  /// The names of the attributes of `html` and `body`, once there is another
  /// token for them.
  final Map<HtmlElement, Set<String>> _attributeNames = <HtmlElement, Set<String>>{};

  void _addMissingAttributes(HtmlElement element, HtmlTagToken token) {
    if (token.attributes.isEmpty) return;
    final names = _attributeNames[element] ??= {for (final a in element.attributes) a.localName};
    for (final a in token.attributes) {
      if (names.add(a.localName)) element.attributes.add(a);
    }
  }

  void _inBodyStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        if (_hasTemplateOnStack) return;
        _addMissingAttributes(_stack[0], token);
      case _T.base:
      case _T.basefont:
      case _T.bgsound:
      case _T.link:
      case _T.meta:
      case _T.noframes:
      case _T.script:
      case _T.style:
      case _T.template:
      case _T.title:
        _inHeadStartTag(token);
      case _T.body:
        if (_stack.length < 2 || !_isHtmlId(1, _T.body) || _hasTemplateOnStack) return;
        _framesetOk = false;
        _addMissingAttributes(_stack[1], token);
      case _T.frameset:
        if (_stack.length < 2 || !_isHtmlId(1, _T.body)) return;
        if (!_framesetOk) return;
        _stack[1].remove();
        _popUntilLength(1);
        _insertElement(token);
        _mode = _M.inFrameset;
      case _T.address:
      case _T.article:
      case _T.aside:
      case _T.blockquote:
      case _T.center:
      case _T.details:
      case _T.dialog:
      case _T.dir:
      case _T.div:
      case _T.dl:
      case _T.fieldset:
      case _T.figcaption:
      case _T.figure:
      case _T.footer:
      case _T.header:
      case _T.hgroup:
      case _T.main:
      case _T.menu:
      case _T.nav:
      case _T.ol:
      case _T.p:
      case _T.search:
      case _T.section:
      case _T.summary:
      case _T.ul:
        _closePIfInButtonScope();
        _insertElement(token);
      case _T.h1:
      case _T.h2:
      case _T.h3:
      case _T.h4:
      case _T.h5:
      case _T.h6:
        _closePIfInButtonScope();
        if (_numberedHeaders.contains(_currentId) && _current.namespaceUri == HtmlNamespace.html) _pop();
        _insertElement(token);
      case _T.pre:
      case _T.listing:
        _closePIfInButtonScope();
        _insertElement(token);
        _skipNextNewLine = true;
        _framesetOk = false;
      case _T.form:
        final inTemplate = _parsingTemplateContents;
        if (_formElement != null && !inTemplate) return;
        _closePIfInButtonScope();
        final form = _insertElement(token);
        if (!inTemplate) _formElement = form;
      case _T.li:
      case _T.dd:
      case _T.dt:
        _framesetOk = false;
        final isLi = token.id == _T.li;
        final open = isLi ? _last[_T.li] : _lastOf(const [_T.dd, _T.dt]);
        if (open >= 0 && open >= _blocks.last) {
          final id = _ids[open];
          _generateImpliedEndTags(id);
          _popUntilPopped(id);
        }
        _closePIfInButtonScope();
        _insertElement(token);
      case _T.plaintext:
        _closePIfInButtonScope();
        _insertElement(token);
        _tokenizer.state = HtmlTokenizerState.plaintext;
      case _T.button:
        if (_inScope(_T.button)) {
          _generateImpliedEndTags();
          _popUntilPopped(_T.button);
        }
        _reconstructFormatting();
        _insertElement(token);
        _framesetOk = false;
      case _T.a:
        final active = _formattingAfterLastMarker('a');
        if (active != null) {
          final element = active.element!;
          if (!_adoptionAgency(token)) _anyOtherEndTag(token);
          final idx = _formatting.indexOf(active);
          if (idx >= 0) _formatting.removeAt(idx);
          _removeFromStack(element);
        }
        _reconstructFormatting();
        _pushFormatting(_insertElement(token), token);
      case _T.b:
      case _T.big:
      case _T.code:
      case _T.em:
      case _T.font:
      case _T.i:
      case _T.s:
      case _T.small:
      case _T.strike:
      case _T.strong:
      case _T.tt:
      case _T.u:
        _reconstructFormatting();
        _pushFormatting(_insertElement(token), token);
      case _T.nobr:
        _reconstructFormatting();
        if (_inScope(_T.nobr)) {
          if (!_adoptionAgency(token)) _anyOtherEndTag(token);
          _reconstructFormatting();
        }
        _pushFormatting(_insertElement(token), token);
      case _T.applet:
      case _T.marquee:
      case _T.object:
        _reconstructFormatting();
        _insertElement(token);
        _insertMarker();
        _framesetOk = false;
      case _T.table:
        if (document.mode != HtmlQuirksMode.quirks) _closePIfInButtonScope();
        _insertElement(token);
        _framesetOk = false;
        _mode = _M.inTable;
      case _T.area:
      case _T.br:
      case _T.embed:
      case _T.img:
      case _T.keygen:
      case _T.wbr:
        _reconstructFormatting();
        _insertElement(token);
        _pop();
        _framesetOk = false;
      case _T.input:
        if (_contextIsSelect) return;
        if (_inScope(_T.select)) _popUntilPopped(_T.select);
        _reconstructFormatting();
        _insertElement(token);
        _pop();
        final type = token.getAttribute('type');
        if (type == null || asciiLowerCase(type) != 'hidden') _framesetOk = false;
      case _T.param:
      case _T.source:
      case _T.track:
        _insertElement(token);
        _pop();
      case _T.hr:
        _closePIfInButtonScope();
        if (_inScope(_T.select)) _generateImpliedEndTags();
        _insertElement(token);
        _pop();
        _framesetOk = false;
      case _T.image:
        token
          ..name = 'img'
          ..id = _T.img;
        _startTag(token);
      case _T.textarea:
        _insertElement(token);
        _skipNextNewLine = true;
        _tokenizer.state = HtmlTokenizerState.rcdata;
        _originalMode = _mode;
        _framesetOk = false;
        _mode = _M.text;
      case _T.xmp:
        _closePIfInButtonScope();
        _reconstructFormatting();
        _framesetOk = false;
        _genericRawText(token, HtmlTokenizerState.rawtext);
      case _T.iframe:
        _framesetOk = false;
        _genericRawText(token, HtmlTokenizerState.rawtext);
      case _T.noembed:
        _genericRawText(token, HtmlTokenizerState.rawtext);
      case _T.noscript:
        if (scriptingEnabled) {
          _genericRawText(token, HtmlTokenizerState.rawtext);
        } else {
          _reconstructFormatting();
          _insertElement(token);
        }
      case _T.select:
        if (_contextIsSelect) return;
        if (_inScope(_T.select)) {
          _popUntilPopped(_T.select);
          return;
        }
        _reconstructFormatting();
        _insertElement(token);
        _framesetOk = false;
      case _T.optgroup:
      case _T.option:
        if (_inScope(_T.select)) {
          token.id == _T.option ? _generateImpliedEndTags(_T.optgroup) : _generateImpliedEndTags();
        } else if (_currentIs(_T.option)) {
          _pop();
        }
        _reconstructFormatting();
        _insertElement(token);
      case _T.rb:
      case _T.rtc:
        if (_inScope(_T.ruby)) _generateImpliedEndTags();
        _insertElement(token);
      case _T.rp:
      case _T.rt:
        if (_inScope(_T.ruby)) _generateImpliedEndTags(_T.rtc);
        _insertElement(token);
      case _T.math:
        _reconstructFormatting();
        _adjustMathmlAttributes(token);
        _adjustForeignAttributes(token);
        _insertElement(token, HtmlNamespace.mathml);
        if (token.selfClosing) _pop();
      case _T.svg:
        _reconstructFormatting();
        _adjustSvgAttributes(token);
        _adjustForeignAttributes(token);
        _insertElement(token, HtmlNamespace.svg);
        if (token.selfClosing) _pop();
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.frame:
      case _T.head:
      case _T.tbody:
      case _T.td:
      case _T.tfoot:
      case _T.th:
      case _T.thead:
      case _T.tr:
        break;
      default:
        _reconstructFormatting();
        _insertElement(token);
    }
  }

  void _inBodyEndTag(HtmlTagToken token) {
    final id = token.id;
    switch (id) {
      case _T.template:
        _inHeadEndTag(token);
      case _T.body:
        if (!_inScope(_T.body)) return;
        _mode = _M.afterBody;
      case _T.html:
        if (!_inScope(_T.body)) return;
        _mode = _M.afterBody;
        _endTag(token);
      case _T.address:
      case _T.article:
      case _T.aside:
      case _T.blockquote:
      case _T.button:
      case _T.center:
      case _T.details:
      case _T.dialog:
      case _T.dir:
      case _T.div:
      case _T.dl:
      case _T.fieldset:
      case _T.figcaption:
      case _T.figure:
      case _T.footer:
      case _T.header:
      case _T.hgroup:
      case _T.listing:
      case _T.main:
      case _T.menu:
      case _T.nav:
      case _T.ol:
      case _T.pre:
      case _T.search:
      case _T.section:
      case _T.select:
      case _T.summary:
      case _T.ul:
        if (!_inScope(id)) return;
        _generateImpliedEndTags();
        _popUntilPopped(id);
      case _T.form:
        if (!_parsingTemplateContents) {
          final node = _formElement;
          _formElement = null;
          if (node == null || !_elementInScope(node)) return;
          _generateImpliedEndTags();
          _removeFromStack(node);
        } else {
          if (!_inScope(_T.form)) return;
          _generateImpliedEndTags();
          _popUntilPopped(_T.form);
        }
      case _T.p:
        if (!_inButtonScope(_T.p)) _insertFakeElement('p', _T.p);
        _closePElement();
      case _T.li:
        if (!_inListItemScope(_T.li)) return;
        _generateImpliedEndTags(_T.li);
        _popUntilPopped(_T.li);
      case _T.dd:
      case _T.dt:
        if (!_inScope(id)) return;
        _generateImpliedEndTags(id);
        _popUntilPopped(id);
      case _T.h1:
      case _T.h2:
      case _T.h3:
      case _T.h4:
      case _T.h5:
      case _T.h6:
        if (!_numberedHeaderInScope()) return;
        _generateImpliedEndTags();
        _popUntilOneOfPopped(_numberedHeaders);
      case _T.a:
      case _T.b:
      case _T.big:
      case _T.code:
      case _T.em:
      case _T.font:
      case _T.i:
      case _T.nobr:
      case _T.s:
      case _T.small:
      case _T.strike:
      case _T.strong:
      case _T.tt:
      case _T.u:
        if (!_adoptionAgency(token)) _anyOtherEndTag(token);
      case _T.applet:
      case _T.marquee:
      case _T.object:
        if (!_inScope(id)) return;
        _generateImpliedEndTags();
        _popUntilPopped(id);
        _clearFormattingToLastMarker();
      case _T.br:
        final br = HtmlTagToken(true)
          ..name = 'br'
          ..id = _T.br;
        _reconstructFormatting();
        _insertElement(br);
        _pop();
        _framesetOk = false;
      default:
        _anyOtherEndTag(token);
    }
  }

  void _anyOtherEndTag(HtmlTagToken token) {
    if (_stack.isEmpty) return;
    final i = _last[_keyOf(token.name, _tagId(token.name))];
    if (i < 0 || i < _specials.last) return;
    _generateImpliedEndTags(_ids[i]);
    _popUntilLength(i);
  }

  // --------------------------------------------------------------------------
  // in table / in table text

  void _inTableCharacters(String chars, int kind) {
    if (_stack.isNotEmpty && _current.namespaceUri == HtmlNamespace.html) {
      final id = _currentId;
      if (id == _T.table || id == _T.tbody || id == _T.template || id == _T.tfoot || id == _T.thead || id == _T.tr) {
        _pendingTableText.clear();
        _pendingTableTextHasNonWhitespace = false;
        _originalMode = _mode;
        _mode = _M.inTableText;
        _characters(chars, kind);
        return;
      }
    }
    _fosterParenting = true;
    _inBodyCharacters(chars, kind);
    _fosterParenting = false;
  }

  void _flushTableText() {
    final text = _pendingTableText.toString();
    _pendingTableText.clear();
    if (text.isNotEmpty) {
      if (_pendingTableTextHasNonWhitespace) {
        // "anything else" in table: foster-parented in-body characters.
        _fosterParenting = true;
        _reconstructFormatting();
        _insertCharacters(text);
        _framesetOk = false;
        _fosterParenting = false;
      } else {
        _insertCharacters(text);
      }
    }
    _pendingTableTextHasNonWhitespace = false;
    _mode = _originalMode;
  }

  void _inTableAnythingElseStartTag(HtmlTagToken token) {
    _fosterParenting = true;
    _inBodyStartTag(token);
    _fosterParenting = false;
  }

  void _inTableStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.caption:
        _clearBackToTableContext();
        _insertMarker();
        _insertElement(token);
        _mode = _M.inCaption;
      case _T.colgroup:
        _clearBackToTableContext();
        _insertElement(token);
        _mode = _M.inColumnGroup;
      case _T.col:
        _clearBackToTableContext();
        _insertFakeElement('colgroup', _T.colgroup);
        _mode = _M.inColumnGroup;
        _startTag(token);
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
        _clearBackToTableContext();
        _insertElement(token);
        _mode = _M.inTableBody;
      case _T.td:
      case _T.th:
      case _T.tr:
        _clearBackToTableContext();
        _insertFakeElement('tbody', _T.tbody);
        _mode = _M.inTableBody;
        _startTag(token);
      case _T.table:
        if (!_inTableScope(_T.table)) return;
        _popUntilPopped(_T.table);
        _resetInsertionMode();
        _startTag(token);
      case _T.style:
      case _T.script:
      case _T.template:
        _inHeadStartTag(token);
      case _T.input:
        final type = token.getAttribute('type');
        if (type == null || asciiLowerCase(type) != 'hidden') {
          _inTableAnythingElseStartTag(token);
          return;
        }
        _insertElement(token);
        _pop();
      case _T.form:
        final inTemplate = _parsingTemplateContents;
        if (_formElement != null && !inTemplate) return;
        final form = _insertElement(token);
        if (!inTemplate) _formElement = form;
        _pop();
      default:
        _inTableAnythingElseStartTag(token);
    }
  }

  void _inTableEndTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.table:
        if (!_inTableScope(_T.table)) return;
        _popUntilPopped(_T.table);
        _resetInsertionMode();
      case _T.body:
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.html:
      case _T.tbody:
      case _T.td:
      case _T.tfoot:
      case _T.th:
      case _T.thead:
      case _T.tr:
        break;
      case _T.template:
        _inHeadEndTag(token);
      default:
        _fosterParenting = true;
        _inBodyEndTag(token);
        _fosterParenting = false;
    }
  }

  // --------------------------------------------------------------------------
  // in caption

  bool _closeCaption() {
    if (!_inTableScope(_T.caption)) return false;
    _generateImpliedEndTags();
    _popUntilPopped(_T.caption);
    _clearFormattingToLastMarker();
    _mode = _M.inTable;
    return true;
  }

  void _inCaptionStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.tbody:
      case _T.td:
      case _T.tfoot:
      case _T.th:
      case _T.thead:
      case _T.tr:
        if (_closeCaption()) _startTag(token);
      default:
        _inBodyStartTag(token);
    }
  }

  void _inCaptionEndTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.caption:
        _closeCaption();
      case _T.table:
        if (_closeCaption()) _endTag(token);
      case _T.body:
      case _T.col:
      case _T.colgroup:
      case _T.html:
      case _T.tbody:
      case _T.td:
      case _T.tfoot:
      case _T.th:
      case _T.thead:
      case _T.tr:
        break;
      default:
        _inBodyEndTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // in column group

  void _inColumnGroupStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        _inBodyStartTag(token);
      case _T.col:
        _insertElement(token);
        _pop();
      case _T.template:
        _inHeadStartTag(token);
      default:
        if (!_currentIs(_T.colgroup)) return;
        _pop();
        _mode = _M.inTable;
        _startTag(token);
    }
  }

  void _inColumnGroupEndTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.colgroup:
        if (!_currentIs(_T.colgroup)) return;
        _pop();
        _mode = _M.inTable;
      case _T.col:
        break;
      case _T.template:
        _inHeadEndTag(token);
      default:
        if (!_currentIs(_T.colgroup)) return;
        _pop();
        _mode = _M.inTable;
        _endTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // in table body

  void _inTableBodyStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.tr:
        _clearBackToTableBodyContext();
        _insertElement(token);
        _mode = _M.inRow;
      case _T.th:
      case _T.td:
        _clearBackToTableBodyContext();
        _insertFakeElement('tr', _T.tr);
        _mode = _M.inRow;
        _startTag(token);
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
        if (!_inTableScope(_T.tbody) && !_inTableScope(_T.thead) && !_inTableScope(_T.tfoot)) return;
        _clearBackToTableBodyContext();
        _pop();
        _mode = _M.inTable;
        _startTag(token);
      default:
        _inTableStartTag(token);
    }
  }

  void _inTableBodyEndTag(HtmlTagToken token) {
    final id = token.id;
    switch (id) {
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
        if (!_inTableScope(id)) return;
        _clearBackToTableBodyContext();
        _pop();
        _mode = _M.inTable;
      case _T.table:
        if (!_inTableScope(_T.tbody) && !_inTableScope(_T.thead) && !_inTableScope(_T.tfoot)) return;
        _clearBackToTableBodyContext();
        _pop();
        _mode = _M.inTable;
        _endTag(token);
      case _T.body:
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.html:
      case _T.td:
      case _T.th:
      case _T.tr:
        break;
      default:
        _inTableEndTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // in row

  bool _closeRow() {
    if (!_inTableScope(_T.tr)) return false;
    _clearBackToTableRowContext();
    _pop();
    _mode = _M.inTableBody;
    return true;
  }

  void _inRowStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.th:
      case _T.td:
        _clearBackToTableRowContext();
        _insertElement(token);
        _mode = _M.inCell;
        _insertMarker();
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
      case _T.tr:
        if (_closeRow()) _startTag(token);
      default:
        _inTableStartTag(token);
    }
  }

  void _inRowEndTag(HtmlTagToken token) {
    final id = token.id;
    switch (id) {
      case _T.tr:
        _closeRow();
      case _T.table:
        if (_closeRow()) _endTag(token);
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
        if (!_inTableScope(id)) return;
        if (_closeRow()) _endTag(token);
      case _T.body:
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.html:
      case _T.td:
      case _T.th:
        break;
      default:
        _inTableEndTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // in cell

  void _closeCell() {
    _generateImpliedEndTags();
    _popUntilOneOfPopped(const {_T.td, _T.th});
    _clearFormattingToLastMarker();
    _mode = _M.inRow;
  }

  void _inCellStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.tbody:
      case _T.td:
      case _T.tfoot:
      case _T.th:
      case _T.thead:
      case _T.tr:
        if (!_inTableScope(_T.td) && !_inTableScope(_T.th)) return;
        _closeCell();
        _startTag(token);
      default:
        _inBodyStartTag(token);
    }
  }

  void _inCellEndTag(HtmlTagToken token) {
    final id = token.id;
    switch (id) {
      case _T.td:
      case _T.th:
        if (!_inTableScope(id)) return;
        _generateImpliedEndTags();
        _popUntilPopped(id);
        _clearFormattingToLastMarker();
        _mode = _M.inRow;
      case _T.body:
      case _T.caption:
      case _T.col:
      case _T.colgroup:
      case _T.html:
        break;
      case _T.table:
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
      case _T.tr:
        if (!_inTableScope(id)) return;
        _closeCell();
        _endTag(token);
      default:
        _inBodyEndTag(token);
    }
  }

  // --------------------------------------------------------------------------
  // in template

  void _switchTemplateMode(int mode) {
    _templateModes.removeLast();
    _templateModes.add(mode);
    _mode = mode;
  }

  void _inTemplateStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.base:
      case _T.basefont:
      case _T.bgsound:
      case _T.link:
      case _T.meta:
      case _T.noframes:
      case _T.script:
      case _T.style:
      case _T.template:
      case _T.title:
        _inHeadStartTag(token);
      case _T.caption:
      case _T.colgroup:
      case _T.tbody:
      case _T.tfoot:
      case _T.thead:
        _switchTemplateMode(_M.inTable);
        _startTag(token);
      case _T.col:
        _switchTemplateMode(_M.inColumnGroup);
        _startTag(token);
      case _T.tr:
        _switchTemplateMode(_M.inTableBody);
        _startTag(token);
      case _T.td:
      case _T.th:
        _switchTemplateMode(_M.inRow);
        _startTag(token);
      default:
        _switchTemplateMode(_M.inBody);
        _startTag(token);
    }
  }

  void _inTemplateEof() {
    if (!_hasTemplateOnStack) return; // stop parsing
    // With another `template` open, its mode gets here again.
    while (_hasTemplateOnStack) {
      _popUntilPopped(_T.template);
      _clearFormattingToLastMarker();
      _templateModes.removeLast();
      _resetInsertionMode();
    }
    _eof();
  }

  // --------------------------------------------------------------------------
  // in frameset

  void _inFramesetStartTag(HtmlTagToken token) {
    switch (token.id) {
      case _T.html:
        _inBodyStartTag(token);
      case _T.frameset:
        _insertElement(token);
      case _T.frame:
        _insertElement(token);
        _pop();
      case _T.noframes:
        _inHeadStartTag(token);
      default:
        break;
    }
  }
}
