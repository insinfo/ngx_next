// Port of ng-devtools-backend/src/lib/directive-forest/directive-state/ and
// property-mutation/property-mutation.ts.
import '../../core/debug/debug.dart';
import '../../core/di/injector.dart';
import '../../core/signals/api.dart' show Signal, WritableSignal;
import '../../core/metadata.dart' show ViewEncapsulation;
import '../protocol/messages.dart' as p;
import 'directive_forest.dart';
import 'injector_tree.dart';
import 'object_access.dart';
import 'state_serializer.dart';

/// Error raised by DevTools operations (Angular's `AngularDevtoolsError`).
class DevToolsError implements Exception {
  DevToolsError(this.message);

  final String message;

  @override
  String toString() => 'DevToolsError: $message';
}

/// Angular's numeric `ViewEncapsulation`.
int? _encapsulationIndex(ViewEncapsulation? e) => switch (e) {
      null => null,
      ViewEncapsulation.emulated => 0,
      ViewEncapsulation.none => 2,
      ViewEncapsulation.shadowDom => 3,
    };

/// `DirectiveMetadata` JSON of [instance] (Angular's backend
/// `getDirectiveMetadata`).
p.Json directiveMetadataJson(Object instance) {
  final meta = getDirectiveMetadata(instance);
  if (meta == null) return {'framework': p.Framework.angular};
  return {
    'framework': p.Framework.angular,
    'name': meta.name,
    'inputs': meta.inputs,
    'outputs': meta.outputs,
    if (_encapsulationIndex(meta.encapsulation) != null) 'encapsulation': _encapsulationIndex(meta.encapsulation),
    // Angular's ChangeDetectionStrategy: OnPush = 0, Eager (Default) = 1.
    if (meta.onPush != null) 'changeDetection': meta.onPush! ? 0 : 1,
  };
}

/// Angular's `getDirectiveCdStrategy`.
String? directiveCdStrategy(Object componentInstance) {
  final meta = getDirectiveMetadata(componentInstance);
  if (meta == null || meta.onPush == null) return null;
  return meta.onPush! ? p.ChangeDetection.onPush : p.ChangeDetection.eager;
}

/// Angular's `getLatestDirectiveState`.
Map<String, p.Properties>? getLatestDirectiveState(
  p.ComponentExplorerViewQuery query,
  List<ComponentTreeNode> forest,
  InjectorRegistry registry, {
  required bool dependencyInjectionSupported,
}) {
  final node = queryDirectiveForest(query.selectedElement, forest);
  if (node == null) return null;
  final element = node.nativeElement;
  final injector = element == null ? null : getInjectorFromElementNode(element);
  final injectors = injector == null ? const <Injector>[] : getInjectorResolutionPath(injector);
  final resolutionPathWithProviders = dependencyInjectionSupported
      ? [for (final i in injectors) (injector: i, providers: getInjectorProvidersSafe(i))]
      : const <({Injector injector, List<ProviderRecord> providers})>[];

  final result = <String, p.Properties>{};
  void populate(DirectiveInstanceType dir) {
    final metadata = directiveMetadataJson(dir.instance);
    final token = debugTokenOfInstance(dir.instance);
    if (injector != null && token != null) {
      metadata['dependencies'] = [
        for (final d in getDependenciesForDirective(registry, injector, resolutionPathWithProviders, token)) d.toJson()
      ];
    }
    final props = query.propertyQuery.type == p.PropertyQueryTypes.all
        ? serializeDirectiveState(dir.instance)
        : deeplySerializeSelectedProperties(dir.instance, query.propertyQuery.properties[dir.name] ?? const []);
    result[dir.name] = p.Properties(props: props, metadata: metadata);
  }

  for (final d in node.directives ?? const <DirectiveInstanceType>[]) {
    populate(d);
  }
  final component = node.component;
  if (component != null) populate(component);
  return result;
}

/// Angular's `updateDirectiveState`.
void updateDirectiveState(p.UpdatedStateData data, List<ComponentTreeNode> forest, {void Function(String)? warn}) {
  final node = queryDirectiveForest(data.directiveId.element, forest);
  if (node == null) {
    warn?.call('Could not update the state of component ${data.toJson()} because the component was not found');
    return;
  }
  final dirIndex = data.directiveId.directive;
  final directives = node.directives;
  if (directives != null && dirIndex != null) {
    final directive = directives[dirIndex].instance;
    mutateNestedProp(directive, data.keyPath, data.newValue);
    final owner = getOwningComponent(directive);
    if (owner != null) applyChanges(owner);
    return;
  }
  final component = node.component;
  if (component != null) {
    mutateNestedProp(component.instance, data.keyPath, data.newValue);
    applyChanges(component.instance);
  }
}

