// Port of less.js `lib/less/tree/debug-info.js`. Apache License 2.0, see LICENSE.

// All modes of dumpLineNumbers are deprecated upstream: use source maps.

import '../contexts.dart';
import 'node.dart';

String _asComment(DebugInfo info) => '/* line ${info.lineNumber}, ${info.fileName} */\n';

final RegExp _protocol = RegExp(r'^[a-z]+:\/\/', caseSensitive: false);

String _asMediaQuery(DebugInfo info) {
  var filename = info.fileName ?? 'undefined';
  if (!_protocol.hasMatch(filename)) filename = 'file://$filename';
  final escaped = filename.replaceAllMapped(RegExp(r'[.:/\\]'), (m) => m[0] == r'\' ? r'\/' : '\\${m[0]}');
  return '@media -sass-debug-info{filename{font-family:$escaped}line{font-family:\\00003${info.lineNumber}}}\n';
}

/// The line of a node, in one of the formats of `dumpLineNumbers` (`comments`,
/// `mediaquery` or `all`).
String getDebugInfo(Context context, DebugInfo? info, [String lineSeparator = '']) {
  // Some nodes never receive a debugInfo during parsing (e.g. the implicit
  // ruleset of a nested @supports/@document), so there is no line to emit.
  if (context.dumpLineNumbers == null || context.compress || info == null) return '';
  return switch (context.dumpLineNumbers) {
    'comments' => _asComment(info),
    'mediaquery' => _asMediaQuery(info),
    'all' => _asComment(info) + lineSeparator + _asMediaQuery(info),
    _ => '',
  };
}
