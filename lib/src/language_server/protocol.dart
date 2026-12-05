// Conversions between LSP JSON and the NgxLanguageService API types, plus
// strict accessors for request parameters (malformed params are answered with
// `InvalidParams` instead of crashing the handler).
import '../language_service/api.dart';
import 'json_rpc.dart';

// ---------------------------------------------------------------------------
// Parameter access
// ---------------------------------------------------------------------------

Never _invalid(String what) => throw ResponseError(ErrorCodes.invalidParams, 'Invalid params: $what');

Map<String, Object?> asMap(Object? value, String what) => value is Map<String, Object?> ? value : _invalid(what);

Map<String, Object?>? asMapOrNull(Object? value) => value is Map<String, Object?> ? value : null;

String asString(Object? value, String what) => value is String ? value : _invalid(what);

int asInt(Object? value, String what) => value is int ? value : _invalid(what);

List<Object?> asList(Object? value, String what) => value is List<Object?> ? value : _invalid(what);

/// `params.textDocument.uri`.
String textDocumentUri(Object? params) {
  final p = asMap(params, 'params');
  return asString(asMap(p['textDocument'], 'textDocument')['uri'], 'textDocument.uri');
}

/// Reads a nested capability flag, e.g. `cap(caps, ['textDocument', 'hover'])`.
Object? capability(Map<String, Object?> root, List<String> path) {
  Object? current = root;
  for (final key in path) {
    if (current is! Map<String, Object?>) return null;
    current = current[key];
  }
  return current;
}

bool capabilityFlag(Map<String, Object?> root, List<String> path) => capability(root, path) == true;

// ---------------------------------------------------------------------------
// Positions and ranges
// ---------------------------------------------------------------------------

LsPosition positionFromJson(Object? json) {
  final m = asMap(json, 'position');
  final line = asInt(m['line'], 'position.line');
  final character = asInt(m['character'], 'position.character');
  if (line < 0 || character < 0) _invalid('negative position');
  return LsPosition(line, character);
}

LsRange rangeFromJson(Object? json) {
  final m = asMap(json, 'range');
  return LsRange(positionFromJson(m['start']), positionFromJson(m['end']));
}

LsPosition makePosition(int line, int character) => LsPosition(line, character);

LsRange makeRange(LsPosition start, LsPosition end) => LsRange(start, end);

Map<String, Object?> positionToJson(LsPosition p) => {'line': p.line, 'character': p.character};

Map<String, Object?> rangeToJson(LsRange r) => {'start': positionToJson(r.start), 'end': positionToJson(r.end)};

/// Orders positions (line, then character).
int comparePositions(LsPosition a, LsPosition b) => a.line != b.line ? a.line - b.line : a.character - b.character;

/// Whether [outer] contains [inner] (inclusive).
bool rangeContains(LsRange outer, LsRange inner) =>
    comparePositions(outer.start, inner.start) <= 0 && comparePositions(inner.end, outer.end) <= 0;

bool rangesEqual(LsRange a, LsRange b) => comparePositions(a.start, b.start) == 0 && comparePositions(a.end, b.end) == 0;

// ---------------------------------------------------------------------------
// Diagnostics
// ---------------------------------------------------------------------------

int severityToLsp(LsSeverity severity) => switch (severity) {
      LsSeverity.error => 1,
      LsSeverity.warning => 2,
      LsSeverity.information => 3,
      LsSeverity.hint => 4,
    };

Map<String, Object?> diagnosticToJson(LsDiagnostic d) => {
      'range': rangeToJson(d.range),
      'severity': severityToLsp(d.severity),
      if (d.code.isNotEmpty) 'code': d.code,
      'source': 'ngx',
      'message': d.message,
    };

// ---------------------------------------------------------------------------
// Kinds
// ---------------------------------------------------------------------------

/// LSP `CompletionItemKind` for an API completion kind (same mapping as the
/// Angular server's ngCompletionKindToLspCompletionItemKind).
int completionKindToLsp(String kind) => switch (kind) {
      'property' || 'attribute' || 'htmlAttribute' || 'event' => 10, // Property
      'element' || 'directive' || 'component' || 'key' => 7, // Class
      'method' => 2, // Method
      'pipe' => 3, // Function
      'type' => 8, // Interface
      'variable' || 'reference' => 6, // Variable
      'keyword' || 'block' => 14, // Keyword
      'enumMember' => 20, // EnumMember
      _ => 1, // Text
    };

/// LSP `SymbolKind` for an API document symbol kind. Unknown kinds map to
/// Variable, like the Angular server's default.
int symbolKindToLsp(String kind) => switch (kind) {
      'file' => 1,
      'module' || 'library' => 2,
      'namespace' || 'template' => 3,
      'package' => 4,
      'class' || 'component' || 'directive' || 'pipe' || 'element' => 5,
      'method' => 6,
      'property' || 'input' || 'output' || 'attribute' || 'getter' || 'setter' => 7,
      'field' => 8,
      'constructor' => 9,
      'enum' => 10,
      'interface' || 'mixin' || 'extension' => 11,
      'function' => 12,
      'variable' || 'let' || 'reference' || 'parameter' => 13,
      'constant' => 14,
      'string' => 15,
      'number' => 16,
      'boolean' => 17,
      'array' => 18,
      'object' => 19,
      'key' => 20,
      'null' => 21,
      'enumMember' => 22,
      'struct' || 'block' => 23,
      'event' => 24,
      'operator' => 25,
      'typeParameter' => 26,
      _ => 13,
    };
