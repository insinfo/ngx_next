// Port of angular/packages/core/src/sanitization/dom_security_schema.ts: the
// runtime copy of the DOM security schema, used when the security context of
// a binding can only be decided at runtime (host bindings, whose element is
// unknown at compile time) and by `validateAttribute`.
//
// Keep in sync with lib/src/compiler/schema/dom_security_schema.dart (the
// compiler copy, ported from packages/compiler/src/schema/dom_security_schema.ts).

/// A SecurityContext marks a location that has dangerous security
/// implications, e.g. a DOM property like `innerHTML` that could cause Cross
/// Site Scripting (XSS) security bugs when improperly handled.
///
/// See [DomSanitizer] for more details on security in Angular applications.
///
/// Member order (and so `index`) matches Angular's numeric enum values.
enum SecurityContext {
  // ignore: constant_identifier_names
  NONE,
  // ignore: constant_identifier_names
  HTML,
  // ignore: constant_identifier_names
  STYLE,
  // ignore: constant_identifier_names
  SCRIPT,
  // ignore: constant_identifier_names
  URL,
  // ignore: constant_identifier_names
  RESOURCE_URL,
  // ignore: constant_identifier_names
  ATTRIBUTE_NO_BINDING,
}

// =================================================================================================
// =================================================================================================
// =========== S T O P   -  S T O P   -  S T O P   -  S T O P   -  S T O P   -  S T O P  ===========
// =================================================================================================
// =================================================================================================
//
//        DO NOT EDIT THIS LIST OF SECURITY SENSITIVE PROPERTIES WITHOUT A SECURITY REVIEW!
//
// =================================================================================================

/// Property/attribute name → namespace → tag name → context. All keys are
/// lower-case; the namespace key is `''` for HTML/default, `'svg'`, `'math'`.
typedef _SecuritySchema = Map<String, Map<String, Map<String, SecurityContext>>>;

/// Angular's `SVG_NAMESPACE` (short namespace name used by templates).
const String svgNamespace = 'svg';

/// Angular's `MATH_ML_NAMESPACE`.
const String mathMlNamespace = 'math';

const String _noNamespace = '';
const String _matchAllElements = '*';

/// Angular's `NAMESPACE_URIS` (packages/core/src/render3/namespaces.ts):
/// namespace URI → short namespace name.
const Map<String, String> namespaceUrisToShortNames = {
  'http://www.w3.org/2000/svg': svgNamespace,
  'http://www.w3.org/1998/Math/MathML': mathMlNamespace,
};

final _SecuritySchema _securitySchema = _buildSecuritySchema();

