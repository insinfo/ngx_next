// Port of ng-devtools-backend/src/lib/injector-tree/injector-tree.ts.
import '../../core/debug/debug.dart';
import '../../core/di/injector.dart';
import '../../core/view/view.dart' show NodeInjector;
import '../protocol/messages.dart' as p;

/// Framework tokens shown as 'internal' providers.
const List<String> _internalTokens = [
  'ElementRef',
  'Renderer',
  'ViewContainerRef',
  'DestroyRef',
  'ChangeDetectorRef',
  'Injector',
];

/// Injector ids of the current DevTools session.
class InjectorRegistry {
  final Expando<String> _injectorToId = Expando<String>('ngxDevToolsInjectorId');
  final Map<String, WeakReference<Injector>> _idToInjector = {};
  int _nextId = 0;

  /// Serialized resolution paths keyed by element (Angular's
  /// `nodeInjectorToResolutionPath`), cleared on every forest refresh.
  final Map<Object, List<p.SerializedInjector>> nodeInjectorToResolutionPath = Map.identity();

  String newId() => '${_nextId++}';

  Injector? injectorOf(String id) {
    final ref = _idToInjector[id];
    final injector = ref?.target;
    if (ref != null && injector == null) _idToInjector.remove(id);
    return injector;
  }

  String _getOrCreateId(Object key, Injector injector) {
    final existing = _injectorToId[key];
    if (existing != null) return existing;
    final id = newId();
    _injectorToId[key] = id;
    _idToInjector[id] = WeakReference(injector);
    return id;
  }
}

/// The injector of [element], or null (Angular's
/// `getInjectorFromElementNode`).
Injector? getInjectorFromElementNode(Object element) {
  try {
    final injector = getInjector(element);
    return identical(injector, Injector.nullInjector) ? null : injector;
  } on Object {
    return null;
  }
}

bool isElementInjector(Injector injector) => getInjectorMetadata(injector)?.type == 'element';

bool _isNullInjector(Injector injector) => getInjectorMetadata(injector)?.type == 'null';

Object getElementInjectorElement(Injector injector) {
  if (!isElementInjector(injector)) throw StateError('Injector is not an element injector');
  return getInjectorMetadata(injector)!.source!;
}

List<ProviderRecord> getInjectorProvidersSafe(Injector injector) {
  if (_isNullInjector(injector)) return const [];
  try {
    return getInjectorProviders(injector);
  } on Object {
    return const [];
  }
}

String _stripUnderscore(String s) => s.startsWith('_') ? s.substring(1) : s;

/// Display label of a token/value (Angular's `valueToLabel`).
String valueToLabel(Object? value) {
  if (value is InjectionToken) {
    final token = value.toString();
    if (token.startsWith('InjectionToken')) {
      return 'InjectionToken (${token.replaceFirst('InjectionToken', '').trim()})';
    }
    return token;
  }
  if (value is String) return _stripUnderscore(value);
  if (value is Type) {
    // `Type.toString` includes type arguments (`ElementRef<Object>`).
    final name = debugClassNameOfToken(value);
    final lt = name.indexOf('<');
    return _stripUnderscore(lt > 0 ? name.substring(0, lt) : name);
  }
  if (value == null || value is num || value is bool) return '$value';
  return _stripUnderscore(_classNameOf(value));
}

String _classNameOf(Object value) {
  if (debugComponentRefOf(value) != null || debugDirectiveDefOf(value) != null) return debugClassNameOf(value);
  return value.runtimeType.toString();
}

/// Serializes [injector] without its id (Angular's `serializeInjector`).
({String name, String type, int providers})? serializeInjector(Injector injector, {DevToolsLog? log}) {
  final metadata = getInjectorMetadata(injector);
  if (metadata == null) {
    log?.call('error', 'Could not serialize injector.', injector);
    return null;
  }
  if (metadata.type == 'null') return (type: 'null', name: 'Null Injector', providers: 0);
  final providers = getInjectorProvidersSafe(injector).length;
  if (metadata.type == 'element') {
    final source = metadata.source!;
    final names = elementToDirectiveNames(source);
    return (type: 'element', name: _stripUnderscore(names.isEmpty ? '' : names.first), providers: providers);
  }
  if (metadata.type == 'environment') {
    if (injector is EnvironmentInjector) {
      // ngx's application injector may carry both scopes (there is no
      // separate platform injector): 'root' wins.
      if (injector.scopes.contains('root')) return (type: 'environment', name: 'Root', providers: providers);
      if (injector.scopes.contains('platform')) return (type: 'environment', name: 'Platform', providers: providers);
    }
    return (type: 'environment', name: _stripUnderscore('${metadata.source ?? ''}'), providers: providers);
  }
  log?.call('error', 'Could not serialize injector.', injector);
  return null;
}

typedef DevToolsLog = void Function(String level, String message, Object? extra);

/// Class names of the component and directives on [element].
List<String> elementToDirectiveNames(Object element) {
  final component = getComponent(element);
  return [
    if (component != null) debugClassNameOf(component),
    for (final d in getDirectives(element)) debugClassNameOf(d),
  ].where((n) => n.isNotEmpty).toList();
}

