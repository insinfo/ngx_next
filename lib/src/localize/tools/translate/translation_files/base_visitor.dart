// Ported from angular/packages/localize/tools/src/translate/translation_files/base_visitor.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../compiler/ml_parser/ast.dart';

/// A simple base class for the [Visitor] interface, which is a noop for every method.
///
/// Sub-classes only need to override the methods that they care about.
class BaseVisitor extends Visitor {
  @override
  Object? visitElement(Element element, Object? context) => null;
  @override
  Object? visitAttribute(Attribute attribute, Object? context) => null;
  @override
  Object? visitText(Text text, Object? context) => null;
  @override
  Object? visitComment(Comment comment, Object? context) => null;
  @override
  Object? visitExpansion(Expansion expansion, Object? context) => null;
  @override
  Object? visitExpansionCase(ExpansionCase expansionCase, Object? context) =>
      null;
  @override
  Object? visitBlock(Block block, Object? context) => null;
  @override
  Object? visitBlockParameter(BlockParameter parameter, Object? context) =>
      null;
  @override
  Object? visitLetDeclaration(LetDeclaration decl, Object? context) => null;
}
