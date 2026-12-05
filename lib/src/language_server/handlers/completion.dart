// textDocument/completion and completionItem/resolve.
//
// Like the Angular server, documentation is computed with the list but sent
// lazily: when the client can resolve `documentation`, the list omits it
// (keeping large element/attribute lists small on the wire) and
// completionItem/resolve fills it in from a cache of the last result.
import '../../language_service/api.dart';
import '../protocol.dart';
import 'utils.dart';

class _CompletionResult {
  _CompletionResult(this.id, this.uri, this.position, this.items);

  final int id;
  final String uri;
  final LsPosition position;
  final List<LsCompletionItem> items;
}

/// Client command that applies a `WorkspaceEdit` passed as its argument
/// (see editors/vscode/src/commands.ts).
const applyCompletionEditsCommand = 'ngx.applyCompletionCodeAction';

class CompletionHandler {
  CompletionHandler(this.ctx);

  final HandlerContext ctx;
  _CompletionResult? _last;
  int _nextId = 0;

  bool get _snippets =>
      ctx.options.snippetCompletions &&
      ctx.clientSupports(['textDocument', 'completion', 'completionItem', 'snippetSupport']);

  bool get _deferDocumentation {
    final props = capability(
        ctx.clientCapabilities, ['textDocument', 'completion', 'completionItem', 'resolveSupport', 'properties']);
    return props is List<Object?> && props.contains('documentation');
  }

  bool get _markdown {
    final formats =
        capability(ctx.clientCapabilities, ['textDocument', 'completion', 'completionItem', 'documentationFormat']);
    return formats is! List<Object?> || formats.contains('markdown');
  }

  Object? onCompletion(Object? params) {
    final pc = getPositionContext(ctx, params);
    if (pc == null) return null;
    final (doc, position) = pc;
    final items = doc.service.getCompletions(doc.path, position);
    final result = _last = _CompletionResult(_nextId++, doc.uri, position, items);
    final snippets = _snippets;
    final defer = _deferDocumentation;
    return {
      'isIncomplete': false,
      'items': [
        for (var i = 0; i < items.length; i++)
          _itemToJson(items[i], doc.path, snippets: snippets, includeDocumentation: !defer, data: {
            'uri': doc.uri,
            'position': positionToJson(position),
            'resultId': result.id,
            'index': i,
          }),
      ],
    };
  }

  Object? onCompletionResolve(Object? params) {
    final item = asMap(params, 'completion item');
    final data = asMapOrNull(item['data']);
    if (data == null) return item;
    final label = item['label'];
    LsCompletionItem? source;
    final last = _last;
    final index = data['index'];
    if (last != null && data['resultId'] == last.id && index is int && index >= 0 && index < last.items.length) {
      source = last.items[index];
    }
    if (source == null || source.label != label) {
      // Stale or foreign item: recompute at the recorded position.
      final uri = data['uri'];
      if (uri is! String) return item;
      final doc = getDocumentContext(ctx, uri);
      if (doc == null) return item;
      final position = doc.normalize(positionFromJson(data['position']));
      for (final candidate in doc.service.getCompletions(doc.path, position)) {
        if (candidate.label == label) {
          source = candidate;
          break;
        }
      }
    }
    if (source == null) return item;
    return {
      ...item,
      if (source.detail != null) 'detail': source.detail,
      if (source.documentation != null) 'documentation': _documentation(source.documentation!),
    };
  }

  Object _documentation(String text) => _markdown ? {'kind': 'markdown', 'value': text} : text;

  Map<String, Object?> _itemToJson(
    LsCompletionItem item,
    String path, {
    required bool snippets,
    required bool includeDocumentation,
    required Map<String, Object?> data,
  }) {
    var text = item.insertText;
    var isSnippet = item.insertTextIsSnippet && text != null;
    if (isSnippet && !snippets) {
      text = snippetToPlainText(text);
      isSnippet = false;
    }
    final range = item.replacementRange;
    // LSP `additionalTextEdits` may only touch the completed document; edits
    // elsewhere (e.g. the component's `imports:` for an external template)
    // run through a client command, like Angular's applyCompletionCodeAction.
    final local = [for (final e in item.additionalEdits) if (e.path == path) e];
    final remote = [for (final e in item.additionalEdits) if (e.path != path) e];
    return {
      'label': item.label,
      'kind': completionKindToLsp(item.kind),
      if (item.detail != null) 'detail': item.detail,
      if (includeDocumentation && item.documentation != null) 'documentation': _documentation(item.documentation!),
      if (item.sortText != null) 'sortText': item.sortText,
      if (range != null)
        'textEdit': {'range': rangeToJson(range), 'newText': text ?? item.label}
      else if (text != null)
        'insertText': text,
      if (isSnippet) 'insertTextFormat': 2,
      if (local.isNotEmpty)
        'additionalTextEdits': [
          for (final e in local) {'range': rangeToJson(e.range), 'newText': e.newText},
        ],
      if (remote.isNotEmpty)
        'command': {
          'title': 'Apply completion edits',
          'command': applyCompletionEditsCommand,
          'arguments': [ctx.workspaceEditToJson(remote)],
        },
      'data': data,
    };
  }
}

/// Renders an LSP snippet as the text it inserts with default values:
/// `$1`/`$0` vanish, `${1:x}` becomes `x`, `${1|a,b|}` becomes `a`.
String snippetToPlainText(String snippet) {
  final out = StringBuffer();

  bool isDigit(int c) => c >= 0x30 && c <= 0x39;

  // Parses until [terminator] (or the end); returns the index after it.
  int parse(int start, int? terminator, StringBuffer sink) {
    var j = start;
    while (j < snippet.length) {
      final c = snippet.codeUnitAt(j);
      if (terminator != null && c == terminator) return j + 1;
      if (c == 0x5C /* \ */ && j + 1 < snippet.length) {
        final next = snippet[j + 1];
        if (next == r'$' || next == '}' || next == r'\' || next == ',' || next == '|') {
          sink.write(next);
          j += 2;
          continue;
        }
      }
      if (c == 0x24 /* $ */ && j + 1 < snippet.length) {
        final next = snippet.codeUnitAt(j + 1);
        if (isDigit(next)) {
          j += 2;
          while (j < snippet.length && isDigit(snippet.codeUnitAt(j))) {
            j++;
          }
          continue;
        }
        if (next == 0x7B /* { */) {
          var k = j + 2;
          while (k < snippet.length && isDigit(snippet.codeUnitAt(k))) {
            k++;
          }
          if (k > j + 2 && k < snippet.length) {
            final marker = snippet.codeUnitAt(k);
            if (marker == 0x7D /* } */) {
              j = k + 1;
              continue;
            }
            if (marker == 0x3A /* : */) {
              j = parse(k + 1, 0x7D, sink);
              continue;
            }
            if (marker == 0x7C /* | */) {
              final end = snippet.indexOf('|}', k + 1);
              if (end > 0) {
                sink.write(snippet.substring(k + 1, end).split(',').first);
                j = end + 2;
                continue;
              }
            }
          }
        }
      }
      sink.writeCharCode(c);
      j++;
    }
    return j;
  }

  parse(0, null, out);
  return out.toString();
}
