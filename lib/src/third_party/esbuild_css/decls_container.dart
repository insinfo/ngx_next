// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_container.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension ContainerParser on Parser {
  /// Scans for container names in the "container" shorthand property.
  void processContainerShorthand(List<Token> tokens) {
    // Validate the syntax.
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t.kind == T.ident) continue;
      if (t.kind == T.delimSlash &&
          i + 2 == tokens.length &&
          tokens[i + 1].kind == T.ident) {
        break;
      }
      return;
    }

    // Convert any local names.
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i].kind != T.ident) break;
      handleSingleContainerName(tokens, i);
    }
  }

  void processContainerName(List<Token> tokens) {
    // Validate the syntax.
    for (final t in tokens) {
      if (t.kind != T.ident) return;
    }

    // Convert any local names.
    for (var i = 0; i < tokens.length; i++) {
      handleSingleContainerName(tokens, i);
    }
  }

  void handleSingleContainerName(List<Token> tokens, int i) {
    final token = tokens[i];
    final lower = token.text.toLowerCase();
    if (lower == 'none' || cssWideAndReservedKeywords.contains(lower)) return;

    tokens[i] = token.copyWith(
        kind: T.symbol, payloadIndex: symbolForName(token.loc, token.text).ref);
  }
}
