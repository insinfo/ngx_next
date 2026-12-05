// Ported from angular/packages/compiler/src/schema/dom_security_schema.ts
// ignore_for_file: constant_identifier_names, non_constant_identifier_names

import '../core.dart';

// The TS file declares `SecurityContext` itself (and core.ts re-exports it); in
// Dart it lives in `core.dart` and is re-exported here for parity.
export '../core.dart' show SecurityContext;

// =================================================================================================
// =================================================================================================
// =========== S T O P   -  S T O P   -  S T O P   -  S T O P   -  S T O P   -  S T O P  ===========
// =================================================================================================
// =================================================================================================
//
//        DO NOT EDIT THIS LIST OF SECURITY SENSITIVE PROPERTIES WITHOUT A SECURITY REVIEW!
//
// =================================================================================================

/// A security schema mapping property or attribute names to namespaces,
/// tag names, and finally their corresponding `SecurityContext`.
///
/// - The first level keys are lowercase property or attribute names (e.g., `'href'`, `'srcdoc'`).
/// - The second level keys are lowercase namespaces (e.g., `''` for HTML/default, `'svg'`, `'math'`).
/// - The third level keys are lowercase tag names (e.g., `'a'`, `'iframe'`, or `'*'` for all elements)
///   mapping to the appropriate `SecurityContext` value.
typedef SecuritySchema = Map<
    String, // Property/Attribute Name
    Map<
        String, // Namespace
        Map<
            String, // Tag Name
            SecurityContext>>>;

SecuritySchema? _SECURITY_SCHEMA;
const String SVG_NAMESPACE = 'svg';
const String MATH_ML_NAMESPACE = 'math';
const String _NO_NAMESPACE = '';
const String _MATCH_ALL_ELEMENTS = '*';

/// @remarks Keep is a copy of DOM Security Schema.
/// @see [SECURITY_SCHEMA](../../../compiler/src/schema/dom_security_schema.ts)
SecuritySchema SECURITY_SCHEMA() {
  final existing = _SECURITY_SCHEMA;
  if (existing != null) {
    return existing;
  }

  final schema =
      _SECURITY_SCHEMA = <String, Map<String, Map<String, SecurityContext>>>{};

  // Case is insignificant below, all element and attribute names are lower-cased for lookup.

  _registerContext(schema, SecurityContext.HTML, /* Namespace */ null, [
    ('iframe', ['srcdoc']),
    ('*', ['innerHTML', 'outerHTML']),
  ]);
  _registerContext(schema, SecurityContext.STYLE, /* Namespace */ null, [
    ('*', ['style']),
  ]);
  // NB: no SCRIPT contexts here, they are never allowed due to the parser stripping them.
  _registerContext(schema, SecurityContext.URL, /* Namespace */ null, [
    ('*', ['formAction']),
    ('area', ['href']),
    ('a', ['href', 'xlink:href']),
    ('form', ['action']),
  ]);

  _registerContext(schema, SecurityContext.URL, MATH_ML_NAMESPACE, [
    // MathML namespace
    // https://crsrc.org/c/third_party/blink/renderer/core/sanitizer/sanitizer.cc;l=753-768;drc=b3eb16372dcd3317d65e9e0265015e322494edcd;bpv=1;bpt=1
    ('*', ['href', 'xlink:href']),
  ]);

  _registerContext(schema, SecurityContext.RESOURCE_URL, /* Namespace */ null, [
    ('base', ['href']),
    ('embed', ['src']),
    ('frame', ['src']),
    ('iframe', ['src']),
    ('link', ['href']),
    ('object', ['codebase', 'data']),
  ]);

  _registerContext(schema, SecurityContext.URL, SVG_NAMESPACE, [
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
  _registerContext(
      schema, SecurityContext.ATTRIBUTE_NO_BINDING, SVG_NAMESPACE, [
    ('animate', ['attributeName', 'values', 'to', 'from']),
    ('set', ['to', 'attributeName']),
    ('animateMotion', ['attributeName']),
    ('animateTransform', ['attributeName']),
  ]);

  _registerContext(
      schema, SecurityContext.ATTRIBUTE_NO_BINDING, /* Namespace */ null, [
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

void _registerContext(
  SecuritySchema schema,
  SecurityContext ctx,
  String? namespace,
  List<(String tagName, List<String> attributeNames)> specs,
) {
  final nsKey = namespace ?? _NO_NAMESPACE;
  for (final (element, attributeNames) in specs) {
    final tagName = element.toLowerCase();

    for (final attr in attributeNames) {
      final attrLower = attr.toLowerCase();
      final attrSchema = schema.putIfAbsent(
          attrLower, () => <String, Map<String, SecurityContext>>{});
      final nsSchema =
          attrSchema.putIfAbsent(nsKey, () => <String, SecurityContext>{});
      nsSchema[tagName] = ctx;
    }
  }
}

final RegExp _LEADING_COLONS = RegExp(r'^:+');

/// Checks the SecurityContext for a given tag and property.
/// @param tagName The tag name (e.g. 'div', or 'a')
/// @param propName The property or attribute name
/// @param namespace The namespace of the element, if any (e.g. 'svg' or 'math')
SecurityContext checkSecurityContext(
  String tagName,
  String propName, [
  String? namespace,
]) {
  final securitySchema = SECURITY_SCHEMA();
  final normalizedPropName =
      propName.replaceFirst(_LEADING_COLONS, '').toLowerCase();
  final attrSchema = securitySchema[normalizedPropName];
  if (attrSchema == null) {
    return SecurityContext.NONE;
  }

  final tagLower = tagName.toLowerCase();
  SecurityContext? context;

  if (namespace != null && namespace.isNotEmpty) {
    final nsSchema = attrSchema[namespace];
    if (nsSchema != null) {
      context = nsSchema[tagLower] ?? nsSchema[_MATCH_ALL_ELEMENTS];
    }
  }

  if (context == null) {
    final defaultSchema = attrSchema[_NO_NAMESPACE];
    if (defaultSchema != null) {
      context = defaultSchema[tagLower] ?? defaultSchema[_MATCH_ALL_ELEMENTS];
    }
  }

  // An SVG animation element declared outside of an `<svg>` has no explicit namespace at compile
  // time, but can still animate once it is projected into an SVG subtree.
  if (context == null && (namespace == null || namespace == _NO_NAMESPACE)) {
    final svgSchema = attrSchema[SVG_NAMESPACE];
    if (svgSchema != null) {
      context = svgSchema[tagLower];
    }
  }

  return context ?? SecurityContext.NONE;
}
