// Ported from angular/packages/compiler/src/core.ts
// ignore_for_file: constant_identifier_names

/// A SecurityContext marks a location that has dangerous security implications, e.g. a DOM
/// property like `innerHTML` that could cause Cross Site Scripting (XSS) security bugs when
/// improperly handled.
///
/// See DomSanitizer for more details on security in Angular applications.
///
/// (In the TypeScript sources this enum lives in `schema/dom_security_schema.ts` and is
/// re-exported from `core.ts`; member order / indices are identical.)
enum SecurityContext {
  NONE,
  HTML,
  STYLE,
  SCRIPT,
  URL,
  RESOURCE_URL,
  ATTRIBUTE_NO_BINDING,
}

class SchemaMetadata {
  const SchemaMetadata(this.name);

  final String name;
}

const SchemaMetadata CUSTOM_ELEMENTS_SCHEMA = SchemaMetadata('custom-elements');

const SchemaMetadata NO_ERRORS_SCHEMA = SchemaMetadata('no-errors-schema');
