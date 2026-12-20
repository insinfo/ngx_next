// Public contract of the ngx template language service.
//
// Port of the API surface of angular/packages/language-service (api.ts and
// the `ts.LanguageService` methods it overrides), expressed with LSP-shaped
// value types so an LSP server can forward the results directly:
//
// * positions are 0-based lines and UTF-16 code unit columns (Dart strings
//   are UTF-16, so columns are plain string indices within a line);
// * paths are absolute file system paths.
//
// Templates may be inline (`template: '''...'''` in a `@Component` of a
// `.dart` file) or external (`templateUrl:` `.html` files). Every location
// reported for an inline template is mapped back to the exact offsets of the
// Dart source (escape sequences, raw strings, triple quotes and adjacent
// string literals included).
library;

import 'language_service.dart' show NgxLanguageServiceImpl;

/// A position in a text document (LSP `Position`).
class LsPosition implements Comparable<LsPosition> {
  const LsPosition(this.line, this.character);

  /// 0-based line.
  final int line;

  /// 0-based UTF-16 code unit offset within the line.
  final int character;

  @override
  int compareTo(LsPosition other) => line != other.line ? line - other.line : character - other.character;

  @override
  bool operator ==(Object other) => other is LsPosition && other.line == line && other.character == character;

  @override
  int get hashCode => Object.hash(line, character);

  @override
  String toString() => '$line:$character';
}

/// A range in a text document (LSP `Range`, end exclusive).
class LsRange {
  const LsRange(this.start, this.end);

  final LsPosition start;
  final LsPosition end;

  bool contains(LsPosition p) => start.compareTo(p) <= 0 && p.compareTo(end) <= 0;

  @override
  bool operator ==(Object other) => other is LsRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '[$start-$end]';
}

/// A range in a file (LSP `Location`).
class LsLocation {
  const LsLocation(this.path, this.range);

  final String path;
  final LsRange range;

  @override
  bool operator ==(Object other) => other is LsLocation && other.path == path && other.range == range;

  @override
  int get hashCode => Object.hash(path, range);

  @override
  String toString() => '$path$range';
}

/// The places that may name a member of a class: `x.member`, whose `x` only
/// the Dart analyzer knows the type of.
class LsPossibleUsages {
  const LsPossibleUsages(this.name, this.declarations, this.usages);

  /// The name of the member.
  final String name;

  /// Its declarations, with those overriding or overridden by it.
  final List<LsLocation> declarations;
  final List<LsLocation> usages;
}

enum LsSeverity { error, warning, information, hint }

class LsDiagnostic {
  const LsDiagnostic(this.range, this.severity, this.code, this.message);

  final LsRange range;
  final LsSeverity severity;

  /// Angular-style code (`NG8001`, `NG8002`, ...) or an ngx code (`NGX...`).
  final String code;
  final String message;

  @override
  String toString() => '${severity.name} $code $range: $message';
}

/// A completion item. [kind] is one of `property`, `method`, `element`,
/// `attribute`, `directive`, `pipe`, `keyword`, `variable`, `block`,
/// `reference`.
class LsCompletionItem {
  const LsCompletionItem({
    required this.label,
    required this.kind,
    this.detail,
    this.documentation,
    this.insertText,
    this.insertTextIsSnippet = false,
    this.replacementRange,
    this.sortText,
    this.additionalEdits = const [],
  });

  final String label;
  final String kind;
  final String? detail;

  /// Markdown documentation.
  final String? documentation;

  /// Text to insert (defaults to [label]).
  final String? insertText;

  /// Whether [insertText] is an LSP snippet (`$1`, `${1:name}`).
  final bool insertTextIsSnippet;

  /// The range replaced by the completion (null: the word at the cursor).
  final LsRange? replacementRange;
  final String? sortText;

  /// Extra edits applied when the item is accepted (e.g. adding an
  /// out-of-scope directive to the component's `imports:` and the Dart
  /// `import` directive), like Angular's completion code actions.
  final List<LsTextEdit> additionalEdits;

  @override
  String toString() => '$kind:$label';
}

/// Hover contents (Angular's quick info) as markdown.
class LsHover {
  const LsHover(this.markdown, this.range);

  final String markdown;
  final LsRange range;

  @override
  String toString() => 'LsHover($range, $markdown)';
}

