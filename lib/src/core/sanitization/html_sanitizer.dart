// Port of angular/packages/core/src/sanitization/html_sanitizer.ts.
//
// The element/attribute allow-lists, the traversal (`sanitizeChildren`), the
// `rel`/`target` reverse-tabnabbing protection, `encodeEntities` and the mXSS
// stabilization loop are kept exactly as in Angular. The only structural
// difference is that the inert tree is reached through the platform's
// [InertBodyHelper] (see inert_body.dart) instead of the global `document`.
import '../../common/util/console.dart';
import 'inert_body.dart';
import 'sanitization_errors.dart';
import 'trusted_types.dart';
import 'url_sanitizer.dart';

Set<String> _tagSet(String tags) => tags.split(',').toSet();

// Good source of info about elements and attributes
// https://html.spec.whatwg.org/#semantics
// https://simon.html5.org/html-elements

// Safe Void Elements - HTML5
// https://html.spec.whatwg.org/#void-elements
final Set<String> _voidElements = _tagSet('area,br,col,hr,img,wbr');

// Elements that you can, intentionally, leave open (and which close themselves)
// https://html.spec.whatwg.org/#optional-tags
final Set<String> _optionalEndTagBlockElements = _tagSet('colgroup,dd,dt,li,p,tbody,td,tfoot,th,thead,tr');
final Set<String> _optionalEndTagInlineElements = _tagSet('rp,rt');
final Set<String> _optionalEndTagElements = {..._optionalEndTagInlineElements, ..._optionalEndTagBlockElements};

// Safe Block Elements - HTML5
final Set<String> _blockElements = {
  ..._optionalEndTagBlockElements,
  ..._tagSet('address,article,'
      'aside,blockquote,caption,center,del,details,dialog,dir,div,dl,figure,figcaption,footer,h1,h2,h3,h4,h5,'
      'h6,header,hgroup,hr,ins,main,map,menu,nav,ol,pre,section,summary,table,ul'),
};

// Inline Elements - HTML5
final Set<String> _inlineElements = {
  ..._optionalEndTagInlineElements,
  ..._tagSet('a,abbr,acronym,audio,b,'
      'bdi,bdo,big,br,cite,code,del,dfn,em,font,i,img,ins,kbd,label,map,mark,picture,q,ruby,rp,rt,s,'
      'samp,small,source,span,strike,strong,sub,sup,time,track,tt,u,var,video'),
};

/// Angular's `VALID_ELEMENTS`.
final Set<String> validElements = {
  ..._voidElements,
  ..._blockElements,
  ..._inlineElements,
  ..._optionalEndTagElements,
};

// Attributes that have href and hence need to be sanitized
final Set<String> _uriAttrs = _tagSet('background,cite,href,itemtype,longdesc,poster,src,xlink:href');

final Set<String> _htmlAttrs = _tagSet(
    'abbr,accesskey,align,alt,autoplay,axis,bgcolor,border,cellpadding,cellspacing,class,clear,color,cols,colspan,'
    'compact,controls,coords,datetime,default,dir,download,face,headers,height,hidden,hreflang,hspace,'
    'ismap,itemscope,itemprop,kind,label,lang,language,loop,media,muted,nohref,nowrap,open,preload,rel,rev,role,rows,rowspan,rules,'
    'scope,scrolling,shape,size,sizes,span,srclang,srcset,start,summary,tabindex,target,title,translate,type,usemap,'
    'valign,value,vspace,width');

// Accessibility attributes as per WAI-ARIA 1.1 (W3C Working Draft 14 December 2018)
final Set<String> _ariaAttrs = _tagSet(
    'aria-activedescendant,aria-atomic,aria-autocomplete,aria-busy,aria-checked,aria-colcount,aria-colindex,'
    'aria-colspan,aria-controls,aria-current,aria-describedby,aria-details,aria-disabled,aria-dropeffect,'
    'aria-errormessage,aria-expanded,aria-flowto,aria-grabbed,aria-haspopup,aria-hidden,aria-invalid,'
    'aria-keyshortcuts,aria-label,aria-labelledby,aria-level,aria-live,aria-modal,aria-multiline,'
    'aria-multiselectable,aria-orientation,aria-owns,aria-placeholder,aria-posinset,aria-pressed,aria-readonly,'
    'aria-relevant,aria-required,aria-roledescription,aria-rowcount,aria-rowindex,aria-rowspan,aria-selected,'
    'aria-setsize,aria-sort,aria-valuemax,aria-valuemin,aria-valuenow,aria-valuetext');

