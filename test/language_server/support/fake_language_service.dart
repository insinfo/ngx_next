// A text-based stand-in for NgxLanguageService, so the LSP server can be
// tested independently of the template compiler. It answers from the open
// buffers (or the file on disk) with simple, predictable rules.
import 'dart:io';

import 'package:ngx_next/src/language_service/api.dart';

class FakeNgxLanguageService implements NgxLanguageService {
  FakeNgxLanguageService(this.packageRoot) {
    instances.add(this);
  }

  /// Every instance created (by the server's project manager).
  static final instances = <FakeNgxLanguageService>[];

  final String packageRoot;

  /// Calls received, e.g. `openFile /a/b.dart`, `getCompletions /a/b.dart 1:2`.
  final log = <String>[];
  final _buffers = <String, String>{};

  /// How long `getQuickInfo` blocks on the word `SLOW` (cancellation tests).
  static Duration slowHover = const Duration(milliseconds: 300);

  String text(String path) {
    final buffer = _buffers[path];
    if (buffer != null) return buffer;
    final file = File(path);
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  bool isOpen(String path) => _buffers.containsKey(path);

  // -- helpers ---------------------------------------------------------------

  static List<int> _lineStarts(String text) {
    final starts = [0];
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x0D) {
        if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A) i++;
        starts.add(i + 1);
      } else if (c == 0x0A) {
        starts.add(i + 1);
      }
    }
    return starts;
  }

  static LsPosition positionAt(String text, int offset) {
    final starts = _lineStarts(text);
    var line = 0;
    while (line + 1 < starts.length && starts[line + 1] <= offset) {
      line++;
    }
    return LsPosition(line, offset - starts[line]);
  }

  static int offsetAt(String text, LsPosition p) {
    final starts = _lineStarts(text);
    if (p.line >= starts.length) return text.length;
    return (starts[p.line] + p.character).clamp(0, text.length);
  }

  static LsRange rangeOf(String text, int start, int end) => LsRange(positionAt(text, start), positionAt(text, end));

  static final _word = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

  /// The identifier at [pos] and its offsets.
  (String, int, int)? wordAt(String text, LsPosition pos) {
    final offset = offsetAt(text, pos);
    for (final m in _word.allMatches(text)) {
      if (m.start <= offset && offset <= m.end) return (m[0]!, m.start, m.end);
      if (m.start > offset) break;
    }
    return null;
  }

  List<LsLocation> _occurrences(String path, String word) {
    final t = text(path);
    return [
      for (final m in RegExp('\\b${RegExp.escape(word)}\\b').allMatches(t))
        LsLocation(path, rangeOf(t, m.start, m.end)),
    ];
  }

  // -- NgxLanguageService ------------------------------------------------------

  @override
  void openFile(String path, String text) {
    // Exercises the server's guard against print() corrupting stdout.
    if (Platform.environment['NGX_FAKE_PRINT'] == '1') print('fake: openFile $path');
    log.add('openFile $path');
    _buffers[path] = text;
  }

  @override
  void updateFile(String path, String text) {
    log.add('updateFile $path');
    _buffers[path] = text;
  }

  @override
  void closeFile(String path) {
    log.add('closeFile $path');
    _buffers.remove(path);
  }

  @override
  void fileChangedOnDisk(String path) => log.add('fileChangedOnDisk $path');

  @override
  bool isAngularFile(String path) => path.endsWith('.html') || text(path).contains('@Component');

  @override
  List<LsDiagnostic> getDiagnostics(String path) {
    log.add('getDiagnostics $path');
    final t = text(path);
    return [
      for (final m in RegExp(r'unknownProp').allMatches(t))
        LsDiagnostic(rangeOf(t, m.start, m.end), LsSeverity.error, 'NG8002', "Can't bind to 'unknownProp'."),
      for (final m in RegExp(r'unusedThing').allMatches(t))
        LsDiagnostic(rangeOf(t, m.start, m.end), LsSeverity.warning, 'NG8103', 'Unused.'),
    ];
  }

  @override
  List<LsCompletionItem> getCompletions(String path, LsPosition pos) {
    log.add('getCompletions $path $pos');
    final other = path.endsWith('.html') ? path.replaceFirst(RegExp(r'\.html$'), '.dart') : '$path.other';
    return [
      const LsCompletionItem(label: 'title', kind: 'property', detail: 'String', documentation: 'The **title**.'),
      const LsCompletionItem(label: 'onClick', kind: 'method', detail: 'void onClick()'),
      const LsCompletionItem(
        label: '@if',
        kind: 'block',
        insertText: r'@if (${1:condition}) {$0}',
        insertTextIsSnippet: true,
      ),
      LsCompletionItem(
        label: 'x-card',
        kind: 'element',
        replacementRange: LsRange(pos, pos),
        sortText: '0',
        additionalEdits: [
          LsTextEdit(path, const LsRange(LsPosition(0, 0), LsPosition(0, 0)), '<!-- local -->'),
          LsTextEdit(other, const LsRange(LsPosition(0, 0), LsPosition(0, 0)), '// remote\n'),
        ],
      ),
    ];
  }

  @override
  LsHover? getQuickInfo(String path, LsPosition pos) {
    log.add('getQuickInfo $path $pos');
    final t = text(path);
    final w = wordAt(t, pos);
    if (w == null) return null;
    if (w.$1 == 'SLOW') sleep(slowHover);
    return LsHover('```dart\n${w.$1}\n```', rangeOf(t, w.$2, w.$3));
  }

  @override
  List<LsLocation> getDefinition(String path, LsPosition pos) {
    log.add('getDefinition $path $pos');
    final w = wordAt(text(path), pos);
    if (w == null) return const [];
    final all = _occurrences(path, w.$1);
    return all.isEmpty ? const [] : [all.first];
  }

  @override
  List<LsLocation> getTypeDefinition(String path, LsPosition pos) {
    log.add('getTypeDefinition $path $pos');
    final w = wordAt(text(path), pos);
    if (w == null) return const [];
    final types = _occurrences(path, 'String');
    return types.isEmpty ? const [] : [types.first];
  }

  @override
  List<LsLocation> getReferences(String path, LsPosition pos) {
    log.add('getReferences $path $pos');
    final w = wordAt(text(path), pos);
    return w == null ? const [] : _occurrences(path, w.$1);
  }

  @override
  ({LsRange range, String placeholder})? prepareRename(String path, LsPosition pos) {
    final t = text(path);
    final w = wordAt(t, pos);
    if (w == null || w.$1 == 'String') return null;
    return (range: rangeOf(t, w.$2, w.$3), placeholder: w.$1);
  }

  @override
  List<LsTextEdit> rename(String path, LsPosition pos, String newName) {
    log.add('rename $path $pos $newName');
    final w = wordAt(text(path), pos);
    if (w == null) return const [];
    return [
      for (final p in _buffers.keys)
        for (final l in _occurrences(p, w.$1)) LsTextEdit(l.path, l.range, newName),
      // A duplicate the server must drop.
      for (final l in _occurrences(path, w.$1).take(1)) LsTextEdit(l.path, l.range, newName),
    ];
  }

  /// What [possibleUsages] gives.
  List<LsLocation> otherUsages = const [];

  @override
  List<LsLocation> possibleUsages(String path, LsPosition pos) => otherUsages;

  @override
  List<LsCodeAction> getCodeActions(String path, LsRange range, List<String> diagnosticCodes) {
    log.add('getCodeActions $path $range ${diagnosticCodes.join(',')}');
    final t = text(path);
    final m = RegExp('unknownProp').firstMatch(t);
    return [
      if (diagnosticCodes.contains('NG8002') && m != null)
        LsCodeAction('Remove unknownProp', 'quickfix', [LsTextEdit(path, rangeOf(t, m.start, m.end), '')]),
      LsCodeAction('Extract to component', 'refactor.extract', const []),
    ];
  }

  @override
  List<LsRange> getFoldingRanges(String path) {
    final lines = _lineStarts(text(path)).length;
    return [
      LsRange(const LsPosition(0, 0), LsPosition(lines - 1, 0)),
      const LsRange(LsPosition(1, 0), LsPosition(1, 5)), // single line: dropped
    ];
  }

  /// Encoded with a non-standard legend so the server has to remap.
  @override
  ({List<int> data, List<String> tokenTypes, List<String> tokenModifiers}) getSemanticTokens(String path) => (
        data: const [0, 0, 3, 0, 1, 0, 4, 2, 1, 0, 1, 2, 5, 2, 3],
        tokenTypes: const ['property', 'customThing', 'variable'],
        tokenModifiers: const ['readonly', 'weird'],
      );

  @override
  List<LsRange> getLinkedEditingRanges(String path, LsPosition pos) {
    final t = text(path);
    final w = wordAt(t, pos);
    if (w == null || w.$1 != 'div') return const [];
    return [for (final l in _occurrences(path, 'div').take(2)) l.range];
  }

  @override
  List<({LsPosition position, String label})> getInlayHints(String path, LsRange range) => [
        (position: range.start, label: ': String'),
        (position: range.start, label: 'value:'),
      ];

  @override
  List<({String name, String kind, LsRange range, List<Object> children})> getDocumentSymbols(String path) => [
        (
          name: 'App',
          kind: 'component',
          range: const LsRange(LsPosition(0, 0), LsPosition(2, 0)),
          children: <Object>[
            (name: '@if', kind: 'block', range: const LsRange(LsPosition(1, 0), LsPosition(1, 4)), children: <Object>[]),
          ],
        ),
      ];

  @override
  ({String label, List<String> parameters, int activeParameter})? getSignatureHelp(String path, LsPosition pos) =>
      (label: 'format(num value, int digits)', parameters: ['num value', 'int digits'], activeParameter: 1);

  @override
  List<LsRange> getSelectionRanges(String path, LsPosition pos) {
    final t = text(path);
    final w = wordAt(t, pos);
    if (w == null) return const [];
    final lineRange = LsRange(LsPosition(pos.line, 0), LsPosition(pos.line, 1000));
    // Deliberately out of order.
    return [lineRange, rangeOf(t, w.$2, w.$3), LsRange(const LsPosition(0, 0), positionAt(t, t.length))];
  }

  @override
  List<LsLocation> getComponentLocationsForTemplate(String templatePath) {
    final component = templatePath.replaceFirst(RegExp(r'\.html$'), '.dart');
    if (!File(component).existsSync()) return const [];
    return [LsLocation(component, const LsRange(LsPosition(2, 6), LsPosition(2, 9)))];
  }

  @override
  LsLocation? getTemplateLocationForComponent(String path, LsPosition pos) {
    if (!path.endsWith('.dart')) return null;
    return LsLocation(
      path.replaceFirst(RegExp(r'\.dart$'), '.html'),
      const LsRange(LsPosition(0, 0), LsPosition(0, 0)),
    );
  }
}
