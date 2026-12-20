// The ngx language server: LSP lifecycle, document synchronization, file
// watching and the wiring of every request to its handler. Port of the
// Angular language server (vscode-ng-language-service server.ts/session.ts)
// on top of NgxLanguageService.
import 'dart:async';
import 'dart:io';

import '../cli/watch_tree.dart';
import '../language_service/language_service.dart';
import '../language_service/types.dart' show SdkLibraries;
import 'dart_analysis.dart';
import 'diagnostic_publisher.dart';
import 'handlers/code_actions.dart';
import 'handlers/completion.dart';
import 'handlers/definitions.dart';
import 'handlers/hover.dart';
import 'handlers/inlay_hints.dart';
import 'handlers/rename.dart';
import 'handlers/semantic_tokens.dart';
import 'handlers/signature.dart';
import 'handlers/structure.dart';
import 'handlers/template_info.dart';
import 'handlers/utils.dart';
import 'json_rpc.dart';
import 'logger.dart';
import 'options.dart';
import 'project_manager.dart';
import 'protocol.dart';
import 'text_document.dart';
import 'uri.dart';

const languageServerName = 'ngx-language-server';
const languageServerVersion = '0.1.0-dev.1';

/// LSP `FileChangeType`.
abstract final class FileChangeType {
  static const created = 1;
  static const changed = 2;
  static const deleted = 3;
}

/// Files whose changes recreate the project of their package.
/// `.dart_tool/ngx/type_diagnostics.json`: the template type errors recorded
/// by `ngx serve` and `ngx check` (see `recordedTypeDiagnostics`).
bool _isTypeDiagnostics(String path) =>
    basename(path) == 'type_diagnostics.json' && basename(dirname(path)) == 'ngx';

/// Whether the directory [path] has no file this server watches: hidden ones,
/// and those of `.dart_tool` but `ngx` ([_isTypeDiagnostics]).
bool _isUnwatchedDirectory(String path) {
  final name = basename(path);
  final parent = dirname(path);
  if (basename(parent) == '.dart_tool') return name != 'ngx';
  if (basename(dirname(parent)) == '.dart_tool') return true;
  return name.startsWith('.') && name != '.dart_tool' || name == 'node_modules';
}

bool _isPackageConfiguration(String path) {
  final name = basename(path);
  if (name == 'pubspec.yaml') return true;
  return name == 'package_config.json' && basename(dirname(path)) == '.dart_tool';
}

/// Package root a configuration file belongs to.
String _configurationRoot(String path) =>
    basename(path) == 'pubspec.yaml' ? dirname(path) : dirname(dirname(path));

/// Extensions the language service cares about when they change on disk.
const _watchedExtensions = {'.dart', '.html', '.css', '.scss', '.sass', '.less'};

bool _isWatchedSource(String path) {
  final name = basename(path);
  final dot = name.lastIndexOf('.');
  return dot > 0 && _watchedExtensions.contains(name.substring(dot));
}

class NgxLanguageServer {
  NgxLanguageServer({
    required Stream<List<int>> input,
    required StreamSink<List<int>> output,
    LanguageServerOptions options = const LanguageServerOptions(),
    LanguageServiceFactory? serviceFactory,
    ServerLogger? logger,
    DartDefinitions? Function(Project project)? dartDefinitions,
  })  : _options = options,
        _createDartDefinitions = dartDefinitions,
        _logger = logger ??
            ServerLogger(logFile: options.logFile, verbosity: options.logVerbosity, toConsole: options.logToConsole) {
    connection = JsonRpcConnection(input, output, log: _logger.error);
    _logger.sendToClient = (type, message) =>
        connection.sendNotification('window/logMessage', {'type': type, 'message': message});
    _projects = ProjectManager(
      factory: serviceFactory ?? (root) => NgxLanguageServiceImpl(root, dartSdk: _options.dartSdk),
      logger: _logger,
      onLoadingStart: (_) => connection.sendNotification(NgxNotifications.projectLoadingStart),
      onLoadingFinish: (_) => connection.sendNotification(NgxNotifications.projectLoadingFinish),
    )
      ..onProjectCreated = _onProjectCreated
      ..onProjectDisposed = _onProjectDisposed;
    _ctx = HandlerContext(
      documents: _documents,
      projects: _projects,
      logger: _logger,
      options: _options,
      showWarning: (message) => connection.sendNotification('window/showMessage', {'type': 2, 'message': message}),
      dartDefinitionsFor: (project) => _dartDefinitions.putIfAbsent(project, () => _dartDefinitionsOf(project)),
    );
    _publisher = DiagnosticPublisher(
      publish: (uri, version, diagnostics) => connection.sendNotification('textDocument/publishDiagnostics', {
        'uri': uri,
        if (version != null) 'version': version,
        'diagnostics': diagnostics,
      }),
      documents: _documents,
      projects: _projects,
      logger: _logger,
      delay: _options.diagnosticsDelay,
      suppressedCodes: _options.suppressDiagnosticCodes,
    );
    _completion = CompletionHandler(_ctx);
    _semanticTokens = SemanticTokensHandler(_ctx);
    _registerHandlers();
  }

