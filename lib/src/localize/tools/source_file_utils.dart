// Ported from angular/packages/localize/tools/src/source_file_utils.ts (the parts that do not
// depend on Babel).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../messages.dart';

/// Serializes the 1-based start (and end, when on another line) line of [location].
String serializeLocationPosition(SourceLocation location) {
  final endLineString = location.end.line != location.start.line
      ? ',${location.end.line + 1}'
      : '';
  return '${location.start.line + 1}$endLineString';
}
