// Ported from angular/packages/compiler/src/template_parser/template_preparser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
// ignore_for_file: constant_identifier_names

import '../ml_parser/ast.dart' as html;
import '../ml_parser/tags.dart' show isNgContent, splitNsName;

const String _NG_CONTENT_SELECT_ATTR = 'select';
const String _LINK_ELEMENT = 'link';
const String _LINK_STYLE_REL_ATTR = 'rel';
const String _LINK_STYLE_HREF_ATTR = 'href';
const String _LINK_STYLE_REL_VALUE = 'stylesheet';
const String _STYLE_ELEMENT = 'style';
const String _SCRIPT_ELEMENT = 'script';
const String _NG_NON_BINDABLE_ATTR = 'ngNonBindable';
const String _NG_PROJECT_AS = 'ngProjectAs';

PreparsedElement preparseElement(html.Element ast) {
  String? selectAttr;
  String? hrefAttr;
  String? relAttr;
  var nonBindable = false;
  var projectAs = '';

  for (final attr in ast.attrs) {
    final lcAttrName = attr.name.toLowerCase();
    if (lcAttrName == _NG_CONTENT_SELECT_ATTR) {
      selectAttr = attr.value;
    } else if (lcAttrName == _LINK_STYLE_HREF_ATTR) {
      hrefAttr = attr.value;
    } else if (lcAttrName == _LINK_STYLE_REL_ATTR) {
      relAttr = attr.value;
    } else if (attr.name == _NG_NON_BINDABLE_ATTR) {
      nonBindable = true;
    } else if (attr.name == _NG_PROJECT_AS) {
      if (attr.value.isNotEmpty) {
        projectAs = attr.value;
      }
    }
  }

  // Normalize selector to '*' if empty
  if (selectAttr == null || selectAttr.isEmpty) selectAttr = '*';

  final nodeName = ast.name.toLowerCase();
  // Custom namespaces fall back to HTML, where script elements are executable.
  final nodeNameWithoutNamespace = splitNsName(nodeName).$2;
  var type = PreparsedElementType.OTHER;
  if (isNgContent(nodeName)) {
    type = PreparsedElementType.NG_CONTENT;
  } else if (_STYLE_ELEMENT == nodeName) {
    type = PreparsedElementType.STYLE;
  } else if (_SCRIPT_ELEMENT == nodeNameWithoutNamespace) {
    type = PreparsedElementType.SCRIPT;
  } else if (nodeName == _LINK_ELEMENT && relAttr == _LINK_STYLE_REL_VALUE) {
    type = PreparsedElementType.STYLESHEET;
  }
  return PreparsedElement(type, selectAttr, hrefAttr, nonBindable, projectAs);
}

enum PreparsedElementType {
  NG_CONTENT,
  STYLE,
  STYLESHEET,
  SCRIPT,
  OTHER,
}

class PreparsedElement {
  PreparsedElement(
    this.type,
    this.selectAttr,
    this.hrefAttr,
    this.nonBindable,
    this.projectAs,
  );

  PreparsedElementType type;
  String selectAttr;
  String? hrefAttr;
  bool nonBindable;
  String projectAs;
}
