// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_animation.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension AnimationParser on Parser {
  /// Scans for animation names in the "animation" shorthand property.
  void processAnimationShorthand(List<Token> tokens) {
    var timingFunction = false;
    var iterationCount = false;
    var direction = false;
    var fillMode = false;
    var playState = false;
    var name = false;

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      switch (t.kind) {
        case T.comma:
          // Reset the flags when we encounter a comma.
          timingFunction = false;
          iterationCount = false;
          direction = false;
          fillMode = false;
          playState = false;
          name = false;

        case T.number:
          if (!iterationCount) {
            iterationCount = true;
            continue;
          }

        case T.ident:
          if (!timingFunction) {
            switch (t.text.toLowerCase()) {
              case 'linear' ||
                    'ease' ||
                    'ease-in' ||
                    'ease-out' ||
                    'ease-in-out' ||
                    'step-start' ||
                    'step-end':
                timingFunction = true;
                continue;
            }
          }

          if (!iterationCount && t.text.toLowerCase() == 'infinite') {
            iterationCount = true;
            continue;
          }

          if (!direction) {
            switch (t.text.toLowerCase()) {
              case 'normal' || 'reverse' || 'alternate' || 'alternate-reverse':
                direction = true;
                continue;
            }
          }

          if (!fillMode) {
            switch (t.text.toLowerCase()) {
              case 'none' || 'forwards' || 'backwards' || 'both':
                fillMode = true;
                continue;
            }
          }

          if (!playState) {
            switch (t.text.toLowerCase()) {
              case 'running' || 'paused':
                playState = true;
                continue;
            }
          }

          if (!name) {
            handleSingleAnimationName(tokens, i);
            name = true;
            continue;
          }

        case T.string:
          if (!name) {
            handleSingleAnimationName(tokens, i);
            name = true;
            continue;
          }
      }
    }
  }

  void processAnimationName(List<Token> tokens) {
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t.kind == T.ident || t.kind == T.string) {
        handleSingleAnimationName(tokens, i);
      }
    }
  }

  void handleSingleAnimationName(List<Token> tokens, int i) {
    final token = tokens[i];

    // Do not transform CSS keywords into symbols because they have special
    // meaning in declarations ("animation-name: none" clears the animation
    // name). Strings containing CSS keywords are not transformed into global
    // symbols either, because those would print as keywords. (Local symbols,
    // which are always renamed, are not supported: no CSS modules.)
    if ((token.kind == T.ident || token.kind == T.string) &&
        isInvalidAnimationName(token.text)) {
      return;
    }

    tokens[i] = token.copyWith(
        kind: T.symbol, payloadIndex: symbolForName(token.loc, token.text).ref);
  }
}

bool isInvalidAnimationName(String text) {
  final lower = text.toLowerCase();
  return lower == 'none' || cssWideAndReservedKeywords.contains(lower);
}