// NB: This currently consciously doesn't support SVG. SVG sanitization has had several security
// issues in the past, so it seems safer to leave it out if possible. If support for binding SVG via
// innerHTML is required, SVG attributes should be added here.

// NB: Sanitization does not allow <form> elements or other active elements (<button> etc). Those
// can be sanitized, but they increase security surface area without a legitimate use case, so they
// are left out here.

/// Angular's `VALID_ATTRS`.
final Set<String> validAttrs = {..._uriAttrs, ..._htmlAttrs, ..._ariaAttrs};

// Elements whose content should not be traversed/preserved, if the elements themselves are invalid.
//
// Typically, `<invalid>Some content</invalid>` would traverse (and in this case preserve)
// `Some content`, but strip `invalid-element` opening/closing tags. For some elements, though, we
// don't want to preserve the content, if the elements themselves are going to be removed.
final Set<String> _skipTraversingContentIfInvalidElements = _tagSet('script,style,template');

// NOTE: These regexes intentionally use HTML ASCII whitespace `[\t\n\f\r ]` (not `\s`) and
// case-insensitivity without `unicode: true` (strictly ASCII case-insensitive, as JS `/i` without
// `/u`). Using `\s` would allow non-ASCII whitespace like `rel="x&#160;noopener"` to bypass
// `noopener` injection, and adding unicode mode would fold non-ASCII characters like U+212A (`K`)
// into `_safeTargetRegExp`.
final RegExp _safeTargetRegExp = RegExp(r'^_(?:blank|self|parent|top)$', caseSensitive: false);
final RegExp _openerTokenRegExp = RegExp(r'(?:^|[\t\n\f\r ])opener(?:$|[\t\n\f\r ])', caseSensitive: false);
final RegExp _noopenerTokenRegExp = RegExp(r'(?:^|[\t\n\f\r ])no(?:opener|referrer)(?:$|[\t\n\f\r ])', caseSensitive: false);
final RegExp _htmlSpaceRegExp = RegExp(r'[\t\n\f\r ]+');

/// SanitizingHtmlSerializer serializes a DOM fragment, stripping out any
/// unsafe elements and unsafe attributes.
class _SanitizingHtmlSerializer<N extends Object> {
  _SanitizingHtmlSerializer(this._dom);

  final InertBodyHelper<N> _dom;

  // Explicitly track if something was stripped, to avoid accidentally warning of sanitization just
  // because characters were re-encoded.
  bool sanitizedSomething = false;
  final StringBuffer _buf = StringBuffer();

  String sanitizeChildren(N el) {
    final dom = _dom;
    // This cannot use a TreeWalker, as it has to run on Angular's various DOM adapters.
    // However this code never accesses properties off of `document` before deleting its contents
    // again, so it shouldn't be vulnerable to DOM clobbering.
    var current = dom.firstChild(el);
    var traverseContent = true;
    final parentNodes = <N>[];
    while (current != null) {
      final type = dom.nodeType(current);
      if (type == InertNodeType.element) {
        traverseContent = _startElement(current);
      } else if (type == InertNodeType.text) {
        _chars(dom.nodeValue(current));
      } else {
        // Strip non-element, non-text nodes.
        sanitizedSomething = true;
      }
      if (traverseContent && dom.firstChild(current) != null) {
        // Push current node to the parent stack before entering its content.
        parentNodes.add(current);
        current = dom.getFirstChild(current);
        continue;
      }
      while (current != null) {
        // Leaving the element.
        // Walk up and to the right, closing tags as we go.
        if (dom.nodeType(current) == InertNodeType.element) {
          _endElement(current);
        }

        final next = dom.getNextSibling(current);

        if (next != null) {
          current = next;
          break;
        }

        // There was no next sibling, walk up to the parent node (extract it from the stack).
        current = parentNodes.isEmpty ? null : parentNodes.removeLast();
      }
    }
    return _buf.toString();
  }

