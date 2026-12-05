// Ported from angular/packages/compiler/src/schema/element_schema_registry.ts

import '../core.dart';

abstract class ElementSchemaRegistry {
  bool hasProperty(
      String tagName, String propName, List<SchemaMetadata> schemaMetas);
  bool hasElement(String tagName, List<SchemaMetadata> schemaMetas);
  SecurityContext securityContext(
    String elementName,
    String propName,
    bool isAttribute,
  );
  List<String> allKnownElementNames();
  String getMappedPropName(String propName);
  String getDefaultComponentElementName();
  ({bool error, String? msg}) validateProperty(String name);
  ({bool error, String? msg}) validateAttribute(String name);
  String normalizeAnimationStyleProperty(String propName);

  /// [val] is a `String` or a `num` (TS: `string | number`).
  ({String? error, String value}) normalizeAnimationStyleValue(
    String camelCaseProp,
    String userProvidedProp,
    Object val,
  );
}
