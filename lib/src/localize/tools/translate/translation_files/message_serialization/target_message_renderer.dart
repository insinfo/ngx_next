// Ported from angular/packages/localize/tools/src/translate/translation_files/message_serialization/target_message_renderer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../translations.dart';
import 'message_renderer.dart';

/// A message renderer that outputs `ParsedTranslation` objects.
class TargetMessageRenderer implements MessageRenderer<ParsedTranslation> {
  final _MessageInfo _current = _MessageInfo();
  int _icuDepth = 0;

  @override
  ParsedTranslation get message =>
      makeParsedTranslation(_current.messageParts, _current.placeholderNames);

  @override
  void startRender() {}

  @override
  void endRender() {
    _storeMessagePart();
  }

  @override
  void text(String text) {
    _current.text += text;
  }

  @override
  void placeholder(String name, String? body) {
    _renderPlaceholder(name);
  }

  @override
  void startPlaceholder(String name) {
    _renderPlaceholder(name);
  }

  @override
  void closePlaceholder(String name) {
    _renderPlaceholder(name);
  }

  @override
  void startContainer() {}

  @override
  void closeContainer() {}

  @override
  void startIcu() {
    _icuDepth++;
    text('{');
  }

  @override
  void endIcu() {
    _icuDepth--;
    text('}');
  }

  String _normalizePlaceholderName(String name) => name.replaceAll('-', '_');

  void _renderPlaceholder(String name) {
    name = _normalizePlaceholderName(name);
    if (_icuDepth > 0) {
      text('{$name}');
    } else {
      _storeMessagePart();
      _current.placeholderNames.add(name);
    }
  }

  void _storeMessagePart() {
    _current.messageParts.add(_current.text);
    _current.text = '';
  }
}

class _MessageInfo {
  final List<String> messageParts = <String>[];
  final List<String> placeholderNames = <String>[];
  String text = '';
}
