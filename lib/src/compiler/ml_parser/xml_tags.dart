// Ported from angular/packages/compiler/src/ml_parser/xml_tags.ts

import 'tags.dart';

class XmlTagDefinition implements TagDefinition {
  @override
  bool closedByParent = false;
  @override
  String? implicitNamespacePrefix;
  @override
  bool isVoid = false;
  @override
  bool ignoreFirstLf = false;
  @override
  bool canSelfClose = true;
  @override
  bool preventNamespaceInheritance = false;

  bool requireExtraParent(String currentParent) {
    return false;
  }

  @override
  bool isClosedByChild(String name) {
    return false;
  }

  @override
  TagContentType getContentType([String? prefix]) {
    return TagContentType.PARSABLE_DATA;
  }
}

final XmlTagDefinition _TAG_DEFINITION = XmlTagDefinition();

XmlTagDefinition getXmlTagDefinition(String tagName) {
  return _TAG_DEFINITION;
}
