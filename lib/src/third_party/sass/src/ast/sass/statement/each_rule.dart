// Copyright 2016 Google Inc. Use of this source code is governed by an
// MIT-style license that can be found in the LICENSE file or at
// https://opensource.org/licenses/MIT.

import '../../../../../source_span/source_span.dart';

import '../../../util/string.dart';
import '../../../visitor/interface/statement.dart';
import '../expression.dart';
import '../statement.dart';
import 'parent.dart';

/// An `@each` rule.
///
/// This iterates over values in a list or map.
///
/// {@category AST}
final class EachRule extends ParentStatement<List<Statement>> {
  /// The expression whose value this iterates through.
  final Expression list;

  @override
  final FileSpan span;

  EachRule(
    Iterable<String> variables,
    this.list,
    Iterable<Statement> children,
    this.span,
  ) : variables = List<String>.unmodifiable(variables),
      super(List<Statement>.unmodifiable(children));

  /// The variables assigned for each iteration.
  ///
  /// These are the semantic contents of the identifiers, with escapes resolved.
  final List<String> variables;

  @override
  T accept<T>(StatementVisitor<T> visitor) => visitor.visitEachRule(this);

  @override
  String toString() {
    var variables = this.variables.map(
      (variable) => '\$${variable.toCssIdentifier()}',
    );
    return "@each ${variables.join(', ')} in $list {${children.join(" ")}}";
  }
}
