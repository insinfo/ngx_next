// Ported from angular/packages/localize/tools/src/extract/translation_files/translation_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../messages.dart';

/// Implement this interface to provide a class that can render messages into a translation file.
abstract interface class TranslationSerializer {
  /// Serialize the contents of a translation file containing the given [messages].
  ///
  /// Returns the contents of the serialized file.
  String serialize(List<ParsedMessage> messages);
}
