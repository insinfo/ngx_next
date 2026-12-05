// Ported from angular/packages/localize/tools/src/translate/translation_files/message_serialization/message_renderer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

/// Receives the parts of a translation message, as visited by a `MessageSerializer`, and renders
/// them into a [message] of type [T].
abstract interface class MessageRenderer<T> {
  T get message;
  void startRender();
  void endRender();
  void text(String text);
  void placeholder(String name, String? body);
  void startPlaceholder(String name);
  void closePlaceholder(String name);
  void startContainer();
  void closeContainer();
  void startIcu();
  void endIcu();
}