/// The value at [keyPath] of the directive at [position] (`logValue`).
Object? directiveValue(p.DirectivePosition position, List<String>? keyPath, List<ComponentTreeNode> forest) {
  final node = queryDirectiveForest(position.element, forest);
  if (node == null) return null;
  final Object? instance = position.directive != null && node.directives != null
      ? node.directives![position.directive!].instance
      : node.component?.instance;
  if (instance == null || keyPath == null) return unwrapSignal(instance);
  Object? value = instance;
  for (final key in keyPath) {
    if (value == null) break;
    value = DebugObjectAccess.read(unwrapSignal(value), key);
  }
  return unwrapSignal(value);
}

class _PropertyAccess {
  _PropertyAccess(this.receiver, this.key, this.value);

  final Object? receiver;
  final String key;
  final Object? value;
}

Iterable<_PropertyAccess> _nestedProps(Object? receiver, List<String> keyPath) sync* {
  for (final key in keyPath) {
    if (key == '__proto__' || key == 'constructor' || key == 'prototype') {
      throw DevToolsError('Access to property `$key` is blocked for security reasons.');
    }
    if (receiver is List && (int.tryParse(key) ?? receiver.length) >= receiver.length) {
      throw DevToolsError('Cannot access index $key for array of length ${receiver.length}.');
    }
    if (!DebugObjectAccess.has(receiver, key)) {
      throw DevToolsError('Property `$key` is not defined on the object.');
    }
    final value = DebugObjectAccess.read(receiver, key);
    yield _PropertyAccess(receiver, key, value);
    receiver = value is Signal<Object?> ? value() : value;
  }
}

/// Angular's `mutateNestedProp`: writes [newValue] at [keyPath] of [obj];
/// a signal on the path is updated immutably through `set`.
void mutateNestedProp(Object obj, List<String> keyPath, Object? newValue) {
  if (keyPath.isEmpty) throw DevToolsError('At least one key is required.');
  final props = _nestedProps(obj, keyPath).toList();
  final signalIndexes = [
    for (var i = 0; i < props.length; i++)
      if (props[i].value is Signal<Object?>) i
  ];
  if (signalIndexes.length > 1) throw DevToolsError('Cannot mutate nested signals.');
  if (signalIndexes.isNotEmpty) {
    final i = signalIndexes.single;
    final sig = props[i].value;
    if (sig is! WritableSignal<Object?>) {
      final path = props.take(i + 1).map((x) => x.key).join('.');
      throw DevToolsError('Cannot mutate a readonly signal at `$path`.');
    }
    final updated = _immutableUpdate(props.sublist(i + 1), coerceNumber(newValue, unwrapSignal(props.last.value)));
    try {
      sig.set(updated);
    } on TypeError {
      // TODO(ngx): Dart cannot copy a Map with the runtime type arguments of
      // the original without reflection; signals holding maps typed other
      // than Map<String, Object?>/Map<Object?, Object?> cannot be edited.
      throw DevToolsError('Cannot immutably update a value of type ${DebugObjectAccess.className(sig() as Object)}.');
    }
    return;
  }
  final last = props.last;
  final info = DebugObjectAccess.info(last.receiver, last.key);
  if (info != null && info.isAccessor && !info.writable) {
    throw DevToolsError('Cannot mutate getter property: ${last.key}');
  }
  DebugObjectAccess.write(last.receiver, last.key, coerceNumber(newValue, last.value));
}

Object? _immutableUpdate(List<_PropertyAccess> props, Object? newValue) {
  if (props.isEmpty) return newValue;
  final prop = props.first;
  final rest = props.sublist(1);
  final receiver = prop.receiver;
  if (receiver is List) {
    // `toList` keeps the element type of the original list.
    final copy = receiver.toList();
    copy[int.parse(prop.key)] = _immutableUpdate(rest, newValue);
    return copy;
  }
  if (receiver is Map) {
    // JSON-like maps are `Map<String, ...>`: copy them as
    // `Map<String, Object?>`, which is assignable to `Map<String, dynamic>`.
    final Map<Object?, Object?> copy = DebugObjectAccess.isObjectLikeMap(receiver)
        ? Map<String, Object?>.of(receiver.cast<String, Object?>())
        : Map<Object?, Object?>.of(receiver);
    copy[receiver.containsKey(prop.key) ? prop.key : int.tryParse(prop.key) ?? prop.key] =
        _immutableUpdate(rest, newValue);
    return copy;
  }
  // TODO(ngx): immutable updates of class instances held in signals need a
  // generated copyWith; Angular only supports plain objects here too.
  throw DevToolsError('Cannot immutably update type: ${DebugObjectAccess.className(receiver!)}');
}
