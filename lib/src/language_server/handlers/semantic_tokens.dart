// textDocument/semanticTokens/full.
//
// The legend has to be announced in `initialize`, before any language service
// exists, while the API reports token types/modifiers per call. The server
// therefore announces the standard LSP legend and re-encodes each result into
// it (a pass-through when the service already uses that legend).
import '../protocol.dart';
import 'utils.dart';

/// The LSP 3.17 predefined token types, in legend order.
const semanticTokenTypes = [
  'namespace',
  'type',
  'class',
  'enum',
  'interface',
  'struct',
  'typeParameter',
  'parameter',
  'variable',
  'property',
  'enumMember',
  'event',
  'function',
  'method',
  'macro',
  'keyword',
  'modifier',
  'comment',
  'string',
  'number',
  'regexp',
  'operator',
  'decorator',
];

/// The LSP 3.17 predefined token modifiers and the `local` of TypeScript's
/// legend, in legend order.
const semanticTokenModifiers = [
  'declaration',
  'definition',
  'readonly',
  'static',
  'deprecated',
  'abstract',
  'async',
  'modification',
  'documentation',
  'defaultLibrary',
  'local',
];

final _typeIndex = {
  for (var i = 0; i < semanticTokenTypes.length; i++) semanticTokenTypes[i]: i,
  // TypeScript's name of a method, which the language service uses too.
  'member': semanticTokenTypes.indexOf('method'),
};
final _modifierIndex = {for (var i = 0; i < semanticTokenModifiers.length; i++) semanticTokenModifiers[i]: i};

class SemanticTokensHandler {
  SemanticTokensHandler(this.ctx);

  final HandlerContext ctx;
  final _reportedUnknown = <String>{};

  Object? onSemanticTokensFull(Object? params) {
    final doc = getDocumentContext(ctx, textDocumentUri(params));
    if (doc == null) return null;
    final tokens = doc.service.getSemanticTokens(doc.path);
    return {'data': remap(tokens.data, tokens.tokenTypes, tokens.tokenModifiers)};
  }

  /// Re-encodes [data] (encoded with [types]/[modifiers]) into the server
  /// legend. Tokens of a type outside the legend are dropped (and logged once).
  List<int> remap(List<int> data, List<String> types, List<String> modifiers) {
    if (_isPrefix(types, semanticTokenTypes) && _isPrefix(modifiers, semanticTokenModifiers)) return data;
    final typeMap = [
      for (final t in types) _typeIndex[t] ?? _unknown('token type', t),
    ];
    final modifierMap = [
      for (final m in modifiers) _modifierIndex[m] ?? _unknown('token modifier', m),
    ];
    final out = <int>[];
    var line = 0, character = 0;
    var lastLine = 0, lastCharacter = 0;
    for (var i = 0; i + 4 < data.length; i += 5) {
      final deltaLine = data[i];
      line += deltaLine;
      character = deltaLine == 0 ? character + data[i + 1] : data[i + 1];
      final type = data[i + 3];
      final mapped = type >= 0 && type < typeMap.length ? typeMap[type] : -1;
      if (mapped < 0) continue;
      var bits = 0;
      var source = data[i + 4];
      for (var m = 0; source != 0 && m < modifierMap.length; m++, source >>= 1) {
        if (source & 1 != 0 && modifierMap[m] >= 0) bits |= 1 << modifierMap[m];
      }
      out
        ..add(line - lastLine)
        ..add(line == lastLine ? character - lastCharacter : character)
        ..add(data[i + 2])
        ..add(mapped)
        ..add(bits);
      lastLine = line;
      lastCharacter = character;
    }
    return out;
  }

  int _unknown(String what, String name) {
    if (_reportedUnknown.add('$what:$name')) {
      ctx.logger.warn('Semantic $what "$name" is not in the LSP legend; dropping those tokens.');
    }
    return -1;
  }

  static bool _isPrefix(List<String> a, List<String> legend) {
    if (a.length > legend.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != legend[i]) return false;
    }
    return true;
  }
}