p.SerializedInjector? _withId(InjectorRegistry registry, Object key, Injector injector) {
  final s = serializeInjector(injector);
  if (s == null) return null;
  return p.SerializedInjector(id: registry._getOrCreateId(key, injector), name: s.name, type: s.type, providers: s.providers);
}

p.SerializedInjector? serializeInjectorWithId(InjectorRegistry registry, Injector injector) {
  if (isElementInjector(injector)) return _withId(registry, getElementInjectorElement(injector), injector);
  return _withId(registry, injector, injector);
}

/// Angular's `serializeResolutionPath`.
List<p.SerializedInjector> serializeResolutionPath(InjectorRegistry registry, List<Injector> path) => [
      for (final injector in path)
        if (serializeInjectorWithId(registry, injector) case final s?) s
    ];

/// Angular's `serializeProviderRecord`.
p.SerializedProviderRecord serializeProviderRecord(ProviderRecord record, int index, {bool hasImportPath = false}) {
  var type = 'type';
  var multi = false;
  final provider = record.provider;
  if (provider is Provider) {
    if (provider is ClassProvider) {
      type = 'class';
    } else if (provider is ValueProvider) {
      type = 'value';
    } else if (provider is FactoryProvider) {
      type = 'factory';
    } else if (provider is ExistingProvider) {
      type = 'existing';
    }
    multi = provider.multi;
  } else if (provider is Type && _internalTokens.contains(valueToLabel(record.token))) {
    type = 'internal';
  }
  return p.SerializedProviderRecord(
    token: valueToLabel(record.token),
    type: type,
    multi: multi,
    isViewProvider: record.isViewProvider,
    index: index,
    importPath: hasImportPath ? [for (final i in record.importPath ?? const <Object>[]) valueToLabel(i)] : null,
  );
}

/// Groups multi providers (the `getInjectorProviders` handler).
List<p.SerializedProviderRecord> serializeInjectorProviders(Injector injector, {required bool isEnvironment}) {
  final records = getInjectorProvidersSafe(injector);
  final tokenToRecords = <Object, List<p.SerializedProviderRecord>>{};
  for (var i = 0; i < records.length; i++) {
    final record = serializeProviderRecord(records[i], i, hasImportPath: isEnvironment);
    tokenToRecords.putIfAbsent(records[i].token, () => []).add(record);
  }
  final out = <p.SerializedProviderRecord>[];
  for (final group in tokenToRecords.values) {
    out.addAll(group.where((r) => !r.multi));
    final multi = group.where((r) => r.multi).toList();
    if (multi.isNotEmpty) {
      out.add(p.SerializedProviderRecord(
        token: multi.first.token,
        type: 'multi',
        multi: true,
        isViewProvider: multi.first.isViewProvider,
        index: [for (final r in group) r.index as int],
      ));
    }
  }
  return out;
}

/// The serialized dependencies of [directive] (Angular's
/// `getDependenciesForDirective`).
List<p.SerializedInjectedService> getDependenciesForDirective(
  InjectorRegistry registry,
  Injector injector,
  List<({Injector injector, List<ProviderRecord> providers})> resolutionPath,
  Object directiveToken,
) {
  List<InjectedService> dependencies;
  try {
    dependencies = getDependenciesFromInjectable(injector, directiveToken)?.dependencies ?? const [];
  } on Object {
    return const [];
  }
  final unique = <String>{};
  final out = <p.SerializedInjectedService>[];
  var position = 0;
  for (final dependency in dependencies) {
    final providedIn = dependency.providedIn;
    final foundIndex = resolutionPath.indexWhere((n) => identical(n.injector, providedIn));
    if (foundIndex == -1) {
      position++;
      continue;
    }
    final providers = resolutionPath[foundIndex].providers;
    final found = providers.where((pr) => pr.token == dependency.token).firstOrNull;
    final path = <p.SerializedInjector>[
      for (final n in resolutionPath.take(foundIndex + 1))
        if (serializeInjectorWithId(registry, n.injector) case final s?) s,
      for (final node in (found?.importPath ?? const <Object>[]).skip(1))
        p.SerializedInjector(type: 'imported-module', name: valueToLabel(node), id: registry.newId()),
    ];
    final flags = dependency.flags?.toJson();
    final flagToken = flags == null
        ? ''
        : ['optional', 'skipSelf', 'self', 'host'].where((k) => flags[k] == true).join('-');
    final key = '${dependency.token}-$flagToken';
    if (unique.add(key)) {
      out.add(p.SerializedInjectedService(
        token: valueToLabel(dependency.token),
        value: valueToLabel(dependency.value),
        flags: flags,
        position: [position],
        resolutionPath: path,
      ));
    }
    position++;
  }
  return out;
}

/// Serialized resolution path of a forest node's element (Angular's
/// `getNodeDIResolutionPath`).
List<p.SerializedInjector>? getNodeDIResolutionPath(InjectorRegistry registry, Object? nativeElement) {
  if (nativeElement == null) return null;
  final injector = getInjectorFromElementNode(nativeElement);
  if (injector == null || injector is! NodeInjector) return const [];
  final element = getElementInjectorElement(injector);
  return registry.nodeInjectorToResolutionPath
      .putIfAbsent(element, () => serializeResolutionPath(registry, getInjectorResolutionPath(injector)));
}