  /// Sanitizes an opening element tag (if valid) and returns whether the
  /// element's contents should be traversed. Element content must always be
  /// traversed (even if the element itself is not valid/safe), unless the
  /// element is one of `_skipTraversingContentIfInvalidElements`.
  bool _startElement(N element) {
    final dom = _dom;
    final tagName = dom.getNodeName(element).toLowerCase();
    if (!validElements.contains(tagName)) {
      sanitizedSomething = true;
      return !_skipTraversingContentIfInvalidElements.contains(tagName);
    }
    final buf = _buf
      ..write('<')
      ..write(tagName);
    var addNoopener = false;
    if (tagName == 'a' || tagName == 'area') {
      // Browsers only apply an implicit `noopener` when `target` is an ASCII
      // case-insensitive match for `_blank` (while empty, `_self`, `_parent`,
      // and `_top` do not open a new auxiliary browsing context). Custom target
      // names (e.g. `target="foo"` or `target=" _blank"`) open a new browsing
      // context with `window.opener` populated unless `noopener` or `noreferrer`
      // is explicitly present in `rel`.
      final target = dom.getAttribute(element, 'target');
      if (target != null && target.isNotEmpty && !_safeTargetRegExp.hasMatch(target)) {
        addNoopener = true;
      }
    }
    final attrCount = dom.attributeCount(element);
    for (var i = 0; i < attrCount; i++) {
      final attrName = dom.attributeName(element, i);
      final lower = attrName.toLowerCase();
      if (!validAttrs.contains(lower)) {
        sanitizedSomething = true;
        continue;
      }
      var value = dom.attributeValue(element, i);
      // TODO(martinprobst): Special case image URIs for data:image/...
      if (_uriAttrs.contains(lower)) value = sanitizeUrlInternal(value);
      if (lower == 'rel') {
        final sanitizedRel = _sanitizeRel(value, addNoopener);
        addNoopener = false;
        if (sanitizedRel == null) {
          continue;
        }
        value = sanitizedRel;
      }
      buf
        ..write(' ')
        ..write(attrName)
        ..write('="')
        ..write(encodeEntities(value))
        ..write('"');
    }
    if (addNoopener) {
      buf.write(' rel="noopener"');
    }
    buf.write('>');
    return true;
  }

  String? _sanitizeRel(String value, bool addNoopener) {
    final hasOpener = _openerTokenRegExp.hasMatch(value);
    final needsNoopener = addNoopener && !_noopenerTokenRegExp.hasMatch(value);
    if (!hasOpener && !needsNoopener) {
      return value;
    }
    if (hasOpener) {
      sanitizedSomething = true;
    }
    final tokens = [
      for (final t in value.split(_htmlSpaceRegExp))
        if (t.isNotEmpty && !_openerTokenRegExp.hasMatch(t)) t,
    ];
    if (needsNoopener) {
      tokens.add('noopener');
    }
    return tokens.isEmpty ? null : tokens.join(' ');
  }

  void _endElement(N current) {
    final tagName = _dom.getNodeName(current).toLowerCase();
    if (validElements.contains(tagName) && !_voidElements.contains(tagName)) {
      _buf
        ..write('</')
        ..write(tagName)
        ..write('>');
    }
  }

  void _chars(String chars) {
    _buf.write(encodeEntities(chars));
  }
}

/// Whether [c] is kept verbatim by `encodeEntities`: Angular's
/// `NON_ALPHANUMERIC_REGEXP` (`/([^\#-~ |!])/g`) leaves `#`..`~`, space, `|`
/// and `!` alone, minus `&`, `<` and `>` which get named entities.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool _isVerbatim(int c) => (c >= 0x23 && c <= 0x7E && c != 0x26 && c != 0x3C && c != 0x3E) || c == 0x20 || c == 0x21;

