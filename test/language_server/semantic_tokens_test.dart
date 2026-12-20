// The legend that the server announces covers what the language service uses.
import 'package:ngx_next/src/language_server/handlers/semantic_tokens.dart';
import 'package:ngx_next/src/language_server/handlers/utils.dart';
import 'package:ngx_next/src/language_service/semantic_tokens.dart' as service;
import 'package:test/fake.dart';
import 'package:test/test.dart';

void main() {
  test('every kind of token of the language service reaches the editor', () {
    // Any use of the context is the warning of a dropped kind.
    final handler = SemanticTokensHandler(_NoContext());
    final types = service.semanticTokenTypes;
    final modifiers = service.semanticTokenModifiers;
    // One token of each type by line, with every modifier.
    final every = (1 << modifiers.length) - 1;
    final data = [
      for (var i = 0; i < types.length; i++) ...[1, 0, 1, i, every],
    ];
    final mapped = handler.remap(data, types, modifiers);
    expect([for (var i = 3; i < mapped.length; i += 5) semanticTokenTypes[mapped[i]]],
        [for (final t in types) t == 'member' ? 'method' : t]);
    for (var i = 4; i < mapped.length; i += 5) {
      expect([
        for (var m = 0; m < semanticTokenModifiers.length; m++)
          if (mapped[i] & 1 << m != 0) semanticTokenModifiers[m],
      ], unorderedEquals(modifiers));
    }
  });
}

class _NoContext extends Fake implements HandlerContext {}
