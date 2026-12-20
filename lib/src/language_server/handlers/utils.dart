// Shared plumbing for request handlers: resolving a request's document to its
// project/language service, and converting API results to LSP JSON.
import '../../language_service/api.dart';
import '../dart_analysis.dart';
import '../logger.dart';
import '../options.dart';
import '../project_manager.dart';
import '../protocol.dart';
import '../text_document.dart';
import '../uri.dart';

/// Everything a handler needs from the server.
class HandlerContext {
  HandlerContext({
    required this.documents,
    required this.projects,
    required this.logger,
    required this.options,
    Map<String, Object?>? clientCapabilities,
    void Function(String message)? showWarning,
    this.dartDefinitionsFor,
  })  : clientCapabilities = clientCapabilities ?? const {},
        showWarning = showWarning ?? logger.warn;

  /// Shows a message to the user (`window/showMessage`).
  final void Function(String message) showWarning;

  /// The Dart analysis server of a project; null without a Dart SDK.
  final DartDefinitions? Function(Project project)? dartDefinitionsFor;

  /// The [possible] usages that are of the member, and those that may be.
  Future<({List<LsLocation> confirmed, List<LsLocation> unknown})> resolveUsages(
      Project project, LsPossibleUsages possible, Duration timeout) async {
    final dart = dartDefinitionsFor?.call(project);
    if (dart == null) return (confirmed: const <LsLocation>[], unknown: possible.usages);
    final declarations = {for (final d in possible.declarations) (realPath(d.path), d.range.start)};
    final found = await dart.definitionsOf(possible.usages, timeout);
    final confirmed = <LsLocation>[], unknown = <LsLocation>[];
    for (final (i, usage) in possible.usages.indexed) {
      final definitions = found[i];
      if (definitions == null) {
        unknown.add(usage);
      } else if (definitions.any((d) => declarations.contains((d.path, d.range.start)))) {
        confirmed.add(usage);
      }
    }
    return (confirmed: confirmed, unknown: unknown);
  }

  final DocumentStore documents;
  final ProjectManager projects;
  final ServerLogger logger;
  LanguageServerOptions options;
  Map<String, Object?> clientCapabilities;

  bool clientSupports(List<String> path) => capabilityFlag(clientCapabilities, path);

  /// `{uri, range}` for an API location.
  Map<String, Object?> locationToJson(LsLocation location) =>
      {'uri': documents.uriForPath(location.path), 'range': rangeToJson(location.range)};

  /// A `WorkspaceEdit` for [edits], using `documentChanges` (with the versions
  /// of open documents) when the client supports it. Duplicate edits, which a
  /// language service may report when a location is reached twice, are
  /// dropped.
  Map<String, Object?> workspaceEditToJson(List<LsTextEdit> edits) {
    final byPath = <String, List<LsTextEdit>>{};
    for (final edit in edits) {
      final list = byPath.putIfAbsent(edit.path, () => []);
      if (list.any((e) => rangesEqual(e.range, edit.range) && e.newText == edit.newText)) continue;
      list.add(edit);
    }
    List<Map<String, Object?>> textEdits(List<LsTextEdit> list) => [
          for (final e in list) {'range': rangeToJson(e.range), 'newText': e.newText},
        ];
    if (clientSupports(['workspace', 'workspaceEdit', 'documentChanges'])) {
      return {
        'documentChanges': [
          for (final entry in byPath.entries)
            {
              'textDocument': {
                'uri': documents.uriForPath(entry.key),
                'version': documents.byPath(entry.key)?.version,
              },
              'edits': textEdits(entry.value),
            },
        ],
      };
    }
    return {
      'changes': {for (final entry in byPath.entries) documents.uriForPath(entry.key): textEdits(entry.value)},
    };
  }
}

/// The resolved target of a text document request.
class DocumentContext {
  DocumentContext(this.uri, this.path, this.project, this.document);

  final String uri;
  final String path;
  final Project project;

  /// The open document, if the client has it open.
  final TextDocument? document;

  NgxLanguageService get service => project.service;

  /// Clamps [position] into the open document (LSP allows characters past the
  /// end of a line; the language service gets an exact position).
  LsPosition normalize(LsPosition position) {
    final doc = document;
    if (doc == null) return position;
    final p = doc.normalize(position.line, position.character);
    if (p.line == position.line && p.character == position.character) return position;
    return makePosition(p.line, p.character);
  }
}

/// Resolves [uri] to its project. Null for non-`file:` URIs and for files
/// outside ngx packages (handlers then answer with an empty result).
DocumentContext? getDocumentContext(HandlerContext ctx, String uri) {
  final path = uriToPath(uri);
  if (path == null) return null;
  final project = ctx.projects.projectFor(path);
  if (project == null) {
    ctx.logger.verbose('No ngx project for $path');
    return null;
  }
  return DocumentContext(uri, path, project, ctx.documents[uri]);
}

/// `getDocumentContext` + `params.position` for position requests.
(DocumentContext, LsPosition)? getPositionContext(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final position = positionFromJson(asMap(params, 'params')['position']);
  return (doc, doc.normalize(position));
}
