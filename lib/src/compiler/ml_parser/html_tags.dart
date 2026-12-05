// Ported from angular/packages/compiler/src/ml_parser/html_tags.ts

import '../schema/dom_element_schema_registry.dart';
import 'tags.dart';

class HtmlTagDefinition implements TagDefinition {
  /// [contentType] is either a [TagContentType] or a
  /// `Map<String, TagContentType>` with a mandatory `'default'` key plus
  /// per-namespace overrides (TS: `{default: TagContentType; [namespace: string]: TagContentType}`).
  HtmlTagDefinition({
    List<String>? closedByChildren,
    bool closedByParent = false,
    String? implicitNamespacePrefix,
    Object contentType = TagContentType.PARSABLE_DATA,
    bool isVoid = false,
    bool ignoreFirstLf = false,
    bool preventNamespaceInheritance = false,
    bool canSelfClose = false,
  })  : assert(contentType is TagContentType ||
            (contentType is Map<String, TagContentType> &&
                contentType.containsKey('default'))),
        _contentType = contentType {
    if (closedByChildren != null && closedByChildren.isNotEmpty) {
      for (final tagName in closedByChildren) {
        _closedByChildren[tagName] = true;
      }
    }
    this.isVoid = isVoid;
    this.closedByParent = closedByParent || isVoid;
    this.implicitNamespacePrefix =
        (implicitNamespacePrefix == null || implicitNamespacePrefix.isEmpty)
            ? null
            : implicitNamespacePrefix;
    this.ignoreFirstLf = ignoreFirstLf;
    this.preventNamespaceInheritance = preventNamespaceInheritance;
    // TS: `canSelfClose ?? isVoid`, but the destructuring default of
    // `canSelfClose` is `false` so the `?? isVoid` branch is never taken.
    this.canSelfClose = canSelfClose;
  }

  final Map<String, bool> _closedByChildren = {};
  final Object _contentType;

  @override
  bool closedByParent = false;
  @override
  late String? implicitNamespacePrefix;
  @override
  late bool isVoid;
  @override
  late bool ignoreFirstLf;
  @override
  late bool canSelfClose;
  @override
  late bool preventNamespaceInheritance;

  @override
  bool isClosedByChild(String name) {
    return isVoid || _closedByChildren.containsKey(name.toLowerCase());
  }

  @override
  TagContentType getContentType([String? prefix]) {
    final contentType = _contentType;
    if (contentType is Map<String, TagContentType>) {
      final overrideType = prefix == null ? null : contentType[prefix];
      return overrideType ?? contentType['default']!;
    }
    return contentType as TagContentType;
  }
}

HtmlTagDefinition? _DEFAULT_TAG_DEFINITION;

// see https://www.w3.org/TR/html51/syntax.html#optional-tags
// This implementation does not fully conform to the HTML5 spec.
Map<String, HtmlTagDefinition>? _TAG_DEFINITIONS;

