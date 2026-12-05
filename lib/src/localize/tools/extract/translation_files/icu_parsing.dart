// Ported from angular/packages/localize/tools/src/extract/translation_files/icu_parsing.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

/// Split the given [text] into an array of "static strings" and ICU "placeholder names".
///
/// This is required because ICU expressions in `$localize` tagged messages may contain "dynamic"
/// piece (e.g. interpolations or element markers). These markers need to be translated to
/// placeholders in extracted translation files. So we must parse ICUs to identify them and separate
/// them out so that the translation serializers can render them appropriately.
///
/// An example of an ICU with interpolations:
///
/// ```
/// {VAR_PLURAL, plural, one {{INTERPOLATION}} other {{INTERPOLATION_1} post}}
/// ```
///
/// In this ICU, `INTERPOLATION` and `INTERPOLATION_1` are actually placeholders that will be
/// replaced with dynamic content at runtime.
///
/// Such placeholders are identifiable as text wrapped in curly braces, within an ICU case
/// expression.
///
/// To complicate matters, it is possible for ICUs to be nested indefinitely within each other. In
/// such cases, the nested ICU expression appears enclosed in a set of curly braces in the same way
/// as a placeholder. The nested ICU expressions can be differentiated from placeholders as they
/// contain a comma `,`, which separates the ICU value from the ICU type.
///
/// Furthermore, nested ICUs can have placeholders of their own, which need to be extracted.
///
/// Returns an array of strings, where
///  - even values are static strings (e.g. 0, 2, 4, etc)
///  - odd values are placeholder names (e.g. 1, 3, 5, etc)
List<String> extractIcuPlaceholders(String text) {
  final state = _StateStack();
  final pieces = _IcuPieces();

  var lastPos = 0;
  // `braces.lastIndex` of the TS global regex `/[{}]/g`.
  var lastIndex = 0;
  while (true) {
    var matchIndex = -1;
    for (var i = lastIndex; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x7b || c == 0x7d) {
        matchIndex = i;
        break;
      }
    }
    if (matchIndex < 0) break;
    lastIndex = matchIndex + 1;

    if (text.codeUnitAt(matchIndex) == 0x7b /* { */) {
      state.enterBlock();
    } else {
      // We must have hit a `}`
      state.leaveBlock();
    }

    if (state.getCurrent() == _ParserState.placeholder) {
      final name = _tryParsePlaceholder(text, lastIndex);
      if (name != null && name.isNotEmpty) {
        // We found a placeholder so store it in the pieces;
        // store the current static text (minus the opening curly brace);
        // skip the closing brace and leave the placeholder block.
        pieces.addText(text.substring(lastPos, lastIndex - 1));
        pieces.addPlaceholder(name);
        lastIndex += name.length + 1;
        state.leaveBlock();
      } else {
        // This is not a placeholder, so it must be a nested ICU;
        // store the current static text (including the opening curly brace).
        pieces.addText(text.substring(lastPos, lastIndex));
        state.nestedIcu();
      }
    } else {
      pieces.addText(text.substring(lastPos, lastIndex));
    }
    lastPos = lastIndex;
  }

  // Capture the last piece of text after the ICUs (if any).
  pieces.addText(text.substring(lastPos));
  return pieces.toArray();
}

/// A helper class to store the pieces ("static text" or "placeholder name") in an ICU.
class _IcuPieces {
  final List<String> _pieces = <String>[''];

  /// Add the given [text] to the current "static text" piece.
  ///
  /// Sequential calls to `addText()` will append to the current text piece.
  void addText(String text) {
    _pieces[_pieces.length - 1] += text;
  }

  /// Add the given placeholder [name] to the stored pieces.
  void addPlaceholder(String name) {
    _pieces
      ..add(name)
      ..add('');
  }

  /// Even values are static strings (e.g. 0, 2, 4, etc)
  /// Odd values are placeholder names (e.g. 1, 3, 5, etc)
  List<String> toArray() => _pieces;
}

enum _ParserState { icu, kase, placeholder }

/// A helper class to track the current state of parsing the strings for ICU placeholders.
///
/// State changes happen when we enter or leave a curly brace block.
/// Since ICUs can be nested the state is stored as a stack.
class _StateStack {
  final List<_ParserState> _stack = <_ParserState>[];

  /// Update the state upon entering a block.
  ///
  /// The new state is computed from the current state and added to the stack.
  void enterBlock() {
    switch (getCurrent()) {
      case _ParserState.icu:
        _stack.add(_ParserState.kase);
      case _ParserState.kase:
        _stack.add(_ParserState.placeholder);
      case _ParserState.placeholder:
        _stack.add(_ParserState.kase);
      case null:
        _stack.add(_ParserState.icu);
    }
  }

  /// Update the state upon leaving a block.
  ///
  /// The previous state is popped off the stack (a no-op on an empty stack, like `Array.pop()`).
  _ParserState? leaveBlock() => _stack.isEmpty ? null : _stack.removeLast();

  /// Update the state upon arriving at a nested ICU.
  ///
  /// In this case, the current state of "placeholder" is incorrect, so this is popped off and the
  /// correct "icu" state is stored.
  void nestedIcu() {
    final current = leaveBlock();
    if (current != _ParserState.placeholder) {
      throw StateError(
          'Assertion failure: A nested ICU must replace a placeholder but got ${current?.name}');
    }
    _stack.add(_ParserState.icu);
  }

  /// Get the current (most recent) state from the stack.
  _ParserState? getCurrent() => _stack.isEmpty ? null : _stack.last;
}

/// Attempt to parse a simple placeholder name from a curly braced block.
///
/// If the block contains a comma `,` then it cannot be a placeholder - and is probably a nest ICU
/// instead.
///
/// [text] the whole string that is being parsed.
/// [start] the index of the character in the [text] string where this placeholder may start.
/// Returns the placeholder name or `null` if it is not a placeholder.
String? _tryParsePlaceholder(String text, int start) {
  for (var i = start; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x2c /* , */) {
      break;
    }
    if (c == 0x7d /* } */) {
      return text.substring(start, i);
    }
  }
  return null;
}
