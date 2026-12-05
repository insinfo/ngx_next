// Ported from angular/packages/compiler/src/schema/trusted_types_sinks.ts
// ignore_for_file: constant_identifier_names

/// Set of tagName|propertyName corresponding to Trusted Types sinks. Properties applying to all
/// tags use '*'.
///
/// Extracted from, and should be kept in sync with
/// https://www.w3.org/TR/trusted-types/#integrations
const Set<String> _TRUSTED_TYPES_SINKS = {
  // NOTE: All strings in this set *must* be lowercase!

  // TrustedHTML
  'iframe|srcdoc',
  '*|innerhtml',
  '*|outerhtml',

  // NB: no TrustedScript here, as the corresponding tags are stripped by the compiler.

  // TrustedScriptURL
  'embed|src',
  'iframe|src',
  'object|codebase',
  'object|data',
};

/// isTrustedTypesSink returns true if the given property on the given DOM tag is a Trusted Types
/// sink. In that case, use `ElementSchemaRegistry.securityContext` to determine which particular
/// Trusted Type is required for values passed to the sink:
/// - SecurityContext.HTML corresponds to TrustedHTML
/// - SecurityContext.RESOURCE_URL corresponds to TrustedScriptURL
bool isTrustedTypesSink(String tagName, String propName) {
  // Make sure comparisons are case insensitive, so that case differences between attribute and
  // property names do not have a security impact.
  tagName = tagName.toLowerCase();
  propName = propName.toLowerCase();

  return _TRUSTED_TYPES_SINKS.contains('$tagName|$propName') ||
      _TRUSTED_TYPES_SINKS.contains('*|$propName');
}
