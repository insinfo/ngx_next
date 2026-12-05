// Ported from angular/packages/compiler/src/ml_parser/tags.ts
// ignore_for_file: constant_identifier_names

enum TagContentType {
  RAW_TEXT,
  ESCAPABLE_RAW_TEXT,
  PARSABLE_DATA,
}

abstract class TagDefinition {
  bool get closedByParent;
  String? get implicitNamespacePrefix;
  bool get isVoid;
  bool get ignoreFirstLf;
  bool get canSelfClose;
  bool get preventNamespaceInheritance;

  bool isClosedByChild(String name);
  TagContentType getContentType([String? prefix]);
}

/// Splits `:namespace:name` into `(namespace, name)`.
///
/// Returns `(null, elementName)` when the name has no namespace.
(String?, String) splitNsName(String elementName, [bool fatal = true]) {
  if (elementName.isEmpty || elementName[0] != ':') {
    return (null, elementName);
  }

  final colonIndex = elementName.indexOf(':', 1);

  if (colonIndex == -1 || colonIndex == 1) {
    if (fatal) {
      throw StateError(
          'Unsupported format "$elementName" expecting ":namespace:name"');
    } else {
      return (null, elementName);
    }
  }

  return (
    elementName.substring(1, colonIndex),
    elementName.substring(colonIndex + 1)
  );
}

// `<ng-container>` tags work the same regardless the namespace
bool isNgContainer(String tagName) => splitNsName(tagName).$2 == 'ng-container';

// `<ng-content>` tags work the same regardless the namespace
bool isNgContent(String tagName) => splitNsName(tagName).$2 == 'ng-content';

// `<ng-template>` tags work the same regardless the namespace
bool isNgTemplate(String tagName) => splitNsName(tagName).$2 == 'ng-template';

String? getNsPrefix(String? fullName) {
  return fullName == null ? null : splitNsName(fullName).$1;
}

/// Note: [prefix] is nullable (TS types it as `string` but callers do pass
/// `null` at runtime); `null` and `''` both mean "no namespace".
String mergeNsAndName(String? prefix, String localName) {
  return (prefix != null && prefix.isNotEmpty)
      ? ':$prefix:$localName'
      : localName;
}