class LsTextEdit {
  const LsTextEdit(this.path, this.range, this.newText);

  final String path;
  final LsRange range;
  final String newText;

  @override
  bool operator ==(Object other) =>
      other is LsTextEdit && other.path == path && other.range == range && other.newText == newText;

  @override
  int get hashCode => Object.hash(path, range, newText);

  @override
  String toString() => 'LsTextEdit($path$range, ${newText.replaceAll('\n', r'\n')})';
}

/// The edits of the usages of a member that only the Dart analyzer knows.
abstract interface class LsUsageEdits {
  LsPossibleUsages? get possible;

  /// The edits of the [usages] that are of the member, or null when one of
  /// them cannot be edited.
  List<LsTextEdit>? edits(List<LsLocation> usages);
}

/// A code action. [kind] follows LSP (`quickfix`, `refactor.rewrite`, ...).
class LsCodeAction {
  const LsCodeAction(this.title, this.kind, this.edits, {this.otherUsages});

  final String title;
  final String kind;
  final List<LsTextEdit> edits;

  /// The edits of the Dart code outside of the classes having the member the
  /// action changes; null for an action that changes none.
  final LsUsageEdits? otherUsages;

  @override
  String toString() => 'LsCodeAction($kind: $title, $edits)';
}

/// The ngx template language service.
///
/// One instance serves one Dart package (the directory holding
/// `pubspec.yaml` and `.dart_tool/package_config.json`). All methods are
/// synchronous and incremental: libraries are scanned lazily and only the
/// files reported as changed are rescanned.
abstract class NgxLanguageService {
  /// Creates the service for the package at (or above) [packageRoot].
  factory NgxLanguageService(String packageRoot) = NgxLanguageServiceImpl;

  /// Registers an editor buffer; its contents win over the file on disk.
  void openFile(String path, String text);
  void updateFile(String path, String text);
  void closeFile(String path);
  void fileChangedOnDisk(String path);

  /// `.dart` files declaring `@Component`/`@Directive`/`@Pipe`, and `.html`
  /// files used as a `templateUrl`.
  bool isAngularFile(String path);

  List<LsDiagnostic> getDiagnostics(String path);
  List<LsCompletionItem> getCompletions(String path, LsPosition pos);
  LsHover? getQuickInfo(String path, LsPosition pos);
  List<LsLocation> getDefinition(String path, LsPosition pos);
  List<LsLocation> getTypeDefinition(String path, LsPosition pos);
  List<LsLocation> getReferences(String path, LsPosition pos);
  ({LsRange range, String placeholder})? prepareRename(String path, LsPosition pos);
  List<LsTextEdit> rename(String path, LsPosition pos, String newName);

  /// The Dart code outside of the classes having the member at [pos] that may
  /// name it, which [getReferences] does not list and [rename] does not edit.
  /// Null when there is no member at [pos], or no such code.
  LsPossibleUsages? possibleUsages(String path, LsPosition pos);
  List<LsCodeAction> getCodeActions(String path, LsRange range, List<String> diagnosticCodes);

  /// Outlining spans (blocks and multi-line elements).
  List<LsRange> getFoldingRanges(String path);

  /// Semantic tokens of templates, LSP-encoded (relative 5-tuples).
  ({List<int> data, List<String> tokenTypes, List<String> tokenModifiers}) getSemanticTokens(String path);

  /// Open/close tag name pair under the cursor.
  List<LsRange> getLinkedEditingRanges(String path, LsPosition pos);
  List<({LsPosition position, String label})> getInlayHints(String path, LsRange range);

  /// Template symbols. `children` holds records of the same shape.
  List<({String name, String kind, LsRange range, List<Object> children})> getDocumentSymbols(String path);
  ({String label, List<String> parameters, int activeParameter})? getSignatureHelp(String path, LsPosition pos);

  /// Nested selection ranges from innermost to outermost.
  List<LsRange> getSelectionRanges(String path, LsPosition pos);

  /// Components (class name locations) using [templatePath] as templateUrl.
  List<LsLocation> getComponentLocationsForTemplate(String templatePath);

  /// The template (inline literal or templateUrl file) of the component
  /// declared at [pos].
  LsLocation? getTemplateLocationForComponent(String path, LsPosition pos);
}