  late final JsonRpcConnection connection;
  LanguageServerOptions _options;
  final ServerLogger _logger;
  final _documents = DocumentStore();
  late final ProjectManager _projects;
  late final HandlerContext _ctx;
  late final DiagnosticPublisher _publisher;
  late final CompletionHandler _completion;
  late final SemanticTokensHandler _semanticTokens;

  /// Null to use the Dart analysis server.
  final DartDefinitions? Function(Project project)? _createDartDefinitions;
  final _dartDefinitions = <Project, DartDefinitions?>{};

  DartDefinitions? _dartDefinitionsOf(Project project) {
    if (_createDartDefinitions case final create?) return create(project);
    final server =
        DartAnalysisServer.forProject(project.root, sdk: _options.dartSdk, documents: _documents, logger: _logger);
    if (server == null) _logger.warn('No Dart SDK found: the Dart code of ${project.root} is not searched');
    return server;
  }

  /// The project each open document was opened in, by URI.
  final _documentProjects = <String, Project>{};
  final _serverWatchers = <String, StreamSubscription<FileSystemEvent>>{};
  final _exit = Completer<int>();
  bool _initializeReceived = false;
  bool _shutdownRequested = false;
  bool _serverSideWatching = false;
  String _trace = 'off';

  /// The `$/setTrace` value (`off`, `messages` or `verbose`).
  String get trace => _trace;

  /// Serves until `exit` (or until the input closes). Returns the process
  /// exit code: 0 after a clean `shutdown` + `exit`, 1 otherwise.
  Future<int> run() async {
    connection.listen();
    for (final warning in _options.warnings) {
      _logger.warn(warning);
    }
    unawaited(connection.done.then((_) => _finish(_shutdownRequested ? 0 : 1)));
    final code = await _exit.future;
    await _dispose();
    return code;
  }