_SecuritySchema _buildSecuritySchema() {
  final schema = <String, Map<String, Map<String, SecurityContext>>>{};

  void registerContext(SecurityContext ctx, String? namespace, List<(String, List<String>)> specs) {
    final nsKey = namespace ?? _noNamespace;
    for (final (element, attributeNames) in specs) {
      final tagName = element.toLowerCase();
      for (final attr in attributeNames) {
        final attrSchema = schema.putIfAbsent(attr.toLowerCase(), () => <String, Map<String, SecurityContext>>{});
        final nsSchema = attrSchema.putIfAbsent(nsKey, () => <String, SecurityContext>{});
        nsSchema[tagName] = ctx;
      }
    }
  }

  // Case is insignificant below, all element and attribute names are lower-cased for lookup.

  registerContext(SecurityContext.HTML, /* Namespace */ null, [
    ('iframe', ['srcdoc']),
    ('*', ['innerHTML', 'outerHTML']),
  ]);
  registerContext(SecurityContext.STYLE, /* Namespace */ null, [
    ('*', ['style']),
  ]);
  // NB: no SCRIPT contexts here, they are never allowed due to the parser stripping them.
  registerContext(SecurityContext.URL, /* Namespace */ null, [
    ('*', ['formAction']),
    ('area', ['href']),
    ('a', ['href', 'xlink:href']),
    ('form', ['action']),
  ]);

  registerContext(SecurityContext.URL, mathMlNamespace, [
    // MathML namespace
    // https://crsrc.org/c/third_party/blink/renderer/core/sanitizer/sanitizer.cc;l=753-768;drc=b3eb16372dcd3317d65e9e0265015e322494edcd;bpv=1;bpt=1
    ('*', ['href', 'xlink:href']),
  ]);

  registerContext(SecurityContext.RESOURCE_URL, /* Namespace */ null, [
    ('base', ['href']),
    ('embed', ['src']),
    ('frame', ['src']),
    ('iframe', ['src']),
    ('link', ['href']),
    ('object', ['codebase', 'data']),
  ]);

  registerContext(SecurityContext.URL, svgNamespace, [
    ('a', ['href', 'xlink:href']),
  ]);

  // Keep this in sync with SECURITY_SENSITIVE_ELEMENTS in packages/core/src/sanitization/sanitization.ts
  // The `unknown` elements refer to cases when we need to validate the input/binding in a directive (host bindings)
  // and the directive can be applied to multiple different elements (with different tag names). In this case we generate
  // a special instruction that an attribute might potentially be security-sensitive and defer the actual security check
  // to runtime, when we apply that directive to a concrete elements, thus we can check the combination of tag+attribute
  // against the set that requires sanitization.
  // These are unsafe as `attributeName` can be `href` or `xlink:href`
  // See: http://b/463880509#comment7
  registerContext(SecurityContext.ATTRIBUTE_NO_BINDING, svgNamespace, [
    ('animate', ['attributeName', 'values', 'to', 'from']),
    ('set', ['to', 'attributeName']),
    ('animateMotion', ['attributeName']),
    ('animateTransform', ['attributeName']),
  ]);

  registerContext(SecurityContext.ATTRIBUTE_NO_BINDING, /* Namespace */ null, [
    (
      'unknown',
      [
        'attributeName',
        'values',
        'to',
        'from',
        'sandbox',
        'allow',
        'allowFullscreen',
        'referrerPolicy',
        'csp',
        'fetchPriority',
        'credentialless',
      ],
    ),
    (
      'iframe',
      [
        'sandbox',
        'allow',
        'allowFullscreen',
        'referrerPolicy',
        'csp',
        'fetchPriority',
        'credentialless',
      ],
    ),
  ]);

  return schema;
}

/// Strips leading colons (`propName.replace(/^:+/, '')`).
String _stripLeadingColons(String name) {
  var i = 0;
  while (i < name.length && name.codeUnitAt(i) == 0x3A) {
    i++;
  }
  return i == 0 ? name : name.substring(i);
}

/// Checks the SecurityContext for a given tag and property
/// (Angular's `checkSecurityContext`).
///
/// [tagName] is e.g. `'div'` or `'a'`, [propName] the property or attribute
/// name and [namespace] the short namespace of the element, if any
/// (`'svg'` or `'math'`).
SecurityContext checkSecurityContext(String tagName, String propName, [String? namespace]) {
  final attrSchema = _securitySchema[_stripLeadingColons(propName).toLowerCase()];
  if (attrSchema == null) {
    return SecurityContext.NONE;
  }

  final tagLower = tagName.toLowerCase();
  SecurityContext? context;

  if (namespace != null && namespace.isNotEmpty) {
    final nsSchema = attrSchema[namespace];
    if (nsSchema != null) {
      context = nsSchema[tagLower] ?? nsSchema[_matchAllElements];
    }
  }

  if (context == null) {
    final defaultSchema = attrSchema[_noNamespace];
    if (defaultSchema != null) {
      context = defaultSchema[tagLower] ?? defaultSchema[_matchAllElements];
    }
  }

  // An SVG animation element declared outside of an `<svg>` has no explicit namespace at compile
  // time, but can still animate once it is projected into an SVG subtree.
  if (context == null && (namespace == null || namespace == _noNamespace)) {
    final svgSchema = attrSchema[svgNamespace];
    if (svgSchema != null) {
      context = svgSchema[tagLower];
    }
  }

  return context ?? SecurityContext.NONE;
}

/// Read-only view of the runtime security schema (Angular's `SECURITY_SCHEMA()`),
/// for tests that keep it in sync with the compiler's copy.
Map<String, Map<String, Map<String, SecurityContext>>> securitySchemaForTesting() => {
      for (final a in _securitySchema.entries)
        a.key: {
          for (final n in a.value.entries) n.key: Map<String, SecurityContext>.unmodifiable(n.value),
        },
    };
