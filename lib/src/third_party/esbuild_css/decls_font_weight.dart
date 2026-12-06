// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_font_weight.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension FontWeightParser on Parser {
  Token mangleFontWeight(Token token) {
    if (token.kind != T.ident) return token;

    switch (token.text.toLowerCase()) {
      case 'normal':
        return token.copyWith(text: '400', kind: T.number);
      case 'bold':
        return token.copyWith(text: '700', kind: T.number);
    }

    return token;
  }
}