  void _finish(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  Future<void> _dispose() async {
    _publisher.dispose();
    for (final watcher in _serverWatchers.values) {
      await watcher.cancel();
    }
    _serverWatchers.clear();
    await Future.wait([for (final dart in _dartDefinitions.values) if (dart != null) dart.dispose()]);
    await connection.close();
    _logger.close();
  }

  // -------------------------------------------------------------------------
  // Registration
  // -------------------------------------------------------------------------

  void _request(String method, Object? Function(Object? params) handler) {
    connection.onRequest(method, (params, token) {
      _checkCanServe(method);
      return handler(params);
    });
  }

  void _checkCanServe(String method) {
    if (!_initializeReceived) throw ResponseError(ErrorCodes.serverNotInitialized, 'Server not initialized');
    if (_shutdownRequested) throw ResponseError(ErrorCodes.invalidRequest, 'Server is shutting down; rejected $method');
  }

  void _notification(String method, void Function(Object? params) handler) {
    connection.onNotification(method, (params) {
      if (!_initializeReceived || _shutdownRequested) return;
      handler(params);
    });
  }

  void _registerHandlers() {
    connection
      ..onRequest('initialize', (params, _) => _onInitialize(params))
      ..onRequest('shutdown', (params, _) => _onShutdown())
      ..onNotification('exit', (_) => _finish(_shutdownRequested ? 0 : 1))
      ..fallbackRequestHandler = (params, _) {
        if (!_initializeReceived) throw ResponseError(ErrorCodes.serverNotInitialized, 'Server not initialized');
        throw ResponseError(ErrorCodes.methodNotFound, 'Unhandled method');
      };

    _notification('initialized', (_) => _onInitialized());
    _notification(r'$/setTrace', (p) {
      final value = asMapOrNull(p)?['value'];
      if (value is String) _trace = value;
    });
    _notification('textDocument/didOpen', _onDidOpen);
    _notification('textDocument/didChange', _onDidChange);
    _notification('textDocument/didClose', _onDidClose);
    _notification('textDocument/didSave', (_) {});
    _notification('workspace/didChangeWatchedFiles', _onDidChangeWatchedFiles);
    _notification('workspace/didChangeWorkspaceFolders', _onDidChangeWorkspaceFolders);
    _notification('workspace/didChangeConfiguration', (_) => _onDidChangeConfiguration());

    _request('textDocument/completion', _completion.onCompletion);
    _request('completionItem/resolve', _completion.onCompletionResolve);
    _request('textDocument/hover', (p) => onHover(_ctx, p));
    _request('textDocument/signatureHelp', (p) => onSignatureHelp(_ctx, p));
    _request('textDocument/definition', (p) => onDefinition(_ctx, p));
    _request('textDocument/typeDefinition', (p) => onTypeDefinition(_ctx, p));
    _request('textDocument/references', (p) => onReferences(_ctx, p));
    _request('textDocument/prepareRename', (p) => onPrepareRename(_ctx, p));
    _request('textDocument/rename', (p) => onRename(_ctx, p));
    _request('textDocument/codeAction', (p) => onCodeAction(_ctx, p));
    _request('codeAction/resolve', (p) => onCodeActionResolve(_ctx, p));
    _request('textDocument/codeLens', (p) => onCodeLens(_ctx, p));
    _request('codeLens/resolve', (p) => onCodeLensResolve(_ctx, p));
    _request('textDocument/foldingRange', (p) => onFoldingRanges(_ctx, p));
    _request('textDocument/selectionRange', (p) => onSelectionRanges(_ctx, p));
    _request('textDocument/documentSymbol', (p) => onDocumentSymbol(_ctx, p));
    _request('textDocument/linkedEditingRange', (p) => onLinkedEditingRange(_ctx, p));
    _request('textDocument/semanticTokens/full', _semanticTokens.onSemanticTokensFull);
    _request('textDocument/inlayHint', (p) => onInlayHint(_ctx, p));
    _request(NgxRequests.getComponentsWithTemplateFile, (p) => onGetComponentsWithTemplateFile(_ctx, p));
    _request(NgxRequests.getTemplateLocationForComponent, (p) => onGetTemplateLocationForComponent(_ctx, p));
    _request(NgxRequests.isInNgxProject, (p) => onIsInNgxProject(_ctx, p));
  }

  // -------------------------------------------------------------------------
  // Lifecycle
  // -------------------------------------------------------------------------

  Object? _onInitialize(Object? params) {
    if (_initializeReceived) throw ResponseError(ErrorCodes.invalidRequest, 'initialize was already received');
    final p = asMap(params, 'params');
    final capabilities = asMapOrNull(p['capabilities']) ?? const <String, Object?>{};
    _options = _options.withInitializationOptions(p['initializationOptions']);
    _ctx
      ..clientCapabilities = capabilities
      ..options = _options;
    _publisher
      ..delay = _options.diagnosticsDelay
      ..suppressedCodes = _options.suppressDiagnosticCodes;
    if (_options.dartSdk case final sdk? when !SdkLibraries.isSdk(sdk)) {
      _logger.warn('"$sdk" is not a Dart SDK (no lib/libraries.json): looking for another one.');
    }
    final trace = p['trace'];
    if (trace is String) _trace = trace;

    final folders = p['workspaceFolders'];
    if (folders is List<Object?>) {
      for (final folder in folders) {
        final uri = asMapOrNull(folder)?['uri'];
        final path = uri is String ? uriToPath(uri) : null;
        if (path != null) _projects.addWorkspaceFolder(path);
      }
    } else {
      final rootUri = p['rootUri'];
      final rootPath = p['rootPath'];
      final path = rootUri is String ? uriToPath(rootUri) : (rootPath is String ? rootPath : null);
      if (path != null) _projects.addWorkspaceFolder(path);
    }
    _initializeReceived = true;
    _logger.info('ngx language server $languageServerVersion initialized '
        '(workspace folders: ${_projects.workspaceFolders.join(', ')})');

    final prepareRename = capabilityFlag(capabilities, ['textDocument', 'rename', 'prepareSupport']);
    return {
      'capabilities': {
        'positionEncoding': 'utf-16',
        'textDocumentSync': {
          'openClose': true,
          'change': 2, // Incremental
          'save': {'includeText': false},
        },
        'completionProvider': {
          'resolveProvider': true,
          'triggerCharacters': ['<', '.', '*', '[', '(', r'$', '|', '@'],
        },
        'hoverProvider': true,
        'signatureHelpProvider': {
          'triggerCharacters': ['(', ','],
          'retriggerCharacters': [','],
        },
        'definitionProvider': true,
        'typeDefinitionProvider': true,
        'referencesProvider': true,
        'renameProvider': prepareRename ? {'prepareProvider': true} : true,
        'codeActionProvider': {'codeActionKinds': codeActionKinds, 'resolveProvider': true},
        'codeLensProvider': {'resolveProvider': true},
        'foldingRangeProvider': true,
        'selectionRangeProvider': true,
        'documentSymbolProvider': true,
        'linkedEditingRangeProvider': true,
        'semanticTokensProvider': {
          'legend': {'tokenTypes': semanticTokenTypes, 'tokenModifiers': semanticTokenModifiers},
          'full': true,
          'range': false,
        },
        'inlayHintProvider': true,
        'workspace': {
          'workspaceFolders': {'supported': true, 'changeNotifications': true},
        },
      },
      'serverInfo': {'name': languageServerName, 'version': languageServerVersion},
      // Read by the VS Code client's "Open log" command (as in Angular).
      'serverOptions': {'logFile': _logger.activeLogFile},
    };
  }

  void _onInitialized() {
    final dynamicWatchers =
        capabilityFlag(_ctx.clientCapabilities, ['workspace', 'didChangeWatchedFiles', 'dynamicRegistration']);
    if (dynamicWatchers && !_options.useServerSideFileWatcher) {
      connection.sendRequest('client/registerCapability', {
        'registrations': [
          {
            'id': 'ngx-watched-files',
            'method': 'workspace/didChangeWatchedFiles',
            'registerOptions': {
              'watchers': [
                {'globPattern': '**/*.{dart,html,css,scss,sass,less}'},
                {'globPattern': '**/pubspec.yaml'},
                {'globPattern': '**/.dart_tool/package_config.json'},
                // Template type errors recorded by `ngx serve` / `ngx check`.
                {'globPattern': '**/.dart_tool/ngx/type_diagnostics.json'},
              ],
            },
          },
        ],
      }).catchError((Object e) {
        _logger.warn('Client rejected file watcher registration ($e); watching from the server.');
        _startServerSideWatching();
        return null;
      });
    } else {
      _startServerSideWatching();
    }
  }

  Object? _onShutdown() {
    if (!_initializeReceived) throw ResponseError(ErrorCodes.serverNotInitialized, 'Server not initialized');
    _shutdownRequested = true;
    _publisher.dispose();
    for (final watcher in _serverWatchers.values) {
      unawaited(watcher.cancel());
    }
    _serverWatchers.clear();
    _logger.info('Shutdown requested');
    return null;
  }

  // -------------------------------------------------------------------------
  // Document synchronization
  // -------------------------------------------------------------------------

  void _onDidOpen(Object? params) {
    final td = asMap(asMap(params, 'params')['textDocument'], 'textDocument');
    final document = TextDocument(
      asString(td['uri'], 'textDocument.uri'),
      asString(td['languageId'], 'textDocument.languageId'),
      asInt(td['version'], 'textDocument.version'),
      asString(td['text'], 'textDocument.text'),
    );
    _documents.open(document);
    final path = document.path;
    if (path == null) return;
    final project = _projects.projectFor(path);
    if (project == null) return;
    _openIn(project, document);
    _requestDiagnostics(document);
  }

  void _openIn(Project project, TextDocument document) {
    final path = document.path!;
    project.service.openFile(path, document.text);
    project.openPaths.add(path);
    _documentProjects[document.uri] = project;
  }

  void _onDidChange(Object? params) {
    final p = asMap(params, 'params');
    final td = asMap(p['textDocument'], 'textDocument');
    final uri = asString(td['uri'], 'textDocument.uri');
    final document = _documents[uri];
    if (document == null) {
      _logger.error('didChange for a document that is not open: $uri');
      return;
    }
    final version = td['version'];
    document.applyChanges(asList(p['contentChanges'], 'contentChanges'), version is int ? version : document.version + 1);
    _documents.touch(uri);
    final project = _documentProjects[uri];
    if (project == null) return;
    project.service.updateFile(document.path!, document.text);
    _requestDiagnostics(document);
  }

  void _onDidClose(Object? params) {
    final uri = textDocumentUri(params);
    final document = _documents.close(uri);
    final project = _documentProjects.remove(uri);
    final path = document?.path;
    if (project != null && path != null) {
      project.service.closeFile(path);
      project.openPaths.remove(path);
    }
    _publisher.clear(uri);
    // The file reverts to its content on disk, which may change the
    // diagnostics of the other open files of the project.
    if (project != null && path != null && path.endsWith('.dart')) {
      _publisher.schedule(_openUrisOf(project));
    }
  }

  /// Requests diagnostics after [document] opened or changed. An external
  /// template only affects itself; a Dart file may affect every open file of
  /// its project (most recently used first).
  void _requestDiagnostics(TextDocument document) {
    final project = _documentProjects[document.uri];
    if (project == null) return;
    if (document.path != null && !document.path!.endsWith('.dart')) {
      _publisher.schedule([document.uri]);
    } else {
      _publisher.schedule(_openUrisOf(project));
    }
  }

  List<String> _openUrisOf(Project project) => [
        for (final d in _documents.mostRecentlyUsed)
          if (identical(_documentProjects[d.uri], project)) d.uri,
      ];

  // -------------------------------------------------------------------------
  // Workspace
  // -------------------------------------------------------------------------

  void _onDidChangeWatchedFiles(Object? params) {
    final changes = asList(asMap(params, 'params')['changes'], 'changes');
    final events = <({String path, int type})>[];
    for (final change in changes) {
      final c = asMap(change, 'change');
      final path = uriToPath(asString(c['uri'], 'change.uri'));
      final type = c['type'];
      if (path != null && type is int) events.add((path: path, type: type));
    }
    _onFilesChanged(events);
  }

  /// Applies on-disk changes (from the client or the server-side watcher).
  void _onFilesChanged(List<({String path, int type})> events) {
    var configurationChanged = false;
    final changedRoots = <String>{};
    var sourcesChanged = false;
    for (final event in events) {
      if (_isTypeDiagnostics(event.path)) {
        // Read again by the projects when diagnostics are computed.
        sourcesChanged = true;
        continue;
      }
      if (_isPackageConfiguration(event.path)) {
        configurationChanged = true;
        changedRoots.add(_configurationRoot(event.path));
        continue;
      }
      if (!_isWatchedSource(event.path)) continue;
      // Open documents are owned by the editor; their disk state is ignored
      // until they are closed.
      if (_documents.byPath(event.path) != null) continue;
      sourcesChanged = true;
      // A package may import files of another (path dependencies), so every
      // project gets to see the change.
      for (final project in _projects.projects) {
        try {
          project.service.fileChangedOnDisk(event.path);
        } catch (e, st) {
          _logger.error('fileChangedOnDisk(${event.path}) failed in ${project.root}: $e\n$st');
        }
      }
    }
    if (configurationChanged) _reloadProjects(changedRoots);
    if (configurationChanged || sourcesChanged) {
      _publisher.schedule([for (final d in _documents.mostRecentlyUsed) d.uri]);
    }
  }

  /// Recreates the projects of [roots] and moves every open document to the
  /// project that owns it now (package roots can appear or disappear).
  void _reloadProjects(Set<String> roots) {
    _projects.invalidateConfiguration();
    for (final root in roots) {
      if (_projects.projectAt(root) != null) {
        _logger.info('Package configuration of $root changed; reloading its project.');
        _projects.dispose(root);
      }
    }
    for (final document in _documents.all.toList()) {
      final path = document.path;
      if (path == null) continue;
      final previous = _documentProjects[document.uri];
      final current = _projects.projectFor(path);
      if (identical(previous, current)) continue;
      if (previous != null && identical(_projects.projectAt(previous.root), previous)) {
        previous.service.closeFile(path);
        previous.openPaths.remove(path);
      }
      _documentProjects.remove(document.uri);
      if (current == null) {
        _publisher.clear(document.uri);
      } else {
        _openIn(current, document);
      }
    }
  }

  void _onDidChangeWorkspaceFolders(Object? params) {
    final event = asMap(asMap(params, 'params')['event'], 'event');
    Iterable<String> paths(Object? list) sync* {
      if (list is! List<Object?>) return;
      for (final folder in list) {
        final uri = asMapOrNull(folder)?['uri'];
        final path = uri is String ? uriToPath(uri) : null;
        if (path != null) yield path;
      }
    }

    for (final path in paths(event['removed'])) {
      _projects.removeWorkspaceFolder(path);
    }
    for (final path in paths(event['added'])) {
      _projects.addWorkspaceFolder(path);
    }
  }

  void _onDidChangeConfiguration() {
    // Settings reach the server as command line options; the VS Code client
    // restarts the server when they change. Ask clients to re-pull results
    // that depend on the project state.
    final caps = _ctx.clientCapabilities;
    if (capabilityFlag(caps, ['workspace', 'inlayHint', 'refreshSupport'])) {
      connection.sendRequest('workspace/inlayHint/refresh').ignore();
    }
    if (capabilityFlag(caps, ['workspace', 'semanticTokens', 'refreshSupport'])) {
      connection.sendRequest('workspace/semanticTokens/refresh').ignore();
    }
  }

  // -------------------------------------------------------------------------
  // Server-side file watching (fallback when the client cannot watch)
  // -------------------------------------------------------------------------

  void _startServerSideWatching() {
    if (_serverSideWatching || _shutdownRequested) return;
    _serverSideWatching = true;
    _logger.info('Watching files from the server.');
    for (final project in _projects.projects) {
      _watch(project);
    }
  }

  void _onProjectCreated(Project project) {
    if (_serverSideWatching) _watch(project);
  }

  void _onProjectDisposed(Project project) {
    final watcher = _serverWatchers.remove(project.root);
    if (watcher != null) unawaited(watcher.cancel());
    unawaited(_dartDefinitions.remove(project)?.dispose());
  }

  void _watch(Project project) {
    if (_serverWatchers.containsKey(project.root)) return;
    if (!FileSystemEntity.isWatchSupported) {
      _logger.warn('File watching is not supported on this platform; on-disk changes are not tracked.');
      return;
    }
    try {
      // Clients with dynamic watcher registration (VS Code) never take this
      // path.
      _serverWatchers[project.root] = watchTree(project.root, skip: _isUnwatchedDirectory).listen(
            (event) => _onFilesChanged(_toChanges(event)),
            onError: (Object e) => _logger.warn('File watcher for ${project.root} failed: $e'),
          );
    } on Object catch (e) {
      _logger.warn('Cannot watch ${project.root}: $e');
    }
  }

  List<({String path, int type})> _toChanges(FileSystemEvent event) {
    bool relevant(String path) {
      final sep = pathSeparator;
      if (path.contains('$sep.git$sep')) return false;
      if (path.contains('$sep.dart_tool$sep')) return _isPackageConfiguration(path) || _isTypeDiagnostics(path);
      return _isWatchedSource(path) || _isPackageConfiguration(path);
    }

    final changes = <({String path, int type})>[];
    void add(String path, int type) {
      if (relevant(path)) changes.add((path: path, type: type));
    }

    switch (event) {
      case FileSystemCreateEvent():
        add(event.path, FileChangeType.created);
      case FileSystemModifyEvent():
        add(event.path, FileChangeType.changed);
      case FileSystemDeleteEvent():
        add(event.path, FileChangeType.deleted);
      case FileSystemMoveEvent():
        add(event.path, FileChangeType.deleted);
        final destination = event.destination;
        if (destination != null) add(destination, FileChangeType.created);
    }
    return changes;
  }
}