/// Escapes all potentially dangerous characters, so that the resulting
/// string can be safely inserted into attribute or element text
/// (Angular's `encodeEntities`).
///
/// Angular chains four regex replacements:
/// 1. `&` → `&amp;`;
/// 2. surrogate pairs (`/[\uD800-\uDBFF][\uDC00-\uDFFF]/g`) → `&#<code point>;`;
/// 3. every character outside `[#-~ |!]` → `&#<code unit>;` (this includes
///    `"`, controls, whitespace other than space, non-ASCII and lone
///    surrogates);
/// 4. `<` → `&lt;` and `>` → `&gt;`.
/// Each step's output is untouched by the later steps (it only contains
/// characters in `[#-~]` with no `<`/`>`), so a single left-to-right pass
/// over the code units produces the identical string.
String encodeEntities(String value) {
  final length = value.length;
  var i = 0;
  // Fast path: nothing to encode.
  while (i < length && _isVerbatim(value.codeUnitAt(i))) {
    i++;
  }
  if (i == length) return value;

  final out = StringBuffer(value.substring(0, i));
  for (; i < length; i++) {
    final c = value.codeUnitAt(i);
    if (_isVerbatim(c)) {
      out.writeCharCode(c);
    } else if (c == 0x26) {
      out.write('&amp;');
    } else if (c == 0x3C) {
      out.write('&lt;');
    } else if (c == 0x3E) {
      out.write('&gt;');
    } else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < length) {
      final low = value.codeUnitAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        out
          ..write('&#')
          ..write((c - 0xD800) * 0x400 + (low - 0xDC00) + 0x10000)
          ..write(';');
        i++;
      } else {
        out
          ..write('&#')
          ..write(c)
          ..write(';');
      }
    } else {
      out
        ..write('&#')
        ..write(c)
        ..write(';');
    }
  }
  return out.toString();
}

/// Sanitizes the given unsafe, untrusted HTML fragment, and returns HTML text
/// that is safe to add to the DOM in a browser environment (Angular's
/// `_sanitizeHtml`, exported as `ɵ_sanitizeHtml`).
///
/// The result is a `TrustedHTML` when Trusted Types are enabled, the plain
/// [String] otherwise (see trusted_types.dart).
Object sanitizeHtmlInternal(InertBodyHelper<Object> inertBodyHelper, String unsafeHtmlInput) =>
    trustedHTMLFromString(sanitizeHtmlToString(inertBodyHelper, unsafeHtmlInput));

/// [sanitizeHtmlInternal] without the Trusted Types promotion (Angular calls
/// `_sanitizeHtml(...).toString()` for this).
String sanitizeHtmlToString<N extends Object>(InertBodyHelper<N> inertBodyHelper, String unsafeHtmlInput) {
  N? inertBodyElement;
  try {
    var unsafeHtml = unsafeHtmlInput;
    inertBodyElement = _getInertBodyElement(inertBodyHelper, unsafeHtml);

    // mXSS protection. Repeatedly parse the document to make sure it stabilizes, so that a browser
    // trying to auto-correct incorrect HTML cannot cause formerly inert HTML to become dangerous.
    var mXSSAttempts = 5;
    var parsedHtml = unsafeHtml;

    do {
      if (mXSSAttempts == 0) {
        throw SanitizationError('Failed to sanitize html because the input is unstable');
      }
      mXSSAttempts--;

      unsafeHtml = parsedHtml;
      parsedHtml = inertBodyHelper.getInnerHtml(inertBodyElement!);
      // Discard the serialized tree before the next parse allocates another one.
      inertBodyHelper.clearInertBodyElement(inertBodyElement);
      inertBodyElement = null;
      inertBodyElement = _getInertBodyElement(inertBodyHelper, unsafeHtml);
    } while (unsafeHtml != parsedHtml);

    final sanitizer = _SanitizingHtmlSerializer<N>(inertBodyHelper);
    final safeHtml = sanitizer.sanitizeChildren(inertBodyHelper.getTemplateContent(inertBodyElement) ?? inertBodyElement);
    if (sanitizationDevMode && sanitizer.sanitizedSomething) {
      consoleWarn('WARNING: sanitizing HTML stripped some content, see $xssSecurityUrl');
    }

    return safeHtml;
  } finally {
    // In case anything goes wrong, clear out inertElement to reset the entire DOM structure.
    final element = inertBodyElement;
    if (element != null) {
      inertBodyHelper.clearInertBodyElement(element);
    }
  }
}

/// `inertBodyHelper.getInertBodyElement(html)`; Angular then dereferences the
/// result unconditionally (a TypeError on null), so a failed parse throws.
N _getInertBodyElement<N extends Object>(InertBodyHelper<N> helper, String html) {
  final element = helper.getInertBodyElement(html);
  if (element == null) {
    throw SanitizationError('Failed to sanitize html because the inert body element could not be created');
  }
  return element;
}
