// Debounced push diagnostics (textDocument/publishDiagnostics).
//
// Same policy as the Angular server's triggerDiagnostics/sendPendingDiagnostics:
// a change only (re)starts a timer; when the user stops typing for `delay`,
// diagnostics are computed one file at a time, most recently used first,
// yielding to the event loop between files so that requests stay responsive.
// A new change during a run stops it; the unprocessed files are carried over
// into the next run.
import 'dart:async';
import 'dart:collection';

import '../language_service/api.dart';
import 'logger.dart';
import 'project_manager.dart';
import 'protocol.dart';
import 'text_document.dart';

typedef PublishDiagnostics = void Function(String uri, int? version, List<Map<String, Object?>> diagnostics);

class DiagnosticPublisher {
  DiagnosticPublisher({
    required this.publish,
    required this.documents,
    required this.projects,
    required this.logger,
    required this.delay,
    required this.suppressedCodes,
  });

  final PublishDiagnostics publish;
  final DocumentStore documents;
  final ProjectManager projects;
  final ServerLogger logger;
  Duration delay;
  Set<String> suppressedCodes;

  final _pending = LinkedHashSet<String>();

  /// URIs whose last published set was non-empty.
  final _withDiagnostics = <String>{};
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  /// Schedules diagnostics for [uris] (in priority order) after the debounce
  /// delay, restarting the delay.
  void schedule(Iterable<String> uris) {
    if (_disposed) return;
    final previous = _pending.toList();
    _pending
      ..clear()
      ..addAll(uris)
      ..addAll(previous);
    _generation++;
    _timer?.cancel();
    _timer = Timer(delay, _run);
  }

  /// Clears the diagnostics of [uri] on the client (closed documents).
  void clear(String uri) {
    _pending.remove(uri);
    _withDiagnostics.remove(uri);
    if (!_disposed) publish(uri, null, const []);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _pending.clear();
  }

  Future<void> _run() async {
    _timer = null;
    final generation = _generation;
    final uris = _pending.toList();
    _pending.clear();
    for (var i = 0; i < uris.length; i++) {
      if (_disposed) return;
      _publishOne(uris[i]);
      if (i + 1 < uris.length) {
        // Let pending I/O (requests, edits) run before the next file.
        await Future<void>.delayed(Duration.zero);
        if (_generation != generation) {
          // A newer request is pending; hand it the files not yet checked.
          _pending.addAll(uris.skip(i + 1));
          return;
        }
      }
    }
  }

  void _publishOne(String uri) {
    final document = documents[uri];
    final path = document?.path;
    if (document == null || path == null) return;
    final project = projects.projectFor(path, create: false);
    List<LsDiagnostic> diagnostics;
    var isAngular = false;
    try {
      isAngular = project != null && project.service.isAngularFile(path);
      diagnostics = isAngular ? project.service.getDiagnostics(path) : const [];
    } catch (e, st) {
      logger.error('Computing diagnostics for $path failed: $e\n$st');
      return;
    }
    final json = [
      for (final d in diagnostics)
        if (!suppressedCodes.contains(d.code)) diagnosticToJson(d),
    ];
    // Files that are not ngx files get no (empty) report unless a previous
    // one has to be cleared.
    if (!isAngular && json.isEmpty && !_withDiagnostics.contains(uri)) return;
    if (json.isEmpty) {
      _withDiagnostics.remove(uri);
    } else {
      _withDiagnostics.add(uri);
    }
    publish(uri, document.version, json);
  }
}