HtmlTagDefinition getHtmlTagDefinition(String tagName) {
  var tagDefinitions = _TAG_DEFINITIONS;
  if (tagDefinitions == null) {
    _DEFAULT_TAG_DEFINITION = HtmlTagDefinition(canSelfClose: true);
    tagDefinitions = _TAG_DEFINITIONS = <String, HtmlTagDefinition>{
      'base': HtmlTagDefinition(isVoid: true),
      'meta': HtmlTagDefinition(isVoid: true),
      'area': HtmlTagDefinition(isVoid: true),
      'embed': HtmlTagDefinition(isVoid: true),
      'link': HtmlTagDefinition(isVoid: true),
      'img': HtmlTagDefinition(isVoid: true),
      'input': HtmlTagDefinition(isVoid: true),
      'param': HtmlTagDefinition(isVoid: true),
      'hr': HtmlTagDefinition(isVoid: true),
      'br': HtmlTagDefinition(isVoid: true),
      'source': HtmlTagDefinition(isVoid: true),
      'track': HtmlTagDefinition(isVoid: true),
      'wbr': HtmlTagDefinition(isVoid: true),
      'p': HtmlTagDefinition(
        closedByChildren: [
          'address',
          'article',
          'aside',
          'blockquote',
          'div',
          'dl',
          'fieldset',
          'footer',
          'form',
          'h1',
          'h2',
          'h3',
          'h4',
          'h5',
          'h6',
          'header',
          'hgroup',
          'hr',
          'main',
          'nav',
          'ol',
          'p',
          'pre',
          'section',
          'table',
          'ul',
        ],
        closedByParent: true,
      ),
      'thead': HtmlTagDefinition(closedByChildren: ['tbody', 'tfoot']),
      'tbody': HtmlTagDefinition(
          closedByChildren: ['tbody', 'tfoot'], closedByParent: true),
      'tfoot':
          HtmlTagDefinition(closedByChildren: ['tbody'], closedByParent: true),
      'tr': HtmlTagDefinition(closedByChildren: ['tr'], closedByParent: true),
      'td': HtmlTagDefinition(
          closedByChildren: ['td', 'th'], closedByParent: true),
      'th': HtmlTagDefinition(
          closedByChildren: ['td', 'th'], closedByParent: true),
      'col': HtmlTagDefinition(isVoid: true),
      'svg': HtmlTagDefinition(implicitNamespacePrefix: 'svg'),
      'foreignObject': HtmlTagDefinition(
        // Usually the implicit namespace here would be redundant since it will be inherited from
        // the parent `svg`, but we have to do it for `foreignObject`, because the way the parser
        // works is that the parent node of an end tag is its own start tag which means that
        // the `preventNamespaceInheritance` on `foreignObject` would have it default to the
        // implicit namespace which is `html`, unless specified otherwise.
        implicitNamespacePrefix: 'svg',
        // We want to prevent children of foreignObject from inheriting its namespace, because
        // the point of the element is to allow nodes from other namespaces to be inserted.
        preventNamespaceInheritance: true,
      ),
      'math': HtmlTagDefinition(implicitNamespacePrefix: 'math'),
      'li': HtmlTagDefinition(closedByChildren: ['li'], closedByParent: true),
      'dt': HtmlTagDefinition(closedByChildren: ['dt', 'dd']),
      'dd': HtmlTagDefinition(
          closedByChildren: ['dt', 'dd'], closedByParent: true),
      'rb': HtmlTagDefinition(
        closedByChildren: ['rb', 'rt', 'rtc', 'rp'],
        closedByParent: true,
      ),
      'rt': HtmlTagDefinition(
        closedByChildren: ['rb', 'rt', 'rtc', 'rp'],
        closedByParent: true,
      ),
      'rtc': HtmlTagDefinition(
          closedByChildren: ['rb', 'rtc', 'rp'], closedByParent: true),
      'rp': HtmlTagDefinition(
        closedByChildren: ['rb', 'rt', 'rtc', 'rp'],
        closedByParent: true,
      ),
      'optgroup': HtmlTagDefinition(
          closedByChildren: ['optgroup'], closedByParent: true),
      'option': HtmlTagDefinition(
        closedByChildren: ['option', 'optgroup'],
        closedByParent: true,
      ),
      'pre': HtmlTagDefinition(ignoreFirstLf: true),
      'listing': HtmlTagDefinition(ignoreFirstLf: true),
      'style': HtmlTagDefinition(contentType: TagContentType.RAW_TEXT),
      'script': HtmlTagDefinition(contentType: TagContentType.RAW_TEXT),
      'title': HtmlTagDefinition(
        // The browser supports two separate `title` tags which have to use
        // a different content type: `HTMLTitleElement` and `SVGTitleElement`
        contentType: <String, TagContentType>{
          'default': TagContentType.ESCAPABLE_RAW_TEXT,
          'svg': TagContentType.PARSABLE_DATA,
        },
      ),
      'textarea': HtmlTagDefinition(
        contentType: TagContentType.ESCAPABLE_RAW_TEXT,
        ignoreFirstLf: true,
      ),
    };

    for (final knownTagName
        in DomElementSchemaRegistry().allKnownElementNames()) {
      if (!tagDefinitions.containsKey(knownTagName) &&
          getNsPrefix(knownTagName) == null) {
        tagDefinitions[knownTagName] = HtmlTagDefinition(canSelfClose: false);
      }
    }
  }
  // We have to make both a case-sensitive and a case-insensitive lookup, because
  // HTML tag names are case insensitive, whereas some SVG tags are case sensitive.
  return tagDefinitions[tagName] ??
      tagDefinitions[tagName.toLowerCase()] ??
      _DEFAULT_TAG_DEFINITION!;
}
