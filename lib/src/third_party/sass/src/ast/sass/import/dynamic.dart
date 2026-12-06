// Copyright 2016 Google Inc. Use of this source code is governed by an
// MIT-style license that can be found in the LICENSE file or at
// https://opensource.org/licenses/MIT.

import '../../../../../meta/meta.dart';
import '../../../../../source_span/source_span.dart';

import '../expression/string.dart';
import '../dependency.dart';
import '../import.dart';

/// An import that will load a Sass file at runtime.
///
/// {@category AST}
final class DynamicImport implements Import, SassDependency {
  /// The URL of the file to import, as a string so that a leading `./` is
  /// visible for Node Sass imports.
  ///
  /// If this is relative, it's relative to the containing file.
  ///
  /// @nodoc
  @internal
  final String urlString;

  @override
  final FileSpan span;

  DynamicImport(this.urlString, this.span);

  /// The URL of the file to import.
  ///
  /// If this is relative, it's relative to the containing file.
  @override
  Uri get url => Uri.parse(urlString);

  @override
  FileSpan get urlSpan => span;

  @override
  String toString() => StringExpression.quoteText(urlString);
}
